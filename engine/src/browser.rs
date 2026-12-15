use std::fmt::Display;

use glifo::Glyph;
use skrifa::{
    FontRef, MetadataProvider,
    instance::{LocationRef, Size},
};
use vello_gpu::{
    RenderOptions, RenderTarget, RenderTargetConfig, Renderer, Resources, Scene as DrawScene,
    TextureBindings,
    kurbo::{Rect, Shape},
    peniko::{Color, FontData},
};
use wasm_bindgen::prelude::*;
use web_sys::HtmlCanvasElement;

use crate::{LABEL_FONT, LABEL_SIZE, Role, Scene};

#[wasm_bindgen]
pub struct BrowserEngine {
    surface: wgpu::Surface<'static>,
    device: wgpu::Device,
    queue: wgpu::Queue,
    renderer: Renderer,
    resources: Resources,
    label_font: FontData,
    scene: Scene,
    scroll_offset: f64,
    width: u16,
    height: u16,
}

#[wasm_bindgen]
impl BrowserEngine {
    pub async fn create(canvas: HtmlCanvasElement) -> Result<BrowserEngine, JsValue> {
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
        let config = surface
            .get_default_config(&adapter, width.into(), height.into())
            .ok_or_else(|| js_error("No supported WebGPU surface format"))?;
        surface.configure(&device, &config);
        let (renderer, resources) = Renderer::new(
            &device,
            &queue,
            &RenderTargetConfig {
                format: config.format,
                width,
                height,
            },
        );

        Ok(Self {
            surface,
            device,
            queue,
            renderer,
            resources,
            label_font: FontData::new(LABEL_FONT.to_vec().into(), 0),
            scene: Scene::default(),
            scroll_offset: 0.0,
            width,
            height,
        })
    }

    #[wasm_bindgen(js_name = setScene)]
    pub fn set_scene(&mut self, json: &str) -> Result<(), JsValue> {
        let scene = Scene::from_json(json).map_err(js_error)?;
        self.commit(scene)
    }

    #[wasm_bindgen(js_name = setTree)]
    pub fn set_tree(&mut self, json: &str) -> Result<(), JsValue> {
        let scene = Scene::from_tree(json, self.width, self.height).map_err(js_error)?;
        self.commit(scene)
    }

    pub fn inspect(&self) -> Result<String, JsValue> {
        let nodes: Vec<_> = self
            .scene
            .nodes()
            .iter()
            .filter(|node| node.role != Role::Decoration)
            .collect();
        serde_json::to_string(&nodes).map_err(js_error)
    }

    #[wasm_bindgen(js_name = contentHeight)]
    pub fn content_height(&self) -> f64 {
        f64::from(self.height) + self.scene.scroll_limit()
    }

    #[wasm_bindgen(js_name = setScrollOffset)]
    pub fn set_scroll_offset(&mut self, offset: f64) -> Result<(), JsValue> {
        if !offset.is_finite() {
            return Err(js_error("Scroll offset must be finite"));
        }
        let offset = offset.clamp(0.0, self.scene.scroll_limit());
        if offset != self.scroll_offset {
            let scene = std::mem::take(&mut self.scene);
            let result = self.draw(&scene, offset);
            self.scene = scene;
            result?;
            self.scroll_offset = offset;
        }
        Ok(())
    }

    fn commit(&mut self, scene: Scene) -> Result<(), JsValue> {
        let offset = self.scroll_offset.min(scene.scroll_limit());
        self.draw(&scene, offset)?;
        self.scene = scene;
        self.scroll_offset = offset;
        Ok(())
    }

    #[wasm_bindgen(js_name = hitTest)]
    pub fn hit_test(&self, x: f64, y: f64) -> Option<u32> {
        if (0.0..f64::from(self.width)).contains(&x) && (0.0..f64::from(self.height)).contains(&y) {
            self.scene.hit_test(x, y + self.scroll_offset)
        } else {
            None
        }
    }
}

impl BrowserEngine {
    fn draw(&mut self, scene: &Scene, offset: f64) -> Result<(), JsValue> {
        let mut drawing = DrawScene::new(self.width, self.height);
        let width = f64::from(self.width);
        let height = f64::from(self.height);

        for node in scene.nodes() {
            let bounds = &node.bounds;
            let rect = Rect::new(
                bounds.left,
                bounds.top - offset,
                bounds.right,
                bounds.bottom - offset,
            );
            let clip = Rect::new(
                bounds.left.clamp(0.0, width),
                (bounds.top - offset).clamp(0.0, height),
                bounds.right.clamp(0.0, width),
                (bounds.bottom - offset).clamp(0.0, height),
            );
            if !clip.is_zero_area() {
                if node.role != Role::Text {
                    let [red, green, blue] = node.rgb;
                    drawing.set_paint(Color::from_rgba8(
                        red,
                        green,
                        blue,
                        node.alpha.unwrap_or(255),
                    ));
                    drawing.fill_rect(&clip);
                }
                if let Some(label) = node.label.as_deref() {
                    let [red, green, blue] = node.ink.unwrap_or(if node.role == Role::Text {
                        [238, 242, 255]
                    } else {
                        [10, 16, 26]
                    });
                    let ink = Color::from_rgb8(red, green, blue);
                    match node.role {
                        Role::Toggle => {
                            let suffix = if node.checked == Some(true) {
                                "On"
                            } else {
                                "Off"
                            };
                            let text = if label.is_empty() {
                                suffix.to_owned()
                            } else {
                                format!("{label}  ·  {suffix}")
                            };
                            self.draw_label(&mut drawing, rect, clip, &text, ink)?;
                        }
                        Role::TextField => {
                            let text = node
                                .value
                                .as_deref()
                                .filter(|s| !s.is_empty())
                                .unwrap_or(label);
                            self.draw_label(&mut drawing, rect, clip, text, ink)?;
                        }
                        _ if !label.is_empty() => {
                            self.draw_label(&mut drawing, rect, clip, label, ink)?
                        }
                        _ => {}
                    }
                }
            }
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
                &TextureBindings::new(),
                RenderOptions::default(),
            )
            .map_err(js_error)?;
        self.queue.submit([encoder.finish()]);
        self.queue.present(frame);
        Ok(())
    }

    fn draw_label(
        &mut self,
        drawing: &mut DrawScene,
        rect: Rect,
        clip: Rect,
        label: &str,
        ink: Color,
    ) -> Result<(), JsValue> {
        let font = FontRef::new(LABEL_FONT).map_err(js_error)?;
        let size = Size::new(LABEL_SIZE);
        let location = LocationRef::default();
        let metrics = font.metrics(size, location);
        let advances = font.glyph_metrics(size, location);
        let charmap = font.charmap();
        let mut width = 0.0;
        let mut glyphs: Vec<_> = label
            .chars()
            .map(|character| {
                let id = charmap.map(character).unwrap_or_default();
                let glyph = Glyph {
                    id: id.to_u32(),
                    x: width,
                    y: 0.0,
                };
                width += advances.advance_width(id).unwrap_or(0.0);
                glyph
            })
            .collect();

        let center = rect.center();
        let left = (center.x as f32 - width / 2.0).max(rect.x0 as f32);
        let baseline = center.y as f32 + (metrics.ascent + metrics.descent) / 2.0;
        for glyph in &mut glyphs {
            glyph.x += left;
            glyph.y = baseline;
        }

        drawing.push_clip_layer(&clip.to_path(0.1));
        drawing.set_paint(ink);
        let result = drawing
            .glyph_run(&mut self.resources, &self.label_font)
            .font_size(LABEL_SIZE)
            .fill_glyphs(glyphs.into_iter());
        drawing.pop_layer();
        result.map_err(js_error)
    }
}

fn js_error(error: impl Display) -> JsValue {
    JsError::new(&error.to_string()).into()
}
