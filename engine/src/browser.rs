use std::{
    borrow::Cow,
    collections::{BTreeMap, BTreeSet},
    fmt::Display,
    io::Cursor,
    sync::Arc,
};

use glifo::Glyph;
use pilotclaw_layout::text::{FontResources, LabelFont, ShapedLabel};
use vello_gpu::{
    Image, ImageSource, RenderOptions, RenderTarget, RenderTargetConfig, Renderer, Resources,
    Scene as DrawScene, TextureBindings, TextureId, TextureRegion,
    kurbo::{Affine, Arc as PathArc, BezPath, Cap, Ellipse, Join, PathEl, Rect, Shape, Stroke},
    peniko::{BlendMode, Blob, Color, Compose, Fill, FontData, Gradient, ImageSampler, Mix},
};
use wasm_bindgen::prelude::*;
use web_sys::HtmlCanvasElement;

use crate::canvas::{CanvasCommand, CanvasPathElement};
use crate::layout::ButtonChrome;
use crate::motion::{AnimationSpec, Departure, SceneMotion};
use crate::shape::shape_path;
use crate::{
    AccessibilityTraits, Bounds, Node, PaintEvent, PaintGroup, PaintShape, PaintSurface,
    ProgressIndicator, Role, SafeAreaRegions, Scene, ScrollOffset, StrokeCap, StrokeJoin,
    StrokeSpec, SurfaceStyle, raster, viewport_offset,
};

#[derive(serde::Serialize)]
#[serde(rename_all = "camelCase")]
struct BrowserAccessibilityNode<'a> {
    #[serde(flatten)]
    node: Cow<'a, Node>,
    #[serde(skip_serializing_if = "crate::is_false")]
    accessibility_only: bool,
    #[serde(skip_serializing_if = "crate::is_false")]
    accessibility_group: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    accessibility_parent: Option<u32>,
    #[serde(skip_serializing_if = "crate::is_false")]
    accessibility_suppressed: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    accessibility_action: Option<u32>,
    #[serde(skip_serializing_if = "Option::is_none")]
    accessibility_role: Option<&'static str>,
    #[serde(skip_serializing_if = "crate::is_false")]
    accessibility_selected: bool,
    #[serde(skip_serializing_if = "crate::is_false")]
    updates_frequently: bool,
}

impl<'a> From<Cow<'a, Node>> for BrowserAccessibilityNode<'a> {
    fn from(node: Cow<'a, Node>) -> Self {
        use AccessibilityTraits as Traits;
        let traits = node
            .accessibility_traits
            .unwrap_or_else(|| Traits::for_role(node.role));
        let accessibility_role = match node.role {
            Role::TextField if traits.contains(Traits::SEARCH_FIELD) => Some("searchbox"),
            Role::TextField => None,
            Role::Progress => Some("progressbar"),
            _ if traits.contains(Traits::LINK) => Some("link"),
            Role::Toggle if traits.contains(Traits::TOGGLE) => Some("switch"),
            _ if traits.contains(Traits::BUTTON) => Some("button"),
            _ if traits.contains(Traits::HEADER) => Some("heading"),
            _ if traits.contains(Traits::IMAGE) => Some("img"),
            _ if node.accessibility_group.is_some() => Some("group"),
            Role::Button => Some("group"),
            Role::Text if !traits.contains(Traits::STATIC_TEXT) => Some("group"),
            Role::Toggle => Some("button"),
            _ => None,
        };
        Self {
            accessibility_only: node.accessibility_only,
            accessibility_group: node.accessibility_group.is_some(),
            accessibility_parent: node.accessibility_parent,
            accessibility_suppressed: node.accessibility_suppressed,
            accessibility_action: node.accessibility_action,
            accessibility_role,
            accessibility_selected: traits.contains(Traits::SELECTED),
            updates_frequently: traits.contains(Traits::UPDATES_FREQUENTLY),
            node,
        }
    }
}

#[wasm_bindgen]
pub struct BrowserEngine {
    surface: wgpu::Surface<'static>,
    surface_config: wgpu::SurfaceConfiguration,
    device: wgpu::Device,
    queue: wgpu::Queue,
    renderer: Renderer,
    resources: Resources,
    images: raster::ImageResources,
    image_ids: BTreeMap<String, TextureId>,
    next_image_id: u64,
    image_textures: TextureBindings,
    fonts: FontResources,
    label_fonts: BTreeMap<LabelFont, FontData>,
    scene: Scene,
    motion: SceneMotion,
    has_tree: bool,
    released_images: BTreeSet<String>,
    has_animated_progress: bool,
    paint_timestamp: f64,
    width: u16,
    height: u16,
    safe_area: SafeAreaRegions,
}

#[wasm_bindgen]
impl BrowserEngine {
    pub async fn create(
        canvas: HtmlCanvasElement,
        display_scale: Option<f64>,
    ) -> Result<BrowserEngine, JsValue> {
        let width = u16::try_from(canvas.width()).map_err(js_error)?;
        let height = u16::try_from(canvas.height()).map_err(js_error)?;
        let instance = wgpu::Instance::default();
        let surface = instance
            .create_surface(wgpu::SurfaceTarget::Canvas(canvas))
            .map_err(js_error)?;
        let adapter = instance
            .request_adapter(&wgpu::RequestAdapterOptions {
                compatible_surface: Some(&surface),
                ..Default::default()
            })
            .await
            .map_err(js_error)?;
        let (device, queue) = adapter
            .request_device(&wgpu::DeviceDescriptor::default())
            .await
            .map_err(js_error)?;
        let limit = device.limits().max_texture_dimension_2d;
        if width == 0 || height == 0 || u32::from(width.max(height)) > limit {
            return Err(js_error("Canvas dimensions are outside the device limits"));
        }
        let (pixel_width, pixel_height) =
            backing_size(width, height, display_scale.unwrap_or(1.0), limit);
        let surface_config = surface
            .get_default_config(&adapter, pixel_width.into(), pixel_height.into())
            .ok_or_else(|| js_error("No supported WebGPU surface format"))?;
        surface.configure(&device, &surface_config);
        let (renderer, resources) = Renderer::new(
            &device,
            &queue,
            &RenderTargetConfig {
                format: surface_config.format,
                width: pixel_width,
                height: pixel_height,
            },
        );
        Ok(Self {
            surface,
            surface_config,
            device,
            queue,
            renderer,
            resources,
            images: BTreeMap::new(),
            image_ids: BTreeMap::new(),
            next_image_id: 0,
            image_textures: TextureBindings::new(),
            fonts: FontResources::default(),
            label_fonts: LabelFont::BUILT_IN
                .into_iter()
                .filter_map(|font| {
                    Some((
                        font,
                        FontData::new(Blob::new(Arc::new(font.built_in_data()?)), 0),
                    ))
                })
                .collect(),
            scene: Scene::default(),
            motion: SceneMotion::default(),
            has_tree: false,
            released_images: BTreeSet::new(),
            has_animated_progress: false,
            paint_timestamp: 0.0,
            width,
            height,
            safe_area: SafeAreaRegions::default(),
        })
    }

    #[wasm_bindgen(js_name = setSafeArea)]
    pub fn set_safe_area(&mut self, json: &str) -> Result<(), JsValue> {
        self.safe_area = serde_json::from_str(json).map_err(js_error)?;
        Ok(())
    }

    #[wasm_bindgen(js_name = setDisplayScale)]
    pub fn set_display_scale(&mut self, scale: f64) -> Result<(), JsValue> {
        let (width, height) = backing_size(
            self.width,
            self.height,
            scale,
            self.device.limits().max_texture_dimension_2d,
        );
        if u32::from(width) == self.surface_config.width
            && u32::from(height) == self.surface_config.height
        {
            return Ok(());
        }

        self.surface_config.width = width.into();
        self.surface_config.height = height.into();
        self.surface.configure(&self.device, &self.surface_config);
        let scene = std::mem::take(&mut self.scene);
        let result = self.draw(&scene, &self.motion.departures().to_vec());
        self.scene = scene;
        result
    }

    #[wasm_bindgen(js_name = setScene)]
    pub fn set_scene(&mut self, json: &str) -> Result<(), JsValue> {
        let scene = Scene::from_json(json).map_err(js_error)?;
        self.commit(scene, false, SceneMotion::default())?;
        self.has_tree = false;
        Ok(())
    }

    #[wasm_bindgen(js_name = setTree)]
    pub fn set_tree(
        &mut self,
        json: &str,
        animation: Option<String>,
        timestamp: f64,
        page_changed: bool,
    ) -> Result<bool, JsValue> {
        let mut scene = Scene::from_tree_with_safe_area(
            json,
            self.width,
            self.height,
            &self.images,
            &self.fonts,
            self.safe_area,
        )
        .map_err(js_error)?;
        let motion = if page_changed || !self.has_tree {
            SceneMotion::default()
        } else {
            let animation = animation
                .as_deref()
                .map(serde_json::from_str::<AnimationSpec>)
                .transpose()
                .map_err(js_error)?;
            self.motion
                .update(&mut self.scene, &mut scene, animation, timestamp)
        };
        self.paint_timestamp = timestamp;
        self.commit(scene, !page_changed, motion)?;
        self.has_tree = true;
        Ok(self.motion.is_active() || self.has_animated_progress)
    }

    #[wasm_bindgen(js_name = measureLayout)]
    pub fn measure_layout(&self, json: &str, retain_scroll: bool) -> Result<String, JsValue> {
        let mut scene = Scene::from_tree_with_safe_area(
            json,
            self.width,
            self.height,
            &self.images,
            &self.fonts,
            self.safe_area,
        )
        .map_err(js_error)?;
        if retain_scroll {
            self.retain_scroll(&mut scene);
        }
        scene.layout_feedback_json().map_err(js_error)
    }

    #[wasm_bindgen(js_name = currentLayoutFeedback)]
    pub fn current_layout_feedback(&self) -> Result<String, JsValue> {
        self.scene.layout_feedback_json().map_err(js_error)
    }

    #[wasm_bindgen(js_name = advanceAnimation)]
    pub fn advance_animation(&mut self, timestamp: f64) -> Result<bool, JsValue> {
        let layout_changed = self.motion.is_active();
        let spinner_changed = self.has_animated_progress
            && progress_step(timestamp) != progress_step(self.paint_timestamp);
        if layout_changed || spinner_changed {
            self.paint_timestamp = timestamp;
            let mut scene = std::mem::take(&mut self.scene);
            if layout_changed {
                self.motion.advance(&mut scene, timestamp);
            }
            let result = self.draw(&scene, &self.motion.departures().to_vec());
            self.scene = scene;
            self.collect_released_images();
            result?;
        }
        Ok(self.motion.is_active() || self.has_animated_progress)
    }

    #[wasm_bindgen(js_name = hasLayoutAnimation)]
    pub fn has_layout_animation(&self) -> bool {
        self.motion.is_active()
    }

    #[wasm_bindgen(js_name = registerFont)]
    pub fn register_font(&mut self, encoded: Vec<u8>) -> Result<(), JsValue> {
        let key = self.fonts.register(encoded).map_err(js_error)?;
        let data = self
            .fonts
            .data(key)
            .ok_or_else(|| js_error("Registered font is missing"))?;
        self.label_fonts
            .insert(key, FontData::new(Blob::new(data), 0));
        Ok(())
    }

    #[wasm_bindgen(js_name = registerImage)]
    pub fn register_image(&mut self, name: &str, encoded: &[u8]) -> Result<(), JsValue> {
        self.insert_image(name, name, encoded, None, None)
    }

    #[wasm_bindgen(js_name = registerRemoteImage)]
    pub fn register_remote_image(
        &mut self,
        id: u32,
        encoded: &[u8],
        scale: f64,
    ) -> Result<Vec<f64>, JsValue> {
        if !scale.is_finite() || scale <= 0.0 {
            return Err(js_error("Remote image scale must be finite and positive."));
        }
        let path = match image::guess_format(encoded) {
            Ok(image::ImageFormat::Png) => "remote.png",
            Ok(image::ImageFormat::Jpeg) => "remote.jpg",
            _ => return Err(js_error("Remote images must be PNG or JPEG.")),
        };
        let name = remote_image_name(id);
        self.insert_image(&name, path, encoded, Some(scale), None)?;
        let (_, (width, height)) = raster::resolve(&self.images, &name).map_err(js_error)?;
        Ok(vec![width, height])
    }

    #[wasm_bindgen(js_name = releaseRemoteImage)]
    pub fn release_remote_image(&mut self, id: u32) {
        self.released_images.insert(remote_image_name(id));
        self.collect_released_images();
    }

    #[wasm_bindgen(js_name = registerBitmap)]
    pub fn register_bitmap(&mut self, id: u32, encoded: &[u8], scale: f64) -> Result<(), JsValue> {
        if !scale.is_finite() || scale <= 0.0 {
            return Err(js_error("Bitmap scale must be finite and positive."));
        }
        self.insert_image(
            &raster::bitmap_name(id),
            "bitmap.png",
            encoded,
            Some(scale),
            None,
        )
    }

    #[wasm_bindgen(js_name = releaseBitmap)]
    pub fn release_bitmap(&mut self, id: u32) {
        self.released_images.insert(raster::bitmap_name(id));
        self.collect_released_images();
    }

    fn collect_released_images(&mut self) {
        self.released_images.retain(|name| {
            if self
                .motion
                .departures()
                .iter()
                .flat_map(|departure| &departure.snapshot.nodes)
                .any(|node| node.image.as_ref() == Some(name))
            {
                return true;
            }
            if let Some(texture) = self.image_ids.remove(name) {
                self.image_textures.remove(texture);
                self.images.remove(name);
            }
            false
        });
    }

    #[wasm_bindgen(js_name = registerCatalogImage)]
    pub fn register_catalog_image(
        &mut self,
        name: &str,
        path: &str,
        encoded: &[u8],
        scale: u8,
        point_width: Option<f64>,
        point_height: Option<f64>,
    ) -> Result<(), JsValue> {
        if !(1..=3).contains(&scale) {
            return Err(js_error("Asset catalog image scale must be 1, 2, or 3."));
        }
        let point_size = match (point_width, point_height) {
            (None, None) => None,
            (Some(w), Some(h)) if w.is_finite() && w > 0.0 && h.is_finite() && h > 0.0 => {
                Some((w, h))
            }
            _ => {
                return Err(js_error(
                    "Asset catalog image point size must be finite and positive.",
                ));
            }
        };
        self.insert_image(name, path, encoded, Some(f64::from(scale)), point_size)
    }

    #[wasm_bindgen(js_name = registerUnavailableImage)]
    pub fn register_unavailable_image(&mut self, name: String, error: String) {
        self.images
            .entry(name)
            .or_insert(raster::ImageResource::Unavailable(error));
    }

    fn insert_image(
        &mut self,
        name: &str,
        path: &str,
        encoded: &[u8],
        scale: Option<f64>,
        point_size: Option<(f64, f64)>,
    ) -> Result<(), JsValue> {
        if self.image_ids.contains_key(name) {
            return Ok(());
        }
        let mut pixels = raster::decode(path, Cursor::new(encoded))
            .map_err(|error| js_error(format!("Image {name:?}: {error}")))?
            .into_rgba8();
        let (width, height) = pixels.dimensions();
        let limit = self.device.limits().max_texture_dimension_2d;
        if width == 0 || height == 0 || width.max(height) > limit {
            return Err(js_error(format!(
                "Image {name:?} exceeds the device texture limits."
            )));
        }
        // Vello's texture bindings sample premultiplied RGBA.
        for pixel in pixels.pixels_mut() {
            let alpha = u16::from(pixel[3]);
            for channel in &mut pixel.0[..3] {
                *channel = ((u16::from(*channel) * alpha + 127) / 255) as u8;
            }
        }
        let size = wgpu::Extent3d {
            width,
            height,
            depth_or_array_layers: 1,
        };
        self.released_images.remove(name);
        let texture = self.device.create_texture(&wgpu::TextureDescriptor {
            label: Some(name),
            size,
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: wgpu::TextureFormat::Rgba8Unorm,
            usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST,
            view_formats: &[],
        });
        self.queue.write_texture(
            texture.as_image_copy(),
            pixels.as_raw(),
            wgpu::TexelCopyBufferLayout {
                offset: 0,
                bytes_per_row: Some(width * 4),
                rows_per_image: Some(height),
            },
            size,
        );
        let id = TextureId(self.next_image_id);
        self.next_image_id += 1;
        self.image_textures
            .insert(id, texture.create_view(&Default::default()));
        self.image_ids.insert(name.to_owned(), id);
        self.images.insert(
            name.to_owned(),
            raster::ImageResource::Raster(raster::Raster {
                pixels: (width, height),
                catalog_size: point_size.or_else(|| {
                    scale.map(|scale| (f64::from(width) / scale, f64::from(height) / scale))
                }),
            }),
        );
        Ok(())
    }

    pub fn inspect(&self) -> Result<String, JsValue> {
        let nodes: Vec<_> = self
            .scene
            .nodes()
            .iter()
            .filter(|node| {
                (node.is_accessibility_element()
                    || node.web_view.is_some()
                    || (node.context_menu && !node.hit_testing_disabled)
                    || (node.blocks_touch_scroll && !node.hit_testing_disabled))
                    && !node.merged_label
            })
            .map(|node| {
                let opacity = if node.web_view.is_some()
                    || matches!(
                        node.role,
                        Role::TextField | Role::TextEditor | Role::Picker | Role::PickerInput
                    )
                    || node.native
                {
                    self.scene.overlay_opacity(node.opacity_group)
                } else {
                    None
                };
                if node.translation == ScrollOffset::default() && opacity.is_none() {
                    return Cow::Borrowed(node);
                }
                let mut inspected = node.clone();
                inspected.bounds = node.visual_bounds();
                inspected.overlay_opacity = opacity;
                Cow::Owned(inspected)
            })
            .map(BrowserAccessibilityNode::from)
            .collect();
        serde_json::to_string(&nodes).map_err(js_error)
    }

    #[wasm_bindgen(js_name = hasGestureRegions)]
    pub fn has_gesture_regions(&self) -> bool {
        self.scene
            .nodes()
            .iter()
            .any(|node| node.gesture.is_some() && !node.hit_testing_disabled)
    }

    #[wasm_bindgen(js_name = hasMultitouchRegions)]
    pub fn has_multitouch_regions(&self) -> bool {
        self.scene.nodes().iter().any(|node| {
            !node.hit_testing_disabled
                && node.gesture.as_ref().is_some_and(|gesture| {
                    matches!(
                        gesture.spec,
                        crate::GestureSpec::Magnify { .. } | crate::GestureSpec::Rotate { .. }
                    )
                })
        })
    }

    #[wasm_bindgen(js_name = gestureRegions)]
    pub fn gesture_regions(&self, x: f64, y: f64) -> Result<String, JsValue> {
        if !self.contains_point(x, y) {
            return Ok("[]".into());
        }
        let offsets = self.scene.scroll_offsets();
        let regions: Vec<_> = self
            .scene
            .gesture_hits(x, y)
            .into_iter()
            .map(|node| {
                let gesture = node.gesture.as_ref().unwrap();
                let offset = viewport_offset(&offsets, node.scroll_index);
                let rect = scrolled_rect(&node.visual_bounds(), offset);
                serde_json::json!({
                    "id": node.id, "spec": gesture.spec, "priority": gesture.priority,
                    "contextMenu": node.context_menu,
                    "left": rect.x0, "top": rect.y0, "width": rect.width(), "height": rect.height(),
                })
            })
            .collect();
        serde_json::to_string(&regions).map_err(js_error)
    }

    #[wasm_bindgen(js_name = scrollViewports)]
    pub fn scroll_viewports(&self) -> Result<String, JsValue> {
        serde_json::to_string(&self.scene.scroll_viewports).map_err(js_error)
    }

    #[wasm_bindgen(js_name = setScrollOffsets)]
    pub fn set_scroll_offsets(&mut self, json: &str) -> Result<bool, JsValue> {
        let mut offsets: Vec<ScrollOffset> = serde_json::from_str(json).map_err(js_error)?;
        let viewports = &self.scene.scroll_viewports;
        if offsets.len() != viewports.len() {
            return Err(js_error("Scroll offsets must match the current viewports"));
        }

        let mut changed = false;
        for (viewport, offset) in viewports.iter().zip(&mut offsets) {
            *offset = viewport.clamp_offset(*offset);
            changed |= viewport.offset != *offset;
        }
        if !changed {
            return Ok(false);
        }

        let mut scene = std::mem::take(&mut self.scene);
        for (viewport, offset) in scene.scroll_viewports.iter_mut().zip(&mut offsets) {
            std::mem::swap(&mut viewport.offset, offset);
        }
        let result = self.draw(&scene, &self.motion.departures().to_vec());
        if result.is_err() {
            for (viewport, previously) in scene.scroll_viewports.iter_mut().zip(offsets) {
                viewport.offset = previously;
            }
        }
        self.scene = scene;
        result.map(|()| {
            self.scene
                .geometry_readers
                .iter()
                .any(|reader| reader.scroll_index.is_some())
        })
    }

    fn retain_scroll(&self, scene: &mut Scene) {
        let previous: BTreeMap<_, _> = self
            .scene
            .scroll_viewports
            .iter()
            .map(|viewport| (viewport.id, viewport))
            .collect();
        for viewport in &mut scene.scroll_viewports {
            if let Some(old) = previous.get(&viewport.id)
                && viewport.position.map(|position| position.revision)
                    == old.position.map(|position| position.revision)
            {
                viewport.offset = viewport.clamp_offset(old.offset);
            }
        }
    }

    fn commit(
        &mut self,
        mut scene: Scene,
        retain_scroll: bool,
        motion: SceneMotion,
    ) -> Result<(), JsValue> {
        if retain_scroll {
            self.retain_scroll(&mut scene);
        }
        self.draw(&scene, motion.departures())?;
        self.has_animated_progress = scene.nodes().iter().any(|node| {
            node.progress_indicator
                .as_ref()
                .is_some_and(|indicator| indicator.diameter.is_some())
        });
        self.scene = scene;
        self.motion = motion;
        self.collect_released_images();
        Ok(())
    }

    #[wasm_bindgen(js_name = hitTest)]
    pub fn hit_test(&self, x: f64, y: f64) -> Option<u32> {
        if self.contains_point(x, y) {
            self.scene.hit_test(x, y)
        } else {
            None
        }
    }
}

impl BrowserEngine {
    fn contains_point(&self, x: f64, y: f64) -> bool {
        (0.0..f64::from(self.width)).contains(&x) && (0.0..f64::from(self.height)).contains(&y)
    }

    fn surface_transform(&self) -> Affine {
        Affine::scale_non_uniform(
            f64::from(self.surface_config.width) / f64::from(self.width),
            f64::from(self.surface_config.height) / f64::from(self.height),
        )
    }

    fn draw(&mut self, scene: &Scene, departures: &[Departure]) -> Result<(), JsValue> {
        let pixel_width = self.surface_config.width as u16;
        let pixel_height = self.surface_config.height as u16;
        let mut drawing = DrawScene::new(pixel_width, pixel_height);
        drawing.set_transform(self.surface_transform());
        let offsets = scene.scroll_offsets();
        let mut at_group_end = BTreeMap::<usize, Vec<_>>::new();
        let mut after_scene = Vec::new();
        let mut live_scroll = BTreeMap::new();
        if !departures.is_empty() {
            live_scroll.extend(
                scene
                    .scroll_viewports
                    .iter()
                    .map(|viewport| viewport.id)
                    .zip(offsets.iter().copied()),
            );
            let live_opacity: BTreeMap<_, _> = scene
                .opacities
                .iter()
                .enumerate()
                .map(|(index, group)| (group.id, index))
                .collect();
            for departure in departures {
                // Draw within the deepest retained opacity layer so the removal and
                // its surviving siblings are still composited together.
                let anchor =
                    departure
                        .snapshot
                        .opacity_ancestors
                        .iter()
                        .rev()
                        .find_map(|(id, position)| {
                            live_opacity.get(id).map(|index| (*index, position + 1))
                        });
                if let Some((index, ancestors)) = anchor {
                    at_group_end
                        .entry(index)
                        .or_default()
                        .push((departure, ancestors));
                } else {
                    after_scene.push(departure);
                }
            }
        }
        self.draw_list(
            &mut drawing,
            PaintList {
                nodes: scene.nodes(),
                events: &scene.paint_events,
                offsets: &offsets,
                translation: ScrollOffset::default(),
            },
            |group| scene.paint_opacity(group),
            |engine, drawing, group| {
                if let PaintGroup::Opacity(index) = group
                    && let Some(departures) = at_group_end.remove(&index)
                {
                    for (departure, ancestors) in departures {
                        engine.draw_departure(drawing, departure, &live_scroll, ancestors)?;
                    }
                }
                Ok(())
            },
        )?;
        for departure in after_scene {
            self.draw_departure(&mut drawing, departure, &live_scroll, 0)?;
        }

        let frame = match self.surface.get_current_texture() {
            wgpu::CurrentSurfaceTexture::Success(frame)
            | wgpu::CurrentSurfaceTexture::Suboptimal(frame) => frame,
            error => {
                return Err(js_error(format!(
                    "Could not acquire a WebGPU frame: {error:?}"
                )));
            }
        };
        let view = frame.texture.create_view(&Default::default());
        let mut encoder = self.device.create_command_encoder(&Default::default());
        self.renderer
            .render(
                &drawing,
                &mut self.resources,
                &mut encoder,
                RenderTarget {
                    view: &view,
                    depth_view: None,
                },
                &self.image_textures,
                RenderOptions::default(),
            )
            .map_err(js_error)?;
        self.queue.submit([encoder.finish()]);
        self.queue.present(frame);
        Ok(())
    }

    fn draw_departure(
        &mut self,
        drawing: &mut DrawScene,
        departure: &Departure,
        live_scroll: &BTreeMap<u64, ScrollOffset>,
        skip_ancestors: usize,
    ) -> Result<(), JsValue> {
        let snapshot = &departure.snapshot;
        let offsets: Vec<_> = snapshot
            .scroll_anchors
            .iter()
            .map(|(id, fallback)| live_scroll.get(id).copied().unwrap_or(*fallback))
            .collect();
        let opacity = |group| match group {
            PaintGroup::Opacity(index) => snapshot.opacities[index],
            PaintGroup::Transition(_) => unreachable!("snapshot groups retain only opacity"),
        };
        let mut layers = 0;
        for event in &snapshot.ancestors[skip_ancestors..] {
            match event {
                PaintEvent::BeginClip { paint: true, .. } => {
                    push_clip(drawing, event, &offsets, ScrollOffset::default());
                    layers += 1;
                }
                PaintEvent::BeginClip { paint: false, .. } => {}
                PaintEvent::BeginGroup(group) => {
                    layers += usize::from(push_opacity(drawing, opacity(*group)));
                }
                _ => unreachable!("snapshot ancestors open paint layers"),
            }
        }
        layers += usize::from(push_opacity(drawing, departure.effect.opacity));
        self.draw_list(
            drawing,
            PaintList {
                nodes: &snapshot.nodes,
                events: &snapshot.events,
                offsets: &offsets,
                translation: departure.effect.offset,
            },
            opacity,
            |_, _, _| Ok(()),
        )?;
        for _ in 0..layers {
            drawing.pop_layer();
        }
        Ok(())
    }

    fn draw_list(
        &mut self,
        drawing: &mut DrawScene,
        list: PaintList<'_>,
        opacity: impl Fn(PaintGroup) -> f32,
        mut end_group: impl FnMut(&mut Self, &mut DrawScene, PaintGroup) -> Result<(), JsValue>,
    ) -> Result<(), JsValue> {
        let viewport = Rect::new(0.0, 0.0, f64::from(self.width), f64::from(self.height));
        let mut visible = vec![viewport];
        let mut events = list.events.iter().peekable();
        let mut layers = Vec::new();
        for index in 0..=list.nodes.len() {
            while let Some((_, event)) = events.next_if(|(at, _)| *at == index) {
                match event {
                    PaintEvent::BeginClip { paint: true, .. } => {
                        let bounds = push_clip(drawing, event, list.offsets, list.translation);
                        visible.push(visible.last().expect("viewport clip").intersect(bounds));
                    }
                    PaintEvent::EndClip { paint: true } => {
                        visible.pop();
                        drawing.pop_layer();
                    }
                    PaintEvent::BeginClip { paint: false, .. }
                    | PaintEvent::EndClip { paint: false } => {}
                    PaintEvent::BeginGroup(group) => {
                        layers.push((*group, push_opacity(drawing, opacity(*group))));
                    }
                    PaintEvent::EndGroup => {
                        let (group, pushed) = layers.pop().expect("balanced paint groups");
                        end_group(self, drawing, group)?;
                        if pushed {
                            drawing.pop_layer();
                        }
                    }
                }
            }
            if let Some(node) = list.nodes.get(index) {
                let scroll = viewport_offset(list.offsets, node.scroll_index);
                self.draw_node(
                    drawing,
                    node,
                    ScrollOffset {
                        x: scroll.x - node.translation.x - list.translation.x,
                        y: scroll.y - node.translation.y - list.translation.y,
                    },
                    *visible.last().expect("viewport clip"),
                )?;
            }
        }
        Ok(())
    }

    fn draw_node(
        &mut self,
        drawing: &mut DrawScene,
        node: &Node,
        offset: ScrollOffset,
        viewport: Rect,
    ) -> Result<(), JsValue> {
        if viewport.is_zero_area()
            || node.accessibility_only
            || matches!(node.role, Role::TextEditor | Role::Picker)
        {
            return Ok(());
        }
        let mut rect = scrolled_rect(&node.bounds, offset);
        // Align the divider's thin axis after scrolling, in backing pixels.
        // Its logical bounds still participate in layout at the display scale.
        match node.divider_axis {
            Some(crate::layout::Axis::Vertical) => {
                let scale = f64::from(self.surface_config.height) / f64::from(self.height);
                let y = (rect.y0 * scale).round();
                rect.y0 = y / scale;
                rect.y1 = (y + 1.0) / scale;
            }
            Some(crate::layout::Axis::Horizontal) => {
                let scale = f64::from(self.surface_config.width) / f64::from(self.width);
                let x = (rect.x0 * scale).round();
                rect.x0 = x / scale;
                rect.x1 = (x + 1.0) / scale;
            }
            None => {}
        }
        let [red, green, blue, alpha] = node.rgba();
        let color = Color::from_rgba8(red, green, blue, alpha);
        if let Some(shape) = &node.shape {
            if shape.stroke.as_ref().is_none_or(|stroke| stroke.inset)
                && rect.intersect(viewport).is_zero_area()
            {
                return Ok(());
            }
            let fill = shape.animated_fill.map_or(color, |sample| {
                let srgb = sample.un_premultiply().convert::<::color::Srgb>();
                Color::new(srgb.components.map(|channel| channel.clamp(0.0, 1.0)))
            });
            drawing.set_paint(fill);
            draw_shape(drawing, rect, shape);
            return Ok(());
        }

        let clip = rect.intersect(viewport);
        if clip.is_zero_area() {
            return Ok(());
        }
        if let Some(surface) = &node.surface {
            draw_surface(drawing, rect, surface);
            return Ok(());
        }
        if let Some(commands) = &node.canvas {
            draw_canvas(drawing, rect, clip, commands, self.surface_transform());
            return Ok(());
        }
        if let Some(indicator) = &node.progress_indicator {
            draw_progress(drawing, rect, indicator, self.paint_timestamp);
            return Ok(());
        }
        if node.role == Role::Progress {
            return Ok(());
        }
        if let Some(name) = &node.image {
            if node.image_tint.is_some_and(|rgba| rgba[3] == 0) {
                return Ok(());
            }
            let Some((raster::ImageResource::Raster(image), id)) =
                self.images.get(name).zip(self.image_ids.get(name))
            else {
                return Err(js_error(format!("Image {name:?} was not loaded.")));
            };
            let (width, height) = image.pixels;
            if node.image_tint.is_some() {
                // Isolate the image alpha from the scene underneath it.
                drawing.push_layer(None, None, None, None, None);
            }
            drawing.set_paint(Image {
                image: ImageSource::external_texture(*id, TextureRegion::Full, true),
                sampler: ImageSampler::default(),
            });
            drawing.set_paint_transform(
                Affine::translate((rect.x0, rect.y0))
                    * Affine::scale_non_uniform(
                        rect.width() / f64::from(width),
                        rect.height() / f64::from(height),
                    ),
            );
            drawing.fill_rect(&clip);
            drawing.reset_paint_transform();
            if let Some([red, green, blue, alpha]) = node.image_tint {
                drawing.push_blend_layer(BlendMode::new(Mix::Normal, Compose::SrcIn));
                drawing.set_paint(Color::from_rgba8(red, green, blue, alpha));
                // The mask supplies the edge coverage, including at fractional bounds.
                let pixel_width = f64::from(self.width) / f64::from(self.surface_config.width);
                let pixel_height = f64::from(self.height) / f64::from(self.surface_config.height);
                drawing.fill_rect(&clip.inflate(pixel_width, pixel_height));
                drawing.pop_layer();
                drawing.pop_layer();
            }
            return Ok(());
        }
        if let Some(chrome) = node.button_chrome {
            let radius = 8.0;
            drawing.set_paint(color);
            drawing.fill_path(&rect.to_rounded_rect(radius).to_path(0.1));
            if matches!(chrome, ButtonChrome::Bordered) && rect.width().min(rect.height()) > 2.0 {
                let [r, g, b] = if node.enabled {
                    [73, 117, 183]
                } else {
                    [129, 143, 164]
                };
                drawing.set_paint(Color::from_rgb8(r, g, b));
                drawing.set_stroke(Stroke::new(2.0));
                drawing.stroke_path(&rect.inset(-1.0).to_rounded_rect(radius - 1.0).to_path(0.1));
            }
        } else if node.role != Role::Text {
            drawing.set_paint(color);
            drawing.fill_rect(&clip);
        }
        if !node.shaped_label.runs.is_empty() {
            let ink = match node.foreground {
                Some([red, green, blue, alpha]) => Color::from_rgba8(red, green, blue, alpha),
                None => {
                    let [red, green, blue] = node.ink.unwrap_or(if node.role == Role::Text {
                        [238, 242, 255]
                    } else {
                        [10, 16, 26]
                    });
                    Color::from_rgb8(red, green, blue)
                }
            };
            let label = node
                .label_bounds
                .as_ref()
                .map_or(rect, |bounds| scrolled_rect(bounds, offset));
            self.draw_label(drawing, label, clip, &node.shaped_label, ink)?;
        }
        Ok(())
    }

    fn draw_label(
        &mut self,
        drawing: &mut DrawScene,
        rect: Rect,
        clip: Rect,
        label: &ShapedLabel,
        ink: Color,
    ) -> Result<(), JsValue> {
        let center = rect.center();
        let left = (center.x - label.advance / 2.0).max(rect.x0);
        let baseline = center.y + label.baseline_offset;

        drawing.push_clip_layer(&clip.to_path(0.1));
        drawing.set_paint(ink);
        for run in &label.runs {
            let font = self
                .label_fonts
                .get(&run.font)
                .ok_or_else(|| js_error("Shaped font is missing"))?;
            let glyphs = run.glyphs.iter().map(|glyph| Glyph {
                id: glyph.id,
                x: (left + glyph.x) as f32,
                y: (baseline + glyph.y) as f32,
            });
            drawing
                .glyph_run(&mut self.resources, font)
                .font_size(run.size)
                .normalized_coords(&run.coordinates)
                .fill_glyphs(glyphs)
                .map_err(js_error)?;
        }
        drawing.pop_layer();
        Ok(())
    }
}

fn backing_size(width: u16, height: u16, scale: f64, device_limit: u32) -> (u16, u16) {
    let limit = f64::from(device_limit.min(u32::from(u16::MAX)));
    let max_scale = limit / f64::from(width.max(height));
    let scale = if scale.is_finite() && scale > 0.0 {
        scale
    } else {
        1.0
    }
    .min(max_scale);
    let pixels = |points| (f64::from(points) * scale).round().clamp(1.0, limit) as u16;
    (pixels(width), pixels(height))
}

fn remote_image_name(id: u32) -> String {
    format!("pilotclaw:remote-image/{id}")
}

struct PaintList<'a> {
    nodes: &'a [Node],
    events: &'a [(usize, PaintEvent)],
    offsets: &'a [ScrollOffset],
    translation: ScrollOffset,
}

fn push_opacity(drawing: &mut DrawScene, opacity: f32) -> bool {
    if opacity >= 1.0 {
        return false;
    }
    drawing.push_opacity_layer(opacity);
    true
}

fn push_clip(
    drawing: &mut DrawScene,
    clip: &PaintEvent,
    offsets: &[ScrollOffset],
    extra: ScrollOffset,
) -> Rect {
    let PaintEvent::BeginClip {
        bounds,
        shape,
        scroll_index,
        translation,
        ..
    } = clip
    else {
        unreachable!("only begin-clip events open layers")
    };
    let scroll = viewport_offset(offsets, *scroll_index);
    let rect = scrolled_rect(
        bounds,
        ScrollOffset {
            x: scroll.x - translation.x - extra.x,
            y: scroll.y - translation.y - extra.y,
        },
    );
    drawing.push_clip_layer(&shape_path(rect, *shape, 0.0));
    rect
}

fn scrolled_rect(bounds: &Bounds, offset: ScrollOffset) -> Rect {
    Rect::new(
        bounds.left - offset.x,
        bounds.top - offset.y,
        bounds.right - offset.x,
        bounds.bottom - offset.y,
    )
}

const PROGRESS_SPOKES: usize = 8;

fn progress_step(timestamp: f64) -> usize {
    (timestamp / 100.0) as usize % PROGRESS_SPOKES
}

fn draw_progress(
    drawing: &mut DrawScene,
    bounds: Rect,
    indicator: &ProgressIndicator,
    timestamp: f64,
) {
    let [r, g, b, alpha] = indicator.rgba;
    let ink = Color::from_rgba8(r, g, b, alpha);
    if indicator.diameter.is_some() {
        // iOS keeps the spinner moving with Reduce Motion and with a supplied value.
        let step = progress_step(timestamp);
        let center = bounds.center();
        let radius = bounds.width().min(bounds.height()) / 2.0;
        let width = radius * 0.24;
        drawing.set_stroke(Stroke::new(width).with_caps(Cap::Round));
        for spoke in 0..PROGRESS_SPOKES {
            let angle = std::f64::consts::TAU * spoke as f64 / PROGRESS_SPOKES as f64;
            let (sin, cos) = angle.sin_cos();
            let direction = vello_gpu::kurbo::Vec2::new(sin, -cos);
            let age = (step + PROGRESS_SPOKES - spoke) % PROGRESS_SPOKES;
            drawing.set_paint(ink.multiply_alpha(1.0 - 0.11 * age as f32));
            let mut line = BezPath::new();
            line.move_to(center + direction * (radius * 0.46));
            line.line_to(center + direction * (radius - width / 2.0));
            drawing.stroke_path(&line);
        }
    } else {
        let radius = bounds.height() / 2.0;
        drawing.set_paint(Color::from_rgba8(120, 120, 128, 51));
        drawing.fill_path(&bounds.to_rounded_rect(radius).to_path(0.1));
        if let Some(fraction) = indicator.fraction.filter(|fraction| *fraction > 0.0) {
            let right = bounds.x0 + bounds.width() * fraction.min(1.0);
            let fill = Rect::new(bounds.x0, bounds.y0, right, bounds.y1);
            drawing.set_paint(ink);
            drawing.fill_path(&fill.to_rounded_rect(radius).to_path(0.1));
        }
    }
}

fn draw_shape(drawing: &mut DrawScene, bounds: Rect, shape: &PaintShape) {
    let Some(stroke) = &shape.stroke else {
        drawing.fill_path(&shape_path(bounds, shape.spec, 0.0));
        return;
    };
    if stroke.width == 0.0 {
        return;
    }
    let inset = if stroke.inset {
        stroke.width / 2.0
    } else {
        0.0
    };
    if 2.0 * inset >= bounds.width().min(bounds.height()) {
        return;
    }
    drawing.set_stroke(renderer_stroke(stroke));
    drawing.stroke_path(&shape_path(bounds, shape.spec, inset));
}

fn draw_surface(drawing: &mut DrawScene, rect: Rect, surface: &PaintSurface) {
    let path = shape_path(rect, surface.shape, 0.0);
    match surface.style {
        SurfaceStyle::Material { rgba: [r, g, b, a] } => {
            drawing.set_paint(Color::from_rgba8(r, g, b, a));
            drawing.fill_path(&path);
        }
        SurfaceStyle::Glass { dark, clear, tint } => {
            let strength = if clear { 0.36 } else { 1.0 };
            let (light, shade) = if dark {
                (
                    Color::from_rgba8(125, 151, 174, 104),
                    Color::from_rgba8(19, 27, 41, 152),
                )
            } else {
                (
                    Color::from_rgba8(252, 255, 255, 147),
                    Color::from_rgba8(204, 222, 239, 74),
                )
            };
            let gradient = Gradient::new_linear(rect.origin(), (rect.x1, rect.y1));
            drawing.push_clip_layer(&path);
            drawing.set_paint(
                gradient
                    .clone()
                    .with_stops([light, shade])
                    .multiply_alpha(strength),
            );
            drawing.fill_rect(&rect);
            if let Some([r, g, b, a]) = tint {
                drawing.set_paint(Color::from_rgba8(r, g, b, a).multiply_alpha(0.48));
                drawing.fill_rect(&rect);
            }
            drawing.set_paint(gradient.with_stops([
                Color::from_rgba8(255, 255, 255, if dark { 142 } else { 211 }),
                Color::from_rgba8(160, 187, 210, if dark { 64 } else { 105 }),
            ]));
            drawing.set_stroke(Stroke::new(2.0));
            drawing.stroke_path(&path);
            drawing.pop_layer();
        }
    }
}

fn renderer_stroke(stroke: &StrokeSpec) -> Stroke {
    let cap = match stroke.cap {
        StrokeCap::Butt => Cap::Butt,
        StrokeCap::Round => Cap::Round,
        StrokeCap::Square => Cap::Square,
    };
    let join = match stroke.join {
        StrokeJoin::Miter => Join::Miter,
        StrokeJoin::Round => Join::Round,
        StrokeJoin::Bevel => Join::Bevel,
    };
    Stroke::new(stroke.width)
        .with_caps(cap)
        .with_join(join)
        .with_dashes(stroke.phase, stroke.dash.iter().copied())
}

fn draw_canvas(
    drawing: &mut DrawScene,
    rect: Rect,
    clip: Rect,
    commands: &[CanvasCommand],
    base_transform: Affine,
) {
    let base = base_transform * Affine::translate((rect.x0, rect.y0));
    drawing.push_clip_layer(&clip.to_path(0.1));
    for command in commands {
        let path = canvas_path(&command.path);
        let [r, g, b, a] = command.rgba;
        drawing.set_transform(base * Affine::new(command.transform));
        drawing.set_paint(Color::from_rgba8(r, g, b, a));
        if let Some(stroke) = &command.stroke {
            drawing.set_stroke(renderer_stroke(stroke));
            drawing.stroke_path(&path);
        } else {
            let fill = if command.even_odd {
                Fill::EvenOdd
            } else {
                Fill::NonZero
            };
            drawing.set_fill_rule(fill);
            drawing.fill_path(&path);
        }
    }
    drawing.set_transform(base_transform);
    drawing.set_fill_rule(Fill::NonZero);
    drawing.pop_layer();
}

fn canvas_path(elements: &[CanvasPathElement]) -> BezPath {
    let mut path = BezPath::new();
    for element in elements {
        match *element {
            CanvasPathElement::Move { x, y } => path.move_to((x, y)),
            CanvasPathElement::Line { x, y } => path.line_to((x, y)),
            CanvasPathElement::Curve {
                x,
                y,
                cx1,
                cy1,
                cx2,
                cy2,
            } => {
                path.curve_to((cx1, cy1), (cx2, cy2), (x, y));
            }
            CanvasPathElement::Ellipse {
                x,
                y,
                radius_x,
                radius_y,
            } => {
                path.extend(Ellipse::new((x, y), (radius_x, radius_y), 0.0).path_elements(0.1));
            }
            CanvasPathElement::Arc {
                x,
                y,
                radius,
                start,
                end,
                clockwise,
            } => {
                let direction = if clockwise { -1.0 } else { 1.0 };
                let delta = (end - start) * direction;
                let turn = std::f64::consts::TAU;
                let sweep = if delta.abs() >= turn {
                    turn
                } else {
                    delta.rem_euclid(turn)
                };
                let arc = PathArc::new((x, y), (radius, radius), start, sweep * direction, 0.0);
                for element in arc.path_elements(0.1) {
                    if let PathEl::MoveTo(point) = element
                        && !path.elements().is_empty()
                    {
                        path.line_to(point);
                    } else {
                        path.push(element);
                    }
                }
            }
            CanvasPathElement::Close { .. } => path.close_path(),
        }
    }
    path
}

fn js_error(error: impl Display) -> JsValue {
    JsError::new(&error.to_string()).into()
}
