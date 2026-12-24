use pilotclaw_layout::text::{FontResources, LabelStyle, ShapedLabel, shape_with_style};
use serde::{Deserialize, Serialize};
use std::{borrow::Cow, collections::HashSet};

#[cfg(all(target_arch = "wasm32", not(target_os = "wasi")))]
mod browser;
mod canvas;
mod layout;
pub use layout::safe_area::{SafeAreaInsets, SafeAreaRegions};
#[cfg_attr(not(any(test, target_arch = "wasm32")), allow(dead_code))]
mod motion;
pub mod raster;
mod shape;

#[derive(Clone, Copy, Default, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Role {
    Text,
    Image,
    Decoration,
    #[default]
    Button,
    Toggle,
    TextField,
    TextEditor,
    Picker,
    Slider,
    PickerInput,
    Progress,
}

#[derive(Clone, Deserialize, Serialize)]
struct SliderRange {
    minimum: f64,
    maximum: f64,
    value: f64,
    #[serde(skip_serializing_if = "Option::is_none")]
    step: Option<f64>,
}

#[derive(Clone, Copy, Deserialize, Serialize)]
#[serde(rename_all = "kebab-case")]
enum PickerInputKind {
    Date,
    Time,
    #[serde(rename = "datetime-local")]
    DateTime,
    Color,
}

#[derive(Clone, Deserialize, Serialize)]
struct PickerInput {
    kind: PickerInputKind,
    value: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    minimum: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    maximum: Option<String>,
}

#[derive(Clone, Copy, Default, Deserialize)]
#[serde(transparent)]
struct AccessibilityTraits(u16);

impl AccessibilityTraits {
    const BUTTON: u16 = 1 << 0;
    const HEADER: u16 = 1 << 1;
    const SELECTED: u16 = 1 << 2;
    const LINK: u16 = 1 << 3;
    const SEARCH_FIELD: u16 = 1 << 4;
    const IMAGE: u16 = 1 << 5;
    const STATIC_TEXT: u16 = 1 << 6;
    const UPDATES_FREQUENTLY: u16 = 1 << 7;
    const TOGGLE: u16 = 1 << 8;

    fn for_role(role: Role) -> Self {
        Self(match role {
            Role::Button => Self::BUTTON,
            Role::Toggle => Self::TOGGLE,
            Role::Text => Self::STATIC_TEXT,
            Role::Image => Self::IMAGE,
            _ => 0,
        })
    }

    fn apply(&mut self, adding: Self, removing: Self) {
        self.0 = (self.0 | adding.0) & !removing.0;
    }

    fn merge_for_group(&mut self, child: Self) {
        self.0 |= child.0 & (Self::HEADER | Self::SELECTED | Self::UPDATES_FREQUENTLY);
    }

    #[cfg(target_arch = "wasm32")]
    fn contains(self, trait_bit: u16) -> bool {
        self.0 & trait_bit != 0
    }
}

#[derive(Clone, Copy, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
enum AccessibilityGrouping {
    Combine,
    Contain,
    Ignore,
}

#[derive(Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase", rename_all_fields = "camelCase")]
enum GestureSpec {
    Drag {
        minimum_distance: f64,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        drop_group: Option<u32>,
    },
    DropTarget {
        group: u32,
    },
    Tap {
        count: u32,
    },
    Swipe {
        directions: u8,
    },
    RowSwipe {
        #[serde(rename = "scrollID")]
        scroll_id: u32,
        left: bool,
        right: bool,
    },
    PullToRefresh {
        #[serde(rename = "scrollID")]
        scroll_id: u32,
    },
    LongPress {
        minimum_duration: f64,
        maximum_distance: f64,
        reports_pressing: bool,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        reports_movement: Option<bool>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        drop_group: Option<u32>,
    },
    Magnify {
        minimum_scale_delta: f64,
    },
    Rotate {
        minimum_angle_delta: f64,
    },
}

#[derive(Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
enum GesturePriority {
    Normal,
    High,
    Simultaneous,
    Passive,
}

#[derive(Clone)]
struct GestureRegion {
    #[cfg_attr(not(target_arch = "wasm32"), allow(dead_code))]
    spec: GestureSpec,
    #[cfg_attr(not(target_arch = "wasm32"), allow(dead_code))]
    priority: GesturePriority,
    parent: Option<u32>,
}

#[derive(Clone, Copy, Default, Deserialize, Serialize, PartialEq)]
#[serde(rename_all = "camelCase")]
enum ScrollAxis {
    None,
    Horizontal,
    #[default]
    Vertical,
    Both,
}

impl ScrollAxis {
    fn horizontal(self) -> bool {
        matches!(self, Self::Horizontal | Self::Both)
    }

    fn vertical(self) -> bool {
        matches!(self, Self::Vertical | Self::Both)
    }
}

#[derive(Clone, Copy, Default, Deserialize, Serialize, PartialEq)]
#[serde(deny_unknown_fields)]
struct ScrollOffset {
    x: f64,
    y: f64,
}

#[derive(Clone, Copy, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct ScrollPosition {
    revision: u32,
    x: f64,
    y: f64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    animated: Option<bool>,
    #[serde(
        default,
        rename = "snapInterval",
        skip_serializing_if = "Option::is_none"
    )]
    snap_interval: Option<f64>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct ScrollViewport {
    id: u64,
    parent: Option<usize>,
    bounds: Bounds,
    axis: ScrollAxis,
    content_width: f64,
    content_height: f64,
    #[serde(skip_serializing_if = "is_false")]
    hit_testing_disabled: bool,
    scroll_enabled: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    list_gestures: Option<ListGestures>,
    #[serde(skip)]
    hosted_layout: Option<usize>,
    #[serde(skip_serializing_if = "Option::is_none")]
    position: Option<ScrollPosition>,
    #[serde(skip)]
    offset: ScrollOffset,
}

#[derive(Clone, Copy, Deserialize, Serialize)]
struct ListGestures {
    swipe: bool,
    refresh: bool,
}

impl ScrollViewport {
    fn max_offset(&self) -> ScrollOffset {
        ScrollOffset {
            x: (self.content_width - (self.bounds.right - self.bounds.left)).max(0.0),
            y: (self.content_height - (self.bounds.bottom - self.bounds.top)).max(0.0),
        }
    }

    fn clamp_offset(&self, offset: ScrollOffset) -> ScrollOffset {
        let limit = self.max_offset();
        ScrollOffset {
            x: offset.x.clamp(0.0, limit.x),
            y: offset.y.clamp(0.0, limit.y),
        }
    }
}

fn viewport_offset(offsets: &[ScrollOffset], index: Option<usize>) -> ScrollOffset {
    index.map_or_else(ScrollOffset::default, |index| offsets[index])
}

#[derive(Default, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Scene {
    nodes: Vec<Node>,
    #[serde(skip)]
    scroll_viewports: Vec<ScrollViewport>,
    #[serde(skip)]
    paint_events: Vec<(usize, PaintEvent)>,
    #[serde(skip)]
    opacities: Vec<motion::OpacityGroup>,
    #[serde(skip)]
    animation_scopes: Vec<motion::AnimationScope>,
    #[serde(skip)]
    transitions: Vec<motion::TransitionGroup>,
    #[serde(skip)]
    ui_view_proposals: Vec<UIViewProposal>,
    #[serde(skip)]
    hosted_views: Vec<HostedViewLayout>,
    #[serde(skip)]
    geometry_readers: Vec<PlacedGeometry>,
}

#[derive(Clone)]
enum PaintEvent {
    BeginClip {
        id: Option<u32>,
        bounds: Bounds,
        #[cfg_attr(not(target_arch = "wasm32"), allow(dead_code))]
        shape: ShapeSpec,
        scroll_index: Option<usize>,
        scope: Option<usize>,
        translation: ScrollOffset,
        paint: bool,
        affects_hit_testing: bool,
    },
    EndClip {
        paint: bool,
    },
    BeginGroup(PaintGroup),
    EndGroup,
}

#[derive(Clone, Copy)]
enum PaintGroup {
    Opacity(usize),
    Transition(usize),
}

impl Scene {
    fn paint_opacity(&self, group: PaintGroup) -> f32 {
        match group {
            PaintGroup::Opacity(index) => self.opacities[index].value as f32,
            PaintGroup::Transition(index) => self.transitions[index].effect.opacity,
        }
    }

    #[cfg(target_arch = "wasm32")]
    fn overlay_opacity(&self, mut group: Option<usize>) -> Option<f64> {
        let mut opacity = 1.0;
        while let Some(index) = group {
            let layer = &self.opacities[index];
            opacity *= layer.value;
            group = layer.parent;
        }
        (opacity < 1.0).then_some(opacity)
    }
}

#[derive(Clone, Copy)]
struct HitRegion {
    bounds: Bounds,
    shape: ShapeSpec,
}

#[derive(Clone, Copy, Default, Deserialize)]
#[serde(rename_all = "camelCase")]
struct ShapeSpec {
    radius: f64,
    continuous: bool,
    #[serde(default)]
    is_circle: bool,
    #[serde(default)]
    top_corners_only: bool,
}

#[cfg_attr(not(target_arch = "wasm32"), allow(dead_code))]
#[derive(Clone)]
struct PaintShape {
    spec: ShapeSpec,
    stroke: Option<StrokeSpec>,
    animatable_fill: bool,
    animated_fill: Option<motion::FillColor>,
}

#[derive(Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
struct TextInputOptions {
    input_mode: Option<String>,
    enter_key_hint: Option<String>,
    submit_action: Option<u32>,
}

#[derive(Clone)]
#[cfg_attr(not(target_arch = "wasm32"), allow(dead_code))]
struct PaintSurface {
    shape: ShapeSpec,
    style: SurfaceStyle,
}

#[derive(Clone, Deserialize)]
#[cfg_attr(not(target_arch = "wasm32"), allow(dead_code))]
#[serde(rename_all = "camelCase")]
enum SurfaceStyle {
    Material {
        rgba: [u8; 4],
    },
    Glass {
        dark: bool,
        clear: bool,
        tint: Option<[u8; 4]>,
    },
}

#[derive(Clone, Deserialize)]
#[cfg_attr(not(target_arch = "wasm32"), allow(dead_code))]
struct StrokeSpec {
    width: f64,
    inset: bool,
    cap: StrokeCap,
    join: StrokeJoin,
    dash: Vec<f64>,
    phase: f64,
}

#[derive(Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
enum StrokeCap {
    Butt,
    Round,
    Square,
}

#[derive(Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
enum StrokeJoin {
    Miter,
    Round,
    Bevel,
}

#[derive(Clone, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Node {
    pub id: u32,
    pub bounds: Bounds,
    #[serde(skip)]
    label_bounds: Option<Bounds>,
    #[serde(skip)]
    button_chrome: Option<layout::ButtonChrome>,
    #[serde(skip)]
    divider_axis: Option<layout::Axis>,
    #[serde(skip)]
    scope: Option<usize>,
    #[serde(skip)]
    opacity_group: Option<usize>,
    #[serde(
        rename = "overlayOpacity",
        skip_deserializing,
        skip_serializing_if = "Option::is_none"
    )]
    overlay_opacity: Option<f64>,
    #[serde(skip)]
    translation: ScrollOffset,
    pub rgb: [u8; 3],
    pub alpha: Option<u8>,
    pub ink: Option<[u8; 3]>,
    #[serde(skip_serializing_if = "Option::is_none")]
    foreground: Option<[u8; 4]>,
    pub label: Option<String>,
    #[serde(rename = "accessibilityLabel")]
    pub accessibility_label: Option<String>,
    #[serde(
        rename = "accessibilityIdentifier",
        skip_serializing_if = "Option::is_none"
    )]
    accessibility_identifier: Option<String>,
    #[serde(skip)]
    accessibility_traits: Option<AccessibilityTraits>,
    #[serde(skip)]
    accessibility_only: bool,
    #[serde(skip)]
    accessibility_group: Option<AccessibilityGrouping>,
    #[serde(skip)]
    accessibility_parent: Option<u32>,
    #[serde(skip)]
    accessibility_suppressed: bool,
    #[serde(skip)]
    accessibility_action: Option<u32>,
    #[serde(default)]
    pub role: Role,
    #[serde(default = "enabled_by_default")]
    pub enabled: bool,
    #[serde(
        rename = "scrollIndex",
        skip_deserializing,
        skip_serializing_if = "Option::is_none"
    )]
    scroll_index: Option<usize>,
    #[serde(default, rename = "scrolls", skip_serializing)]
    _legacy_scrolls: bool,
    #[serde(
        rename = "accessibilityHidden",
        default,
        skip_serializing_if = "is_false"
    )]
    accessibility_hidden: bool,
    #[serde(
        default,
        rename = "hitTestingDisabled",
        skip_serializing_if = "is_false"
    )]
    hit_testing_disabled: bool,
    #[serde(
        default,
        rename = "blocksTouchScroll",
        skip_serializing_if = "is_false"
    )]
    blocks_touch_scroll: bool,
    #[serde(rename = "contextMenu", default, skip_serializing_if = "is_false")]
    context_menu: bool,
    #[serde(rename = "menuTrigger", default, skip_serializing_if = "is_false")]
    menu_trigger: bool,
    #[serde(skip)]
    hit_regions: Option<Vec<HitRegion>>,
    #[serde(skip)]
    gesture_parent: Option<u32>,
    #[serde(skip)]
    gesture: Option<GestureRegion>,
    #[serde(skip)]
    merged_label: bool,
    pub checked: Option<bool>,
    pub value: Option<String>,
    #[serde(default, skip_serializing_if = "is_false")]
    secure: bool,
    #[serde(rename = "textInput", default, skip_serializing_if = "Option::is_none")]
    text_input: Option<TextInputOptions>,
    #[serde(rename = "inputFocus", skip_serializing_if = "Option::is_none")]
    input_focus: Option<InputFocus>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    options: Option<Vec<String>>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    range: Option<SliderRange>,
    #[serde(default, skip_serializing_if = "is_false")]
    native: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    picker: Option<PickerInput>,
    #[serde(rename = "progressFraction", skip_serializing_if = "Option::is_none")]
    progress_fraction: Option<f64>,
    #[serde(rename = "webView", default, skip_serializing_if = "Option::is_none")]
    web_view: Option<serde_json::Value>,
    #[serde(skip_serializing_if = "Option::is_none")]
    image: Option<String>,
    #[serde(rename = "imageTint", skip_serializing_if = "Option::is_none")]
    image_tint: Option<[u8; 4]>,
    #[serde(skip)]
    shaped_label: std::sync::Arc<ShapedLabel>,
    #[serde(skip)]
    canvas: Option<Vec<canvas::CanvasCommand>>,
    #[serde(skip)]
    shape: Option<PaintShape>,
    #[serde(skip)]
    surface: Option<PaintSurface>,
    #[serde(skip)]
    progress_indicator: Option<ProgressIndicator>,
}

#[derive(Clone, Deserialize, Serialize)]
struct InputFocus {
    id: u32,
    focused: bool,
    #[serde(
        rename = "keepsFocusOnPointerTap",
        default,
        skip_serializing_if = "crate::is_false"
    )]
    keeps_focus_on_pointer_tap: bool,
}

#[derive(Clone, Deserialize)]
#[cfg_attr(not(target_arch = "wasm32"), allow(dead_code))]
struct ProgressIndicator {
    diameter: Option<f64>,
    fraction: Option<f64>,
    rgba: [u8; 4],
}

#[derive(Serialize)]
struct UIViewProposal {
    id: u32,
    width: Option<f64>,
    height: Option<f64>,
}

#[derive(Clone, Copy, Serialize)]
#[serde(rename_all = "camelCase")]
struct PlacedGeometry {
    id: u32,
    x: f64,
    y: f64,
    width: f64,
    height: f64,
    safe_area_insets: SafeAreaInsets,
    #[serde(skip)]
    scroll_index: Option<usize>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct LayoutFeedback<'a> {
    ui_views: &'a [UIViewProposal],
    geometry: Vec<PlacedGeometry>,
    hosted_views: &'a [HostedViewLayout],
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct HostedViewLayout {
    id: u32,
    parent: Option<u32>,
    x: f64,
    y: f64,
    width: f64,
    height: f64,
    #[serde(skip_serializing_if = "Option::is_none")]
    content_size: Option<[f64; 2]>,
    #[serde(skip_serializing_if = "Option::is_none")]
    scroll_request: Option<u32>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    scroll_targets: Vec<ScrollTargetLayout>,
}

#[derive(Serialize)]
struct ScrollTargetLayout {
    id: u32,
    bounds: Bounds,
}

fn is_false(value: &bool) -> bool {
    !*value
}

fn enabled_by_default() -> bool {
    true
}

#[derive(Clone, Copy, Default, Deserialize, PartialEq, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Bounds {
    pub left: f64,
    pub top: f64,
    pub right: f64,
    pub bottom: f64,
}

impl Scene {
    pub fn from_json(json: &str) -> Result<Self, String> {
        let scene: Self = serde_json::from_str(json).map_err(|error| error.to_string())?;
        let mut scene = scene.validate()?;
        for node in &mut scene.nodes {
            node.shape_label(None, None);
        }
        Ok(scene)
    }

    pub fn from_tree(json: &str, width: u16, height: u16) -> Result<Self, String> {
        Self::from_tree_with_images(json, width, height, &raster::ImageResources::new())
    }

    pub fn from_tree_with_images(
        json: &str,
        width: u16,
        height: u16,
        images: &raster::ImageResources,
    ) -> Result<Self, String> {
        Self::from_tree_with_resources(json, width, height, images, &FontResources::default())
    }

    pub fn from_tree_with_resources(
        json: &str,
        width: u16,
        height: u16,
        images: &raster::ImageResources,
        fonts: &FontResources,
    ) -> Result<Self, String> {
        Self::from_tree_with_safe_area(
            json,
            width,
            height,
            images,
            fonts,
            SafeAreaRegions::default(),
        )
    }

    pub fn from_tree_with_safe_area(
        json: &str,
        width: u16,
        height: u16,
        images: &raster::ImageResources,
        fonts: &FontResources,
        regions: SafeAreaRegions,
    ) -> Result<Self, String> {
        layout::layout(json, width, height, images, fonts, regions)?.validate()
    }

    fn validate(self) -> Result<Self, String> {
        let mut ids = HashSet::with_capacity(self.nodes.len());
        for node in &self.nodes {
            if !ids.insert(node.id) {
                return Err(format!("Duplicate node ID {}", node.id));
            }
            if !node.bounds.is_valid() {
                return Err(format!("Invalid bounds for node {}", node.id));
            }
        }
        let mut viewport_ids = HashSet::with_capacity(self.scroll_viewports.len());
        for viewport in &self.scroll_viewports {
            if !viewport_ids.insert(viewport.id) {
                return Err(format!("Duplicate scroll viewport ID {}", viewport.id));
            }
            if !viewport.bounds.is_valid()
                || !viewport.content_width.is_finite()
                || !viewport.content_height.is_finite()
            {
                return Err(format!(
                    "Invalid bounds for scroll viewport {}",
                    viewport.id
                ));
            }
        }
        Ok(self)
    }

    pub fn nodes(&self) -> &[Node] {
        &self.nodes
    }

    pub fn scroll_limit(&self) -> f64 {
        self.scroll_viewports
            .first()
            .map_or(0.0, |viewport| viewport.max_offset().y)
    }

    fn scroll_offsets(&self) -> Vec<ScrollOffset> {
        let mut cumulative = Vec::with_capacity(self.scroll_viewports.len());
        for viewport in &self.scroll_viewports {
            let parent = viewport_offset(&cumulative, viewport.parent);
            cumulative.push(ScrollOffset {
                x: parent.x + viewport.offset.x,
                y: parent.y + viewport.offset.y,
            });
        }
        cumulative
    }

    pub fn layout_feedback_json(&self) -> Result<String, serde_json::Error> {
        let offsets = if self.geometry_readers.is_empty() {
            Vec::new()
        } else {
            self.scroll_offsets()
        };
        let geometry = self
            .geometry_readers
            .iter()
            .map(|reader| {
                let offset = viewport_offset(&offsets, reader.scroll_index);
                PlacedGeometry {
                    x: reader.x - offset.x,
                    y: reader.y - offset.y,
                    ..*reader
                }
            })
            .collect();
        serde_json::to_string(&LayoutFeedback {
            ui_views: &self.ui_view_proposals,
            geometry,
            hosted_views: &self.hosted_views,
        })
    }

    pub fn hit_test(&self, x: f64, y: f64) -> Option<u32> {
        self.pointer_hits(x, y)
            .filter(|node| {
                !matches!(
                    node.role,
                    Role::Text | Role::Image | Role::Decoration | Role::Progress
                )
            })
            .last()
            .and_then(|node| node.enabled.then_some(node.id))
    }

    #[cfg(any(test, target_arch = "wasm32"))]
    fn gesture_hits(&self, x: f64, y: f64) -> Vec<&Node> {
        let hits: Vec<_> = self.pointer_hits(x, y).collect();
        let mut next = hits.last().and_then(|node| {
            if node.gesture.is_some() {
                Some(node.id)
            } else {
                node.gesture_parent
            }
        });
        hits.into_iter()
            .rev()
            .filter_map(|node| {
                let gesture = node.gesture.as_ref()?;
                if next != Some(node.id) {
                    return None;
                }
                next = gesture.parent;
                Some(node)
            })
            .collect()
    }

    fn pointer_hits(&self, x: f64, y: f64) -> impl Iterator<Item = &Node> {
        let offsets = self.scroll_offsets();
        let mut events = self.paint_events.iter().peekable();
        let mut clips = Vec::new();
        self.nodes
            .iter()
            .enumerate()
            .filter_map(move |(index, node)| {
                while let Some((_, event)) = events.next_if(|(at, _)| *at == index) {
                    match event {
                        PaintEvent::BeginClip {
                            bounds,
                            shape,
                            scroll_index,
                            translation,
                            affects_hit_testing,
                            ..
                        } => {
                            let offset = viewport_offset(&offsets, *scroll_index);
                            clips.push(
                                clips.last().copied().unwrap_or(true)
                                    && (!affects_hit_testing
                                        || shape.contains(
                                            bounds.translated(*translation),
                                            x + offset.x,
                                            y + offset.y,
                                        )),
                            );
                        }
                        PaintEvent::EndClip { .. } => {
                            clips.pop();
                        }
                        PaintEvent::BeginGroup(_) | PaintEvent::EndGroup => {}
                    }
                }
                if node.hit_testing_disabled
                    || !clips.last().copied().unwrap_or(true)
                    || (matches!(
                        node.role,
                        Role::Text | Role::Image | Role::Decoration | Role::Progress
                    ) && node.gesture.is_none())
                {
                    return None;
                }
                let offset = viewport_offset(&offsets, node.scroll_index);
                let (x, y) = (
                    x + offset.x - node.translation.x,
                    y + offset.y - node.translation.y,
                );
                let contains = match &node.hit_regions {
                    Some(regions) => regions
                        .iter()
                        .any(|region| region.shape.contains(region.bounds, x, y)),
                    None => node.bounds.contains(x, y),
                };
                contains.then_some(node)
            })
    }
}

impl Node {
    fn rgba(&self) -> [u8; 4] {
        let [red, green, blue] = self.rgb;
        [red, green, blue, self.alpha.unwrap_or(255)]
    }

    fn visual_bounds(&self) -> Bounds {
        self.bounds.translated(self.translation)
    }

    fn merge_accessible_label(&mut self) -> Option<&str> {
        let visible =
            !self.accessibility_hidden && !self.merged_label && !self.accessibility_suppressed;
        self.merged_label = true;
        if visible {
            self.accessibility_label
                .as_deref()
                .or(self.label.as_deref())
                .filter(|label| !label.is_empty())
        } else {
            None
        }
    }

    fn new(id: u32, label: String, role: Role, enabled: bool) -> Self {
        let rgb = match role {
            Role::Text => [0, 0, 0],
            Role::TextField => [228, 235, 251],
            _ if enabled => [114, 232, 180],
            _ => [132, 146, 164],
        };
        Self {
            id,
            label: Some(label),
            accessibility_label: None,
            accessibility_identifier: None,
            accessibility_traits: None,
            accessibility_only: false,
            accessibility_group: None,
            accessibility_parent: None,
            accessibility_suppressed: false,
            accessibility_action: None,
            role,
            enabled,
            scroll_index: None,
            _legacy_scrolls: false,
            accessibility_hidden: false,
            hit_testing_disabled: false,
            blocks_touch_scroll: false,
            context_menu: false,
            menu_trigger: false,
            hit_regions: None,
            gesture_parent: None,
            gesture: None,
            merged_label: false,
            rgb,
            alpha: None,
            ink: None,
            foreground: None,
            checked: None,
            value: None,
            secure: false,
            text_input: None,
            input_focus: None,
            options: None,
            range: None,
            native: false,
            picker: None,
            progress_fraction: None,
            web_view: None,
            image: None,
            image_tint: None,
            bounds: Bounds::default(),
            label_bounds: None,
            button_chrome: None,
            divider_axis: None,
            scope: None,
            opacity_group: None,
            overlay_opacity: None,
            translation: ScrollOffset::default(),
            shaped_label: Default::default(),
            canvas: None,
            shape: None,
            surface: None,
            progress_indicator: None,
        }
    }

    fn is_accessibility_element(&self) -> bool {
        (self.role != Role::Decoration || self.accessibility_only) && !self.merged_label
    }

    fn is_accessibility_root(&self) -> bool {
        self.is_accessibility_element()
            && !self.accessibility_hidden
            && !self.accessibility_suppressed
            && self.accessibility_parent.is_none()
    }

    fn shape_label(&mut self, style: Option<&LabelStyle>, fonts: Option<&FontResources>) {
        let Some(label) = self.label.as_deref() else {
            return;
        };
        let display = match self.role {
            Role::Toggle => {
                let suffix = if self.checked == Some(true) {
                    "On"
                } else {
                    "Off"
                };
                if label.is_empty() {
                    Cow::Borrowed(suffix)
                } else {
                    Cow::Owned(format!("{label}  ·  {suffix}"))
                }
            }
            Role::TextField => match self.value.as_deref().filter(|value| !value.is_empty()) {
                Some(value) if self.secure => {
                    Cow::Owned("•".repeat(value.chars().take(64).count()))
                }
                Some(value) => Cow::Borrowed(value),
                None => Cow::Borrowed(label),
            },
            _ => Cow::Borrowed(label),
        };
        self.shaped_label = shape_with_style(&display, style, fonts).into();
    }
}

impl Bounds {
    fn translated(self, offset: ScrollOffset) -> Self {
        Self {
            left: self.left + offset.x,
            top: self.top + offset.y,
            right: self.right + offset.x,
            bottom: self.bottom + offset.y,
        }
    }

    fn is_valid(&self) -> bool {
        [self.left, self.top, self.right, self.bottom]
            .into_iter()
            .all(f64::is_finite)
            && self.left < self.right
            && self.top < self.bottom
    }

    fn contains(&self, x: f64, y: f64) -> bool {
        (self.left..self.right).contains(&x) && (self.top..self.bottom).contains(&y)
    }
}

#[cfg(test)]
mod tests {
    use super::Scene;
    use pilotclaw_layout::{
        constraints,
        text::{FontResources, LabelFont},
    };
    use serde_json::json;

    #[test]
    fn hosted_views_are_ordered_with_frames_in_their_scroll_parents() {
        let marker = |id| {
            json!({"uiView": {
                "id": id, "width": 0, "height": 0, "flexible": false,
                "child": {"positioned": {"width": 0, "height": 0, "children": []}}
            }})
        };
        let scroll = json!({"scroll": {
            "id": 2, "axis": "vertical", "hosted": {
                "enabled": false, "position": {"revision": 0, "x": 0, "y": 30}
            }, "child": {"positioned": {"width": 100, "height": 180, "children": [{
                "x": 10, "y": 80, "width": 0, "height": 0, "element": marker(3)
            }]}}
        }});
        let tree = json!({"layer": {
            "front": true, "horizontal": "start", "vertical": "start", "decoration": marker(4),
            "child": {"layer": {
                "front": false, "horizontal": "start", "vertical": "start",
                "decoration": marker(1), "child": scroll
            }}
        }});
        let scene = Scene::from_tree(&tree.to_string(), 100, 100).unwrap();
        let feedback: serde_json::Value =
            serde_json::from_str(&scene.layout_feedback_json().unwrap()).unwrap();
        assert_eq!(
            feedback["hostedViews"],
            json!([
                {"id": 1, "parent": null, "x": 0.0, "y": 0.0, "width": 0.0, "height": 0.0},
                {"id": 2, "parent": null, "x": 0.0, "y": 0.0, "width": 100.0, "height": 100.0, "contentSize": [100.0, 180.0]},
                {"id": 3, "parent": 2, "x": 10.0, "y": 80.0, "width": 0.0, "height": 0.0},
                {"id": 4, "parent": null, "x": 0.0, "y": 0.0, "width": 0.0, "height": 0.0}
            ])
        );
        assert!(!scene.scroll_viewports[0].scroll_enabled);
        assert_eq!(scene.scroll_viewports[0].offset.y, 30.0);
    }

    #[test]
    fn geometry_feedback_uses_placement_and_composes_scroll_offsets() {
        let reader = json!({"geometryReader": {
            "id": 7,
            "children": [{"positioned": {"width": 500, "height": 500, "children": []}}]
        }});
        let tree = json!({"scroll": {
            "id": 1, "axis": "vertical", "position": {"revision": 1, "x": 0, "y": 30},
            "child": {"positioned": {"width": 100, "height": 200, "children": [{
                "x": 10, "y": 60, "width": 80, "height": 35,
                "element": {"scroll": {
                    "id": 2, "axis": "horizontal", "position": {"revision": 1, "x": 15, "y": 0},
                    "child": {"stack": {"axis": "horizontal", "alignment": "start", "spacing": 0,
                        "children": [reader, {"positioned": {"width": 180, "height": 35, "children": []}}]
                    }}
                }}
            }]}}
        }});
        let scene = Scene::from_tree(&tree.to_string(), 100, 100).unwrap();
        let feedback: serde_json::Value =
            serde_json::from_str(&scene.layout_feedback_json().unwrap()).unwrap();
        assert_eq!(
            feedback,
            json!({
                "uiViews": [],
                "geometry": [{"id": 7, "x": -5.0, "y": 30.0, "width": 10.0, "height": 35.0,
                    "safeAreaInsets": {"top": 0.0, "leading": 0.0, "bottom": 0.0, "trailing": 0.0}}],
                "hostedViews": []
            })
        );
    }

    #[test]
    fn mixed_text_uses_the_canvas_advance_for_swiftui_and_uikit() {
        let label = "PilotClaw 한글 a\u{0308}\u{0301}";
        let tree = json!({"text": {"id": 1, "label": label}});
        let scene = Scene::from_tree(&tree.to_string(), 320, 420).unwrap();
        let node = &scene.nodes()[0];
        let shaped = &node.shaped_label;
        assert!(shaped.runs.iter().map(|run| run.font).eq([
            LabelFont::Atkinson,
            LabelFont::Hangul,
            LabelFont::Atkinson,
        ]));
        assert!(
            shaped
                .runs
                .iter()
                .flat_map(|run| &run.glyphs)
                .all(|glyph| glyph.id != 0)
        );
        assert_eq!(shaped.runs[1].glyphs.len(), 2);

        // HarfBuzz reports a zero-advance acute at (-310, 201) after ä in Atkinson.
        let tail = &shaped.runs[2].glyphs;
        assert_eq!(tail.len(), 3);
        assert!((tail[2].x - tail[1].x - (526.0 - 310.0) * 0.022).abs() < 1e-9);
        assert!((tail[2].y + 201.0 * 0.022).abs() < 1e-9);
        assert!((shaped.advance - 153.89).abs() < 1e-9);
        assert!((node.bounds.right - node.bounds.left - shaped.advance).abs() < 1e-9);

        let layout: constraints::Layout = serde_json::from_value(json!({
            "items": [
                {"fixed": true, "frame": [0, 0, 320, 420]},
                {"parent": 0, "fixed": false, "frame": [0, 0, 0, 0], "intrinsic": {
                    "label": label, "padding": 0, "minimumWidth": 1, "height": 30,
                    "hugging": [250, 250], "compression": [750, 750]
                }}
            ],
            "constraints": [{
                "first": {"item": 1, "attribute": "top"},
                "relation": "equal", "priority": 1000, "multiplier": 1, "constant": 24
            }]
        }))
        .unwrap();
        let frames = layout.solve().unwrap();
        assert!((frames[1][2] - shaped.advance).abs() < 1e-9);
    }

    #[test]
    fn english_label_uses_atkinson_with_kerning() {
        let tree = json!({"text": {"id": 1, "label": "Trip Checklist"}});
        let scene = Scene::from_tree(&tree.to_string(), 320, 420).unwrap();
        let shaped = &scene.nodes()[0].shaped_label;
        assert_eq!(shaped.runs.len(), 1);
        let run = &shaped.runs[0];
        assert!(run.font == LabelFont::Atkinson);
        assert_eq!(run.glyphs.len(), 14);
        assert!(
            run.glyphs
                .iter()
                .all(|glyph| glyph.id != 0 && glyph.y == 0.0)
        );
        assert!((shaped.advance - 131.516).abs() < 1e-9);
    }

    #[test]
    fn sized_bundled_text_preserves_the_mixed_script_advance() {
        let mut fonts = FontResources::default();
        let custom = fonts
            .register(include_bytes!("../assets/AtkinsonHyperlegible-Regular.ttf").to_vec())
            .unwrap();
        let tree = json!({"stack": {
            "axis": "vertical", "alignment": "start", "spacing": 0,
            "children": [
                {"text": {"id": 1, "label": "Latin 한글", "font": {"size": 15, "name": "AtkinsonHyperlegible-Regular"}}},
                {"text": {"id": 2, "label": "Latin 한글", "font": {"size": 30, "name": "AtkinsonHyperlegible-Regular"}}}
            ]
        }});
        let scene = Scene::from_tree_with_resources(
            &tree.to_string(),
            320,
            420,
            &Default::default(),
            &fonts,
        )
        .unwrap();
        let [small, large] = scene.nodes() else {
            panic!("Expected two labels")
        };
        for node in [small, large] {
            let label = &node.shaped_label;
            assert!(
                label
                    .runs
                    .iter()
                    .map(|run| run.font)
                    .eq([custom, LabelFont::Hangul])
            );
            assert!(
                label
                    .runs
                    .iter()
                    .flat_map(|run| &run.glyphs)
                    .all(|glyph| glyph.id != 0)
            );
            assert!((node.bounds.right - node.bounds.left - label.advance).abs() < 1e-9);
        }
        assert!((large.shaped_label.advance - 2.0 * small.shaped_label.advance).abs() < 1e-9);
        assert!((large.shaped_label.height - 2.0 * small.shaped_label.height).abs() <= 1.0);
    }

    #[test]
    fn weight_changes_the_system_face_advances_and_outline_coordinates() {
        fn shape(weight: u16) -> Scene {
            let tree = json!({"text": {"id": 1, "label": "Wide text", "font": {"size": 24, "weight": weight}}});
            Scene::from_tree(&tree.to_string(), 320, 420).unwrap()
        }
        let light = shape(300);
        let bold = shape(700);
        let light = &light.nodes()[0];
        let bold = &bold.nodes()[0];
        assert!(
            (bold.bounds.right - bold.bounds.left - (light.bounds.right - light.bounds.left)).abs()
                > 0.1
        );
        assert_ne!(
            light.shaped_label.runs[0].coordinates,
            bold.shaped_label.runs[0].coordinates
        );
    }

    #[test]
    fn flexible_frames_keep_spacer_minimums_and_place_visible_controls() {
        let tree = json!({
            "frame": {
                "spec": {
                    "horizontal": { "minimum": 0, "unbounded": true },
                    "vertical": {}, "horizontalAlignment": "center", "verticalAlignment": "center"
                },
                "child": {
                    "stack": {"axis": "horizontal", "alignment": "end", "spacing": 6, "children": [
                        {"button": {"id": 1, "label": "Back", "enabled": true, "labelFrame": {
                            "horizontal": {"fixed": 72}, "vertical": {"fixed": 44},
                            "horizontalAlignment": "center", "verticalAlignment": "center"
                        }}},
                        {"spacer": {"minLength": 12}},
                        {"button": {"id": 2, "label": "Save", "enabled": true, "labelFrame": {
                            "horizontal": {"fixed": 104}, "vertical": {"fixed": 56},
                            "horizontalAlignment": "start", "verticalAlignment": "end"
                        }}}
                    ]}
                }
            }
        });
        for width in [320_u16, 560_u16] {
            let scene = Scene::from_tree(&tree.to_string(), width, 240).unwrap();
            let back = &scene.nodes()[0].bounds;
            let save = &scene.nodes()[1].bounds;
            let save_label = scene.nodes()[1].label_bounds.as_ref().unwrap();
            assert_eq!(
                (back.left, back.top, back.right, back.bottom),
                (0.0, 104.0, 72.0, 148.0)
            );
            assert_eq!(
                (save.left, save.top, save.right, save.bottom),
                (f64::from(width) - 104.0, 92.0, f64::from(width), 148.0)
            );
            assert_eq!(
                (save_label.left, save_label.bottom),
                (save.left, save.bottom)
            );
            assert_eq!(scene.hit_test(save.left + 1.0, save.top + 1.0), Some(2));
            assert_eq!(scene.hit_test(save.left - 1.0, save.top + 1.0), None);
        }
        let tight = Scene::from_tree(&tree.to_string(), 150, 240).unwrap();
        assert_eq!(tight.nodes()[0].bounds.left, -25.0);
        assert_eq!(
            tight.nodes()[1].bounds.left - tight.nodes()[0].bounds.left,
            96.0
        );
    }

    #[test]
    fn scroll_proposes_intrinsic_height_to_a_flexible_frame() {
        let tree = json!({
            "scroll": {"child": {"frame": {
                "spec": {
                    "horizontal": {}, "vertical": {"unbounded": true},
                    "horizontalAlignment": "center", "verticalAlignment": "center"
                },
                "child": {"stack": {"axis": "vertical", "alignment": "start", "spacing": 0, "children": [
                    {"button": {"id": 1, "label": "First", "enabled": true}},
                    {"spacer": {"minLength": 16}},
                    {"button": {"id": 2, "label": "Second", "enabled": true}}
                ]}}
            }}}
        });
        let scene = Scene::from_tree(&tree.to_string(), 320, 80).unwrap();
        assert_eq!(scene.scroll_limit(), 24.0);
        assert_eq!(scene.nodes()[1].bounds.top, 60.0);
    }

    #[test]
    fn a_clip_on_the_scroll_view_is_stationary_and_uses_the_viewport_height() {
        let tree = json!({
            "clip": { "spec": { "radius": 16, "continuous": true }, "child": {
                "scroll": { "child": { "clip": {
                    "spec": { "radius": 0, "continuous": false },
                    "child": { "stack": {
                        "axis": "vertical", "alignment": "center", "spacing": 8, "children": [
                            { "button": { "id": 1, "label": "One", "enabled": true } },
                            { "button": { "id": 2, "label": "Two", "enabled": true } }
                        ]
                    }}
                }}}
            }}
        });
        let scene = Scene::from_tree(&tree.to_string(), 200, 70).unwrap();
        let [
            (
                0,
                super::PaintEvent::BeginClip {
                    bounds: outer,
                    scroll_index: None,
                    ..
                },
            ),
            (
                0,
                super::PaintEvent::BeginClip {
                    scroll_index: None, ..
                },
            ),
            (
                0,
                super::PaintEvent::BeginClip {
                    bounds: inner,
                    scroll_index: Some(0),
                    ..
                },
            ),
            (2, super::PaintEvent::EndClip { paint: true }),
            (2, super::PaintEvent::EndClip { paint: true }),
            (2, super::PaintEvent::EndClip { paint: true }),
        ] = scene.paint_events.as_slice()
        else {
            panic!("expected a stationary clip around the two scrolling controls");
        };
        assert_eq!(
            (outer.left, outer.top, outer.right, outer.bottom),
            (0.0, 0.0, 200.0, 70.0)
        );
        assert_eq!((inner.top, inner.bottom), (0.0, 96.0));
        assert_eq!(scene.scroll_limit(), 26.0);
    }

    #[test]
    fn image_uses_its_dimensions_and_does_not_capture_input() {
        let tree = json!({"image": {"id": 1, "path": "Resources/cover", "resizable": false}});
        let images = crate::raster::ImageResources::from([(
            "Resources/cover.PNG".into(),
            crate::raster::ImageResource::Raster(crate::raster::Raster {
                pixels: (200, 100),
                catalog_size: None,
            }),
        )]);
        let scene = Scene::from_tree_with_images(&tree.to_string(), 250, 160, &images).unwrap();
        let node = &scene.nodes()[0];
        assert_eq!(node.image.as_deref(), Some("Resources/cover.PNG"));
        assert_eq!((node.bounds.left, node.bounds.right), (25.0, 225.0));
        assert_eq!((node.bounds.top, node.bounds.bottom), (30.0, 130.0));
        assert_eq!(scene.hit_test(50.0, 50.0), None);
    }

    #[test]
    fn missing_image_reports_the_requested_asset() {
        let tree = json!({"image": {"id": 1, "path": "Resources/missing.png", "resizable": false}});
        let error = match Scene::from_tree(&tree.to_string(), 320, 420) {
            Ok(_) => panic!("expected missing image to fail"),
            Err(error) => error,
        };
        assert!(error.contains("Resources/missing.png"));
    }

    #[test]
    fn colors_preserve_scroll_bounds_and_innermost_foreground() {
        let tree = json!({
            "background": {"id": 1, "rgba": [31, 10, 64, 128], "child": {
                "scroll": {"child": {"foreground": {"rgba": [0, 255, 0, 255], "child": {
                    "foreground": {"rgba": [255, 0, 0, 200], "child": {
                        "button": {"id": 2, "label": "Test", "enabled": true}
                    }}
                }}}}
            }}
        });
        let scene = Scene::from_tree(&tree.to_string(), 320, 420).unwrap();
        let background = &scene.nodes()[0];
        let button = &scene.nodes()[1];
        assert_eq!(
            (background.bounds.right, background.bounds.bottom),
            (320.0, 420.0)
        );
        assert_eq!(background.alpha, Some(128));
        assert_eq!(button.foreground, Some([255, 0, 0, 200]));
        assert_eq!(scene.hit_test(button.bounds.left + 1.0, 1.0), Some(2));
        assert_eq!(scene.hit_test(1.0, 419.0), None);
    }

    #[test]
    fn hit_test_uses_paint_order_and_the_full_bounds() {
        let scene = Scene::from_json(include_str!("../../web/scene.json"))
            .expect("the browser scene should load");

        assert_eq!(scene.hit_test(32.0, 100.0), Some(1));
        assert_eq!(scene.hit_test(130.0, 201.0), Some(2));
        assert_eq!(scene.hit_test(287.0, 343.0), Some(2));
        assert_eq!(scene.hit_test(288.0, 343.0), None);
        assert_eq!(scene.hit_test(f64::NAN, 100.0), None);
    }

    #[test]
    fn z_stack_uses_the_largest_child_and_aligns_front_content() {
        let tree = r#"{"zStack":{"horizontal":"end","vertical":"end","children":[
            {"frame":{"spec":{"horizontal":{"fixed":160},"vertical":{"fixed":110},
                "horizontalAlignment":"center","verticalAlignment":"center"},
                "child":{"color":{"id":1,"rgba":[12,34,56,255]}}}},
            {"frame":{"spec":{"horizontal":{"fixed":60},"vertical":{"fixed":40},
                "horizontalAlignment":"center","verticalAlignment":"center"},
                "child":{"color":{"id":2,"rgba":[90,80,70,255]}}}}
        ]}}"#;
        let scene = Scene::from_tree(tree, 320, 420).expect("ZStack should lay out");
        let nodes = scene.nodes();
        assert_eq!(nodes.iter().map(|node| node.id).collect::<Vec<_>>(), [1, 2]);
        let back = nodes[0].bounds;
        let front = nodes[1].bounds;
        assert_eq!(
            (back.left, back.top, back.right, back.bottom),
            (80.0, 155.0, 240.0, 265.0)
        );
        assert_eq!(
            (front.left, front.top, front.right, front.bottom),
            (180.0, 225.0, 240.0, 265.0)
        );
    }

    #[test]
    fn rejects_a_node_with_empty_bounds() {
        let json = r#"{"nodes":[{"id":1,"bounds":{"left":4,"top":0,"right":4,"bottom":2},"rgb":[0,0,0]}]}"#;
        assert!(Scene::from_json(json).is_err());
    }

    #[test]
    fn scroll_extent_includes_padding_and_interactive_nodes_keep_content_coordinates() {
        let tree = r#"{"scroll":{"child":{"padding":{
            "top":10,"bottom":16,"leading":8,"trailing":8,
            "child":{"stack":{"axis":"vertical","alignment":"start","spacing":6,"children":[
                {"text":{"id":1,"label":"Trip"}},
                {"button":{"id":2,"label":"Disabled","enabled":false}},
                {"textField":{"id":3,"label":"Destination","value":"Seoul","enabled":true}}
            ]}}
        }}}}"#;
        let mut scene = Scene::from_tree(tree, 200, 80).expect("the scroll view should lay out");
        assert_eq!(scene.scroll_limit(), 76.0);
        assert_eq!(scene.hit_test(8.0, 10.0), None);
        assert_eq!(scene.hit_test(8.0, 46.0), None);
        assert_eq!(scene.hit_test(8.0, 96.0), None);
        scene.scroll_viewports[0].offset.y = 76.0;
        assert_eq!(scene.hit_test(8.0, 20.0), Some(3));
        assert_eq!(scene.hit_test(191.0, 63.0), Some(3));
        assert_eq!(scene.hit_test(192.0, 63.0), None);
        assert_eq!(scene.nodes()[2].value.as_deref(), Some("Seoul"));
    }

    #[test]
    fn only_controls_in_the_scroll_viewport_move_and_receive_pointer_input() {
        let tree = json!({"stack": {
            "axis": "vertical", "alignment": "center", "spacing": 0, "children": [
                {"button": {"id": 1, "label": "Pinned", "enabled": true}},
                {"scroll": {"child": {"stack": {
                    "axis": "vertical", "alignment": "center", "spacing": 0, "children": [
                        {"button": {"id": 2, "label": "First", "enabled": true}},
                        {"button": {"id": 3, "label": "Second", "enabled": true}},
                        {"button": {"id": 4, "label": "Third", "enabled": true}}
                    ]
                }}}}
            ]
        }});
        let scene = Scene::from_tree(&tree.to_string(), 320, 100).unwrap();
        let viewport = scene.scroll_viewports[0].bounds;
        assert_eq!((viewport.top, viewport.bottom), (44.0, 100.0));
        let mut scene = scene;
        scene.scroll_viewports[0].offset.y = 44.0;
        assert_eq!(scene.hit_test(160.0, 23.0), Some(1));
        assert_eq!(scene.hit_test(160.0, 53.0), Some(3));
        assert_eq!(scene.hit_test(160.0, 104.0), None);
    }

    #[test]
    fn nested_scroll_offsets_compose_and_each_viewport_clips_hits() {
        let tree = r#"{"positioned": {
            "width": 220, "height": 200, "children": [
                {"x": 10, "y": 10, "width": 160, "height": 100, "element": {"scroll": {
                    "id": 1, "axis": "vertical", "child": {"positioned": {
                        "width": 160, "height": 220, "children": [
                            {"x": 20, "y": 90, "width": 100, "height": 40, "element": {"scroll": {
                                "id": 2, "axis": "horizontal", "child": {"positioned": {
                                    "width": 240, "height": 40, "children": [
                                        {"x": 130, "y": 0, "width": 110, "height": 40, "element": {"button": {
                                            "id": 3, "label": "Card", "enabled": true
                                        }}}
                                    ]
                                }}
                            }}}
                        ]
                    }}
                }}}
            ]
        }}"#;
        let mut scene = Scene::from_tree(tree, 220, 200).unwrap();
        assert_eq!(scene.scroll_viewports[1].parent, Some(0));
        assert_eq!(scene.hit_test(61.0, 31.0), None);
        scene.scroll_viewports[0].offset.y = 70.0;
        scene.scroll_viewports[1].offset.x = 100.0;
        assert_eq!(scene.hit_test(61.0, 31.0), Some(3));
        assert_eq!(scene.hit_test(130.0, 31.0), None);
        scene.scroll_viewports[0].offset.y = 120.0;
        assert_eq!(scene.hit_test(61.0, 15.0), Some(3));
        assert_eq!(scene.hit_test(61.0, 5.0), None);
    }

    #[test]
    fn offsets_move_scroll_content_hits_without_changing_scroll_extent() {
        let tree = json!({"scroll": {"child": {"stack": {
            "axis": "vertical", "alignment": "center", "spacing": 0, "children": [
                {"button": {"id": 1, "label": "First", "enabled": true}},
                {"offset": {"x": 20.0, "y": 8.0, "child": {
                    "toggle": {"id": 2, "label": "Second", "checked": false, "enabled": true}
                }}},
                {"button": {"id": 3, "label": "Third", "enabled": true}}
            ]
        }}}});
        let scene = Scene::from_tree(&tree.to_string(), 200, 92).unwrap();
        assert_eq!(scene.scroll_limit(), 40.0);
        assert_eq!(scene.nodes()[2].bounds.top, 88.0);
        let mut scene = scene;
        scene.scroll_viewports[0].offset.y = 40.0;
        assert_eq!(scene.hit_test(10.0, 20.0), None);
        assert_eq!(scene.hit_test(25.0, 10.0), None);
        assert_eq!(scene.hit_test(25.0, 12.0), Some(2));
        assert_eq!(scene.hit_test(205.0, 20.0), None);
    }

    #[test]
    fn accessibility_hidden_preserves_drawing_and_hits_but_excludes_hidden_label_content() {
        let tree = json!({"stack": {
            "axis": "vertical", "alignment": "center", "spacing": 0, "children": [
                {"buttonContent": {"id": 1, "enabled": true, "plain": true, "child": {
                    "stack": {"axis": "horizontal", "alignment": "center", "spacing": 0, "children": [
                        {"text": {"id": 2, "label": "Export"}},
                        {"accessibilityHidden": {"child": {"text": {"id": 3, "label": "Decorative"}}}}
                    ]}
                }}},
                {"accessibilityHidden": {"child": {"button": {"id": 4, "label": "Hidden", "enabled": true}}}}
            ]
        }});
        let scene = Scene::from_tree(&tree.to_string(), 320, 420).unwrap();
        let [button, label, decoration, hidden] = scene.nodes() else {
            panic!("The canvas should retain every node");
        };
        assert_eq!(button.label.as_deref(), Some("Export"));
        assert!(label.merged_label);
        assert!(decoration.merged_label && decoration.accessibility_hidden);
        assert_eq!(decoration.label.as_deref(), Some("Decorative"));
        assert!(hidden.accessibility_hidden && !hidden.merged_label);
        assert_eq!(
            scene.hit_test(hidden.bounds.left + 1.0, hidden.bounds.top + 1.0),
            Some(4)
        );
    }

    #[test]
    fn accessible_images_keep_their_raster_bounds_and_do_not_intercept_buttons() {
        use super::{Role, raster};

        let path = "Resources/Tile";
        let images = raster::ImageResources::from([(
            path.into(),
            raster::ImageResource::Raster(raster::Raster {
                pixels: (32, 16),
                catalog_size: Some((16.0, 8.0)),
            }),
        )]);
        let tree = json!({"zStack": {"horizontal": "center", "vertical": "center", "children": [
            {"buttonContent": {"id": 1, "enabled": true, "plain": true, "child": {
                "image": {"id": 2, "path": path, "accessibilityLabel": "Open tile"}
            }}},
            {"image": {"id": 3, "path": path, "accessibilityLabel": "Tile illustration"}},
            {"accessibilityHidden": {"child": {"image": {"id": 4, "path": path}}}}
        ]}});
        let scene = Scene::from_tree_with_images(&tree.to_string(), 320, 420, &images).unwrap();
        let [button, icon, illustration, decorative] = scene.nodes() else {
            panic!("The render should include all three images and the button");
        };
        assert_eq!(button.label.as_deref(), Some("Open tile"));
        assert!(icon.merged_label);
        assert!(illustration.role == Role::Image);
        assert_eq!(
            illustration.accessibility_label.as_deref(),
            Some("Tile illustration")
        );
        assert!(decorative.role == Role::Decoration && decorative.accessibility_hidden);
        for image in [icon, illustration, decorative] {
            assert_eq!(image.image.as_deref(), Some(path));
            assert_eq!(image.bounds.right - image.bounds.left, 16.0);
            assert_eq!(image.bounds.bottom - image.bounds.top, 8.0);
        }
        assert_eq!(
            scene.hit_test(
                illustration.bounds.left + 1.0,
                illustration.bounds.top + 1.0
            ),
            Some(1)
        );
    }

    #[test]
    fn progress_layout_keeps_indicators_intrinsic_or_fills_the_proposed_width() {
        let scene = Scene::from_tree(
            r#"{"stack":{"axis":"vertical","alignment":"center","spacing":6,"children":[
                {"progress":{"id":1,"child":{"progressIndicator":{"id":2,"diameter":20,"rgba":[0,0,0,255]}}}},
                {"progress":{"id":3,"fraction":0.25,"child":{"progressIndicator":{"id":4,"fraction":0.25,"rgba":[0,122,255,255]}}}}
            ]}}"#,
            200,
            80,
        )
        .unwrap();
        let [loading, spinner, progress, track] = scene.nodes() else {
            panic!("Each progress view should have one visual and one accessibility node");
        };
        assert_eq!(loading.label.as_deref(), Some("Loading"));
        assert_eq!(loading.progress_fraction, None);
        assert_eq!(spinner.bounds.right - spinner.bounds.left, 20.0);
        assert_eq!(spinner.bounds.bottom - spinner.bounds.top, 20.0);
        assert_eq!(progress.label.as_deref(), Some("Progress"));
        assert_eq!(progress.progress_fraction, Some(0.25));
        assert_eq!(track.bounds.right - track.bounds.left, 200.0);
        assert_eq!(track.bounds.bottom - track.bounds.top, 4.0);
        assert_eq!(scene.hit_test(100.0, track.bounds.top + 2.0), None);
    }

    #[test]
    fn progress_in_a_button_merges_its_label_once_and_preserves_hit_testing() {
        let scene = Scene::from_tree(
            r#"{"buttonContent":{"id":1,"enabled":true,"plain":true,"child":
                {"progress":{"id":2,"child":{"stack":{"axis":"vertical","alignment":"center","spacing":6,"children":[
                    {"progressIndicator":{"id":3,"diameter":20,"rgba":[0,0,0,255]}},
                    {"text":{"id":4,"label":"Loading invoices"}}
                ]}}}}
            }}"#,
            200,
            80,
        )
        .unwrap();
        let [button, progress, _, title] = scene.nodes() else {
            panic!("The progress view and its title should still paint");
        };
        assert_eq!(button.label.as_deref(), Some("Loading invoices"));
        assert!(progress.merged_label && title.merged_label);
        assert_eq!(scene.hit_test(100.0, 40.0), Some(1));
    }

    #[test]
    fn positioned_controls_use_the_entire_frame_for_hit_testing() {
        let tree = r#"{"positioned":{"width":320,"height":420,"children":[
            {"x":24,"y":41,"width":180,"height":46,"element":{"button":{
                "id":1,"label":"Add","enabled":true,"accessibilityLabel":"Add guest"
            }}},
            {"x":24,"y":41,"width":180,"height":46,"element":{"fill":{"id":2,"rgba":[0,0,0,30]}}}
        ]}}"#;
        let scene = Scene::from_tree(tree, 320, 420).expect("the UIKit window should lay out");
        assert_eq!(scene.hit_test(24.0, 41.0), Some(1));
        assert_eq!(scene.hit_test(203.0, 86.0), Some(1));
        assert_eq!(scene.hit_test(204.0, 86.0), None);
        assert_eq!(
            scene.nodes()[0].accessibility_label.as_deref(),
            Some("Add guest")
        );
        assert_eq!(scene.nodes()[1].alpha, Some(30));
    }
}
