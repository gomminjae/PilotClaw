#[cfg(target_os = "wasi")]
mod fitting;
mod grid;
pub(super) mod safe_area;

use safe_area::{Edge, SafeArea, SafeAreaRegions};

use pilotclaw_layout::text::{
    FontResources, LabelStyle, TextConstraints, TextSpan, shape_text, shape_with_style,
};
use serde::Deserialize;

use crate::{
    AccessibilityGrouping, AccessibilityTraits, Bounds, HitRegion, HostedViewLayout, Node,
    PaintEvent, PaintGroup, PaintShape, PaintSurface, PickerInput, PlacedGeometry,
    ProgressIndicator, Role, Scene, ShapeSpec, SliderRange, StrokeSpec, SurfaceStyle,
    TextInputOptions, UIViewProposal,
    canvas::CanvasCommand,
    motion::{AnimationScope, AnimationSpec, OpacityGroup, TransitionGroup, TransitionSpec},
    raster::ImageResources,
};
use crate::{
    GesturePriority, GestureRegion, GestureSpec, ListGestures, ScrollAxis, ScrollOffset,
    ScrollPosition, ScrollTargetLayout, ScrollViewport,
};

#[derive(Clone, Deserialize)]
#[serde(rename_all = "camelCase", rename_all_fields = "camelCase")]
enum Element {
    SafeAreaRoot {
        child: Box<Element>,
    },
    Image {
        id: u32,
        path: String,
        #[serde(default)]
        resizable: bool,
        point_size: Option<[f64; 2]>,
        aspect_ratio: Option<f64>,
        content_mode: Option<ContentMode>,
        template_foreground: Option<[u8; 4]>,
        accessibility_label: Option<String>,
    },
    AspectRatio {
        ratio: Option<f64>,
        content_mode: ContentMode,
        child: Box<Element>,
    },
    Shape {
        id: u32,
        spec: ShapeSpec,
        rgba: Option<[u8; 4]>,
        stroke: Option<StrokeSpec>,
    },
    Clip {
        id: Option<u32>,
        spec: ShapeSpec,
        affects_hit_testing: Option<bool>,
        child: Box<Element>,
    },
    ContentShape {
        id: Option<u32>,
        spec: ShapeSpec,
        child: Box<Element>,
    },
    AccessibilityLabel {
        label: String,
        child: Box<Element>,
    },
    Accessibility {
        id: Option<u32>,
        modifier: AccessibilityModifier,
        child: Box<Element>,
    },
    AccessibilityHidden {
        child: Box<Element>,
    },
    HitTestingDisabled {
        child: Box<Element>,
    },
    Gesture {
        id: u32,
        spec: GestureSpec,
        priority: GesturePriority,
        #[serde(default)]
        blocks_touch_scroll: bool,
        #[serde(default)]
        context_menu: bool,
        child: Box<Element>,
    },
    PresentationAnchor {
        id: u32,
        child: Box<Element>,
    },
    Offset {
        x: f64,
        y: f64,
        child: Box<Element>,
    },
    Transition {
        id: String,
        spec: TransitionSpec,
        child: Box<Element>,
    },
    Opacity {
        id: u32,
        value: f64,
        child: Box<Element>,
    },
    AnimationScope {
        id: u32,
        revision: Option<u32>,
        animation: Option<AnimationSpec>,
        child: Box<Element>,
    },
    Layer {
        front: bool,
        horizontal: Alignment,
        vertical: Alignment,
        child: Box<Element>,
        decoration: Box<Element>,
    },
    Canvas {
        id: u32,
        width: f64,
        height: f64,
        commands: Vec<CanvasCommand>,
    },
    Color {
        id: u32,
        rgba: [u8; 4],
    },
    Foreground {
        rgba: [u8; 4],
        child: Box<Element>,
    },
    Background {
        id: u32,
        rgba: [u8; 4],
        child: Box<Element>,
    },
    Surface {
        id: u32,
        shape: ShapeSpec,
        style: SurfaceStyle,
        edges: Vec<Edge>,
        child: Box<Element>,
    },
    Frame {
        spec: FrameSpec,
        child: Box<Element>,
    },
    IgnoresSafeArea {
        container: bool,
        keyboard: bool,
        edges: Vec<Edge>,
        child: Box<Element>,
    },
    SafeAreaInset {
        edge: Edge,
        alignment: Alignment,
        spacing: f64,
        child: Box<Element>,
        inset: Box<Element>,
    },
    FixedSize {
        horizontal: bool,
        vertical: bool,
        child: Box<Element>,
    },
    Spacer {
        min_length: Option<i32>,
    },
    Divider {
        id: u32,
        thickness: f64,
        rgba: [u8; 4],
    },
    Text {
        id: u32,
        label: String,
        ink: Option<[u8; 3]>,
        font: Option<LabelStyle>,
        layout: Option<TextLayoutSpec>,
        #[serde(default)]
        spans: Vec<TextSpan>,
    },
    Progress {
        id: u32,
        fraction: Option<f64>,
        child: Box<Element>,
    },
    ProgressIndicator {
        id: u32,
        #[serde(flatten)]
        indicator: ProgressIndicator,
    },
    Button {
        id: u32,
        label: String,
        enabled: bool,
        accessibility_label: Option<String>,
        label_frame: Option<FrameSpec>,
        font: Option<LabelStyle>,
        plain: Option<bool>,
        chrome: Option<ButtonChrome>,
    },
    ButtonContent {
        id: u32,
        enabled: bool,
        plain: bool,
        accessibility_label: Option<String>,
        chrome: Option<ButtonChrome>,
        #[serde(default)]
        menu_trigger: bool,
        child: Box<Element>,
    },
    Grid {
        columns: Vec<grid::Column>,
        alignment: Alignment,
        spacing: f64,
        children: Vec<Element>,
    },
    Toggle {
        id: u32,
        label: String,
        checked: bool,
        enabled: bool,
        accessibility_label: Option<String>,
        font: Option<LabelStyle>,
    },
    TextField {
        id: u32,
        label: String,
        value: String,
        enabled: bool,
        accessibility_label: Option<String>,
        font: Option<LabelStyle>,
        #[serde(default)]
        secure: bool,
        input: Option<TextInputOptions>,
        input_focus: Option<crate::InputFocus>,
    },
    TextEditor {
        id: u32,
        value: String,
        enabled: bool,
        input_focus: Option<crate::InputFocus>,
    },
    Picker {
        id: u32,
        label: String,
        options: Vec<String>,
        selected: i64,
        enabled: bool,
    },
    Slider {
        id: u32,
        range: SliderRange,
        enabled: bool,
        accessibility_label: Option<String>,
        native: Option<bool>,
        tint: Option<[u8; 4]>,
    },
    PickerInput {
        id: u32,
        label: String,
        picker: PickerInput,
        enabled: bool,
    },
    Stack {
        axis: Axis,
        alignment: Alignment,
        spacing: Option<f64>,
        children: Vec<Element>,
    },
    ZStack {
        horizontal: Alignment,
        vertical: Alignment,
        children: Vec<Element>,
    },
    Padding {
        top: i32,
        bottom: i32,
        leading: i32,
        trailing: i32,
        child: Box<Element>,
    },
    Scroll {
        id: Option<u32>,
        #[serde(default)]
        axis: ScrollAxis,
        position: Option<ScrollPosition>,
        hosted: Option<HostedScrollState>,
        list_gestures: Option<ListGestures>,
        scroll_enabled: Option<bool>,
        child: Box<Element>,
    },
    ScrollTarget {
        id: u32,
        child: Box<Element>,
    },
    Fill {
        id: u32,
        rgba: [u8; 4],
    },
    Positioned {
        width: f64,
        height: f64,
        children: Vec<PositionedElement>,
    },
    UiView {
        id: u32,
        width: f64,
        height: f64,
        flexible: bool,
        child: Box<Element>,
    },
    GeometryReader {
        id: u32,
        children: Vec<Element>,
    },
    WebView {
        id: u32,
        document: serde_json::Value,
    },
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(super) enum ButtonChrome {
    Bordered,
    BorderedProminent,
}

impl ButtonChrome {
    fn apply(self, node: &mut Node) -> [u8; 4] {
        let (fill, ink) = match (self, node.enabled) {
            (Self::Bordered, true) => ([228, 238, 255], [22, 65, 133, 255]),
            (Self::Bordered, false) => ([212, 220, 232], [72, 85, 106, 255]),
            (Self::BorderedProminent, true) => ([24, 83, 181], [255, 255, 255, 255]),
            (Self::BorderedProminent, false) => ([78, 90, 111], [235, 239, 248, 255]),
        };
        node.rgb = fill;
        node.button_chrome = Some(self);
        ink
    }
}

#[derive(Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
enum AccessibilityModifier {
    Label {
        value: String,
    },
    Identifier {
        value: String,
    },
    Traits {
        adding: AccessibilityTraits,
        removing: AccessibilityTraits,
    },
    Children {
        behavior: AccessibilityGrouping,
    },
}

impl AccessibilityModifier {
    fn apply(self, node: &mut Node) {
        match self {
            Self::Label { value } => node.accessibility_label = Some(value),
            Self::Identifier { value } => node.accessibility_identifier = Some(value),
            Self::Traits { adding, removing } => node
                .accessibility_traits
                .get_or_insert_with(|| AccessibilityTraits::for_role(node.role))
                .apply(adding, removing),
            Self::Children { .. } => {
                unreachable!("Child behavior applies to an accessibility group")
            }
        }
    }

    fn creates_element(&self) -> bool {
        match self {
            Self::Traits { adding, .. } => adding.0 != 0,
            _ => true,
        }
    }
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "camelCase")]
enum ContentMode {
    Fit,
    Fill,
}

#[derive(Clone, Deserialize)]
struct HostedScrollState {
    enabled: bool,
    position: ScrollPosition,
    request: Option<u32>,
}

#[derive(Clone, Deserialize)]
struct PositionedElement {
    x: f64,
    y: f64,
    width: f64,
    height: f64,
    element: Element,
}

#[derive(Clone, Copy, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub(super) enum Axis {
    Vertical,
    Horizontal,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "camelCase")]
enum Alignment {
    Start,
    Center,
    End,
}

struct Layout<'a> {
    width: f64,
    height: f64,
    content: Content<'a>,
}

// SwiftUI's GeometryReader takes the proposed length, or ten points on an
// unspecified axis. Its content receives the same proposal and cannot size it.
const GEOMETRY_IDEAL_LENGTH: f64 = 10.0;

// Keep nodes out of line so they do not inflate every layout temporary in
// recursive measurement and placement.
enum Content<'a> {
    Leaf(Box<Node>),
    Gesture {
        node: Box<Node>,
        child: Box<Layout<'a>>,
    },
    PresentationAnchor(u32, Box<Layout<'a>>),
    Group(Vec<(f64, f64, Layout<'a>)>),
    Surface {
        node: Box<Node>,
        edges: Vec<Edge>,
        child: Box<Layout<'a>>,
    },
    IgnoresSafeArea {
        container: bool,
        keyboard: bool,
        edges: Vec<Edge>,
        element: Box<Element>,
        proposal: Proposal<'a>,
        child: Box<Layout<'a>>,
    },
    SafeAreaInset {
        edge: Edge,
        reserved: f64,
        content: (f64, f64, Box<Layout<'a>>),
        inset: (f64, f64, Box<Layout<'a>>),
    },
    Scroll {
        id: Option<u32>,
        axis: ScrollAxis,
        position: Option<ScrollPosition>,
        hosted: bool,
        list_gestures: Option<ListGestures>,
        scroll_enabled: bool,
        request: Option<u32>,
        child: Box<Layout<'a>>,
    },
    ScrollTarget(u32, Box<Layout<'a>>),
    Accessibility(Option<u32>, AccessibilityModifier, Box<Layout<'a>>),
    AccessibilityHidden(Box<Layout<'a>>),
    HitTestingDisabled(Box<Layout<'a>>),
    ContentShape {
        id: Option<u32>,
        spec: ShapeSpec,
        child: Box<Layout<'a>>,
    },
    Progress {
        node: Box<Node>,
        child: Box<Layout<'a>>,
    },
    UiView {
        proposal: UIViewProposal,
        child: Box<Layout<'a>>,
    },
    GeometryReader {
        id: u32,
        children: Vec<Layout<'a>>,
    },
    Button {
        node: Box<Node>,
        child: Box<Layout<'a>>,
        inset: (f64, f64),
        plain: bool,
    },
    Clip {
        id: Option<u32>,
        spec: ShapeSpec,
        affects_hit_testing: bool,
        child: Box<Layout<'a>>,
    },
    Transition(String, TransitionSpec, Box<Layout<'a>>),
    Opacity(u32, f64, Box<Layout<'a>>),
    AnimationScope(AnimationScope, Box<Layout<'a>>),
}

pub(super) fn layout(
    json: &str,
    width: u16,
    height: u16,
    images: &ImageResources,
    fonts: &FontResources,
    regions: SafeAreaRegions,
) -> Result<Scene, String> {
    let root: Element = serde_json::from_str(json).map_err(|error| error.to_string())?;
    let viewport = Bounds {
        left: 0.0,
        top: 0.0,
        right: f64::from(width),
        bottom: f64::from(height),
    };
    let (root, regions) = match root {
        Element::SafeAreaRoot { child } => (*child, regions),
        root => (root, SafeAreaRegions::default()),
    };
    let safe_area = SafeArea::new(viewport, regions)?;
    let insets = safe_area.viewport_insets();
    let width = viewport.right - insets.horizontal();
    let height = viewport.bottom - insets.vertical();
    let layout = root.measure(Proposal {
        width: Some(width),
        height: Some(height),
        stack_axis: None,
        images,
        fonts,
        foreground: None,
    })?;
    if !layout.width.is_finite() || !layout.height.is_finite() {
        return Err("SwiftUI layout produced non-finite bounds.".into());
    }
    let left = insets.leading + ((width - layout.width) / 2.0).max(0.0);
    let top = insets.top + ((height - layout.height) / 2.0).max(0.0);
    let mut scene = Scene::default();
    layout.place(
        left,
        top,
        &mut scene,
        Placement {
            scroll: None,
            scope: None,
            safe_area,
            opacity: None,
            inside_content_shape: false,
        },
    )?;
    Ok(scene)
}

impl Element {
    fn is_stack_divider(&self) -> bool {
        match self {
            Self::Divider { .. } => true,
            Self::Foreground { child, .. }
            | Self::Background { child, .. }
            | Self::Surface { child, .. }
            | Self::Clip { child, .. }
            | Self::Accessibility { child, .. }
            | Self::ContentShape { child, .. }
            | Self::Opacity { child, .. }
            | Self::Transition { child, .. }
            | Self::AnimationScope { child, .. }
            | Self::AccessibilityHidden { child }
            | Self::Offset { child, .. }
            | Self::Layer { child, .. }
            | Self::Frame { child, .. }
            | Self::FixedSize { child, .. }
            | Self::Padding { child, .. }
            | Self::ScrollTarget { child, .. }
            | Self::HitTestingDisabled { child }
            | Self::Gesture { child, .. }
            | Self::PresentationAnchor { child, .. }
            | Self::AspectRatio { child, .. } => child.is_stack_divider(),
            _ => false,
        }
    }

    fn measure<'a>(self, proposal: Proposal<'a>) -> Result<Layout<'a>, String> {
        Ok(match self {
            Self::SafeAreaRoot { child } => child.measure(proposal)?,
            Self::Progress {
                id,
                fraction,
                child,
            } => {
                let child = child.measure(proposal)?;
                let mut node = Node::new(id, String::new(), Role::Progress, true);
                node.progress_fraction = fraction.map(|fraction| fraction.clamp(0.0, 1.0));
                Layout {
                    width: child.width,
                    height: child.height,
                    content: Content::Progress {
                        node: Box::new(node),
                        child: Box::new(child),
                    },
                }
            }
            Self::ProgressIndicator { id, indicator } => {
                let mut node = Node::new(id, String::new(), Role::Decoration, false);
                let width = indicator
                    .diameter
                    .unwrap_or_else(|| proposal.width.unwrap_or(0.0));
                let height = indicator.diameter.unwrap_or(4.0);
                node.progress_indicator = Some(indicator);
                Layout {
                    width,
                    height,
                    content: Content::Leaf(Box::new(node)),
                }
            }
            Self::Image {
                id,
                path,
                resizable,
                point_size,
                aspect_ratio,
                content_mode,
                template_foreground,
                accessibility_label,
            } => {
                let (name, (width, height)) = crate::raster::resolve(proposal.images, &path)?;
                let [mut width, mut height] = point_size.unwrap_or([width, height]);
                let role = if accessibility_label.is_some() {
                    Role::Image
                } else {
                    Role::Decoration
                };
                let mut node = Node::new(id, String::new(), role, false);
                node.label = None;
                node.accessibility_label = accessibility_label;
                node.image = Some(name.to_owned());
                node.image_tint =
                    template_foreground.map(|fallback| proposal.foreground.unwrap_or(fallback));
                if resizable {
                    if let Some(mode) = content_mode {
                        let ratio = aspect_ratio.unwrap_or(width / height);
                        if !ratio.is_finite() || ratio <= 0.0 {
                            return Err(format!("Invalid aspect ratio for image {path:?}."));
                        }
                        height = match (proposal.width, proposal.height, mode) {
                            (Some(w), Some(h), ContentMode::Fit) => (w / ratio).min(h),
                            (Some(w), Some(h), ContentMode::Fill) => (w / ratio).max(h),
                            (Some(w), None, _) => w / ratio,
                            (None, Some(h), _) => h,
                            (None, None, _) => height,
                        };
                        width = height * ratio;
                    } else {
                        width = proposal.width.unwrap_or(width);
                        height = proposal.height.unwrap_or(height);
                    }
                }
                Layout {
                    width,
                    height,
                    content: Content::Leaf(Box::new(node)),
                }
            }
            Self::AspectRatio {
                ratio,
                content_mode,
                child,
            } => {
                if proposal.width.is_none() && proposal.height.is_none() {
                    return child.measure(proposal);
                }
                let ratio = aspect_ratio(ratio, &child, proposal)?;
                child.measure(proposal.for_aspect_ratio(ratio, content_mode))?
            }
            Self::Shape {
                id,
                spec,
                rgba,
                stroke,
            } => {
                if let Some(stroke) = &stroke {
                    if stroke.width < 0.0
                        || stroke.dash.iter().any(|length| *length < 0.0)
                        || (!stroke.dash.is_empty()
                            && stroke.dash.iter().all(|length| *length == 0.0))
                    {
                        return Err("Invalid shape stroke width or dash pattern.".into());
                    }
                }
                let mut node = decoration(
                    id,
                    rgba.or(proposal.foreground).unwrap_or([238, 242, 255, 255]),
                );
                node.shape = Some(PaintShape {
                    spec,
                    animatable_fill: rgba.is_some() && stroke.is_none(),
                    stroke,
                    animated_fill: None,
                });
                Layout {
                    width: proposal.width.unwrap_or(10.0),
                    height: proposal.height.unwrap_or(10.0),
                    content: Content::Leaf(Box::new(node)),
                }
            }
            Self::Clip {
                id,
                spec,
                affects_hit_testing,
                child,
            } => {
                let child = child.measure(proposal)?;
                Layout {
                    width: child.width,
                    height: child.height,
                    content: Content::Clip {
                        id,
                        spec,
                        affects_hit_testing: affects_hit_testing.unwrap_or(true),
                        child: Box::new(child),
                    },
                }
            }
            Self::AccessibilityLabel { label, child } => {
                return Self::Accessibility {
                    id: None,
                    modifier: AccessibilityModifier::Label { value: label },
                    child,
                }
                .measure(proposal);
            }
            Self::Accessibility {
                id,
                modifier,
                child,
            } => {
                let child = child.measure(proposal)?;
                Layout {
                    width: child.width,
                    height: child.height,
                    content: Content::Accessibility(id, modifier, Box::new(child)),
                }
            }
            Self::AccessibilityHidden { child } => {
                let child = child.measure(proposal)?;
                Layout {
                    width: child.width,
                    height: child.height,
                    content: Content::AccessibilityHidden(Box::new(child)),
                }
            }
            Self::Offset { x, y, child } => {
                let child = child.measure(proposal)?;
                Layout {
                    width: child.width,
                    height: child.height,
                    content: Content::Group(vec![(x, y, child)]),
                }
            }
            Self::Transition { id, spec, child } => {
                let child = child.measure(proposal)?;
                Layout {
                    width: child.width,
                    height: child.height,
                    content: Content::Transition(id, spec, Box::new(child)),
                }
            }
            Self::Opacity { id, value, child } => {
                let child = child.measure(proposal)?;
                Layout {
                    width: child.width,
                    height: child.height,
                    content: Content::Opacity(id, value.clamp(0.0, 1.0), Box::new(child)),
                }
            }
            Self::AnimationScope {
                id,
                revision,
                animation,
                child,
            } => {
                let child = child.measure(proposal)?;
                Layout {
                    width: child.width,
                    height: child.height,
                    content: Content::AnimationScope(
                        AnimationScope {
                            id,
                            revision,
                            animation,
                            parent: None,
                        },
                        Box::new(child),
                    ),
                }
            }
            Self::Layer {
                front,
                horizontal,
                vertical,
                child,
                decoration,
            } => {
                let child = child.measure(proposal)?;
                let (width, height) = (child.width, child.height);
                let decoration = decoration.measure(Proposal {
                    width: Some(width),
                    height: Some(height),
                    stack_axis: None,
                    ..proposal
                })?;
                let x = horizontal.offset(width - decoration.width);
                let y = vertical.offset(height - decoration.height);
                let mut layers = vec![(0.0, 0.0, child), (x, y, decoration)];
                if !front {
                    layers.swap(0, 1);
                }
                Layout {
                    width,
                    height,
                    content: Content::Group(layers),
                }
            }
            Self::Canvas {
                id,
                width,
                height,
                commands,
            } => {
                let mut node = Node::new(id, String::new(), Role::Decoration, false);
                node.canvas = Some(commands);
                Layout {
                    width,
                    height,
                    content: Content::Leaf(Box::new(node)),
                }
            }
            Self::Color { id, rgba } => Layout {
                width: proposal.width.unwrap_or(10.0),
                height: proposal.height.unwrap_or(10.0),
                content: Content::Leaf(Box::new(decoration(id, rgba))),
            },
            Self::Foreground { rgba, child } => child.measure(Proposal {
                foreground: Some(rgba),
                ..proposal
            })?,
            Self::Background { id, rgba, child } => {
                let child = child.measure(proposal)?;
                let (width, height) = (child.width, child.height);
                let background = Layout {
                    width,
                    height,
                    content: Content::Leaf(Box::new(decoration(id, rgba))),
                };
                Layout {
                    width,
                    height,
                    content: Content::Group(vec![(0.0, 0.0, background), (0.0, 0.0, child)]),
                }
            }
            Self::Surface {
                id,
                shape,
                style,
                edges,
                child,
            } => {
                let mut node = decoration(id, [0; 4]);
                node.surface = Some(PaintSurface { shape, style });
                node.hit_testing_disabled = true;
                let child = child.measure(proposal)?;
                Layout {
                    width: child.width,
                    height: child.height,
                    content: Content::Surface {
                        node: Box::new(node),
                        edges,
                        child: Box::new(child),
                    },
                }
            }
            Self::Frame { spec, child } => {
                let child = child.measure(spec.child_proposal(proposal)?)?;
                spec.wrap(proposal, child)
            }
            Self::IgnoresSafeArea {
                container,
                keyboard,
                edges,
                child,
            } => {
                let layout = child.as_ref().clone().measure(proposal)?;
                Layout {
                    width: layout.width,
                    height: layout.height,
                    content: Content::IgnoresSafeArea {
                        container,
                        keyboard,
                        edges,
                        element: child,
                        proposal,
                        child: Box::new(layout),
                    },
                }
            }
            Self::SafeAreaInset {
                edge,
                alignment,
                spacing,
                child,
                inset,
            } => measure_safe_area_inset(edge, alignment, spacing, *child, *inset, proposal)?,
            Self::FixedSize {
                horizontal,
                vertical,
                child,
            } => child.measure(proposal.for_fixed_size(horizontal, vertical))?,
            Self::Spacer { min_length } => {
                let minimum = spacer_minimum(min_length);
                let width = if proposal.stack_axis != Some(Axis::Vertical) {
                    proposal.width.unwrap_or(minimum).max(minimum)
                } else {
                    0.0
                };
                let height = if proposal.stack_axis != Some(Axis::Horizontal) {
                    proposal.height.unwrap_or(minimum).max(minimum)
                } else {
                    0.0
                };
                Layout {
                    width,
                    height,
                    content: Content::Group(Vec::new()),
                }
            }
            Self::Divider {
                id,
                thickness,
                rgba,
            } => {
                let axis = proposal.divider_axis();
                let length = proposal.along(axis.cross()).unwrap_or(10.0);
                let (width, height) = match axis {
                    Axis::Vertical => (length, thickness),
                    Axis::Horizontal => (thickness, length),
                };
                let mut node = decoration(id, rgba);
                node.divider_axis = Some(axis);
                Layout {
                    width,
                    height,
                    content: Content::Leaf(Box::new(node)),
                }
            }
            Self::Text {
                id,
                label,
                ink,
                font,
                layout,
                spans,
            } => {
                let shaped = layout.map(|layout| {
                    shape_text(
                        &label,
                        &spans,
                        font.as_ref(),
                        proposal.fonts,
                        TextConstraints {
                            width: proposal.width,
                            height: proposal.height,
                            line_limit: layout.line_limit(),
                        },
                    )
                });
                let mut node = Node::new(id, label, Role::Text, false);
                node.ink = ink;
                node.foreground = proposal.foreground;
                if let Some(shaped) = shaped {
                    node.shaped_label = shaped.into();
                    measured_leaf(node, proposal.width)
                } else {
                    leaf(node, proposal, font.as_ref())
                }
            }
            Self::Button {
                id,
                label,
                enabled,
                accessibility_label,
                label_frame,
                font,
                plain,
                chrome,
            } => {
                let mut node = Node::new(id, label, Role::Button, enabled);
                node.accessibility_label = accessibility_label;
                let ink = chrome.map(|chrome| chrome.apply(&mut node));
                node.foreground = proposal.foreground.or(ink);
                if plain == Some(true) {
                    node.alpha = Some(0);
                }
                if let Some(frame) = label_frame {
                    node.shape_label(font.as_ref(), Some(proposal.fonts));
                    let offered = frame.child_proposal(proposal)?;
                    let text_width = node.shaped_label.advance.max(1.0);
                    let label_width = text_width.min(offered.width.unwrap_or(text_width));
                    let label_height = node.shaped_label.height;
                    let width = frame.horizontal.size(proposal.width, label_width);
                    let height = frame.vertical.size(proposal.height, label_height);
                    let x = frame.horizontal_alignment.offset(width - label_width);
                    let y = frame.vertical_alignment.offset(height - label_height);
                    node.label_bounds = Some(Bounds {
                        left: x,
                        top: y,
                        right: x + label_width,
                        bottom: y + label_height,
                    });
                    Layout {
                        width,
                        height,
                        content: Content::Leaf(Box::new(node)),
                    }
                } else {
                    leaf(node, proposal, font.as_ref())
                }
            }
            Self::ButtonContent {
                id,
                enabled,
                plain,
                accessibility_label,
                chrome,
                menu_trigger,
                child,
            } => {
                let mut node = Node::new(id, String::new(), Role::Button, enabled);
                node.accessibility_label = accessibility_label;
                let ink = chrome.map(|chrome| chrome.apply(&mut node));
                let proposal = Proposal {
                    foreground: proposal.foreground.or(ink),
                    ..proposal
                };
                let padding = if plain { 0.0 } else { 12.0 };
                let child = child.measure(proposal.inset(2.0 * padding, 0.0))?;
                node.menu_trigger = menu_trigger;
                if plain {
                    node.alpha = Some(0);
                }
                let width = (child.width + 2.0 * padding).max(if plain { 0.0 } else { 44.0 });
                let height = child.height.max(if plain { 0.0 } else { 44.0 });
                Layout {
                    width,
                    height,
                    content: Content::Button {
                        node: Box::new(node),
                        inset: ((width - child.width) / 2.0, (height - child.height) / 2.0),
                        child: Box::new(child),
                        plain,
                    },
                }
            }
            Self::Grid {
                columns,
                alignment,
                spacing,
                children,
            } => grid::measure(&columns, alignment, spacing, children, proposal)?,
            Self::Toggle {
                id,
                label,
                checked,
                enabled,
                accessibility_label,
                font,
            } => {
                let mut node = Node::new(id, label, Role::Toggle, enabled);
                node.checked = Some(checked);
                node.accessibility_label = accessibility_label;
                node.foreground = proposal.foreground;
                leaf(node, proposal, font.as_ref())
            }
            Self::TextField {
                id,
                label,
                value,
                enabled,
                accessibility_label,
                font,
                secure,
                input,
                input_focus,
            } => {
                let mut node = Node::new(id, label, Role::TextField, enabled);
                node.value = Some(value);
                node.secure = secure;
                node.text_input = input;
                node.input_focus = input_focus;
                node.accessibility_label = accessibility_label;
                node.foreground = proposal.foreground;
                leaf(node, proposal, font.as_ref())
            }
            Self::TextEditor {
                id,
                value,
                enabled,
                input_focus,
            } => {
                let mut node = Node::new(id, "Text editor".into(), Role::TextEditor, enabled);
                node.value = Some(value);
                node.input_focus = input_focus;
                node.foreground = proposal.foreground;
                Layout {
                    width: proposal.width.unwrap_or(160.0),
                    height: proposal.height.unwrap_or(96.0),
                    content: Content::Leaf(Box::new(node)),
                }
            }
            Self::Picker {
                id,
                label,
                options,
                selected,
                enabled,
            } => {
                let mut node = Node::new(id, label, Role::Picker, enabled);
                node.value = Some(selected.to_string());
                node.options = Some(options);
                Layout {
                    width: proposal.width.unwrap_or(160.0),
                    height: proposal.height.unwrap_or(44.0).min(44.0),
                    content: Content::Leaf(Box::new(node)),
                }
            }
            Self::Padding {
                top,
                bottom,
                leading,
                trailing,
                child,
            } => {
                let [top, bottom, leading, trailing] =
                    [top, bottom, leading, trailing].map(f64::from);
                let child = child.measure(proposal.inset(leading + trailing, top + bottom))?;
                Layout {
                    width: (child.width + leading + trailing).max(0.0),
                    height: (child.height + top + bottom).max(0.0),
                    content: Content::Group(vec![(leading, top, child)]),
                }
            }
            Self::Stack {
                axis,
                alignment,
                spacing,
                children,
            } => measure_stack(children, axis, alignment, spacing, proposal)?,
            Self::ZStack {
                horizontal,
                vertical,
                children,
            } => {
                let proposal = Proposal {
                    stack_axis: None,
                    ..proposal
                };
                let children = children
                    .into_iter()
                    .map(|child| child.measure(proposal))
                    .collect::<Result<Vec<_>, _>>()?;
                let (width, height) = children
                    .iter()
                    .fold((0.0_f64, 0.0_f64), |(width, height), child| {
                        (width.max(child.width), height.max(child.height))
                    });
                let positions = children
                    .into_iter()
                    .map(|child| {
                        (
                            horizontal.offset(width - child.width),
                            vertical.offset(height - child.height),
                            child,
                        )
                    })
                    .collect();
                Layout {
                    width,
                    height,
                    content: Content::Group(positions),
                }
            }
            Self::Scroll {
                id,
                axis,
                position,
                hosted,
                list_gestures,
                scroll_enabled,
                child,
            } => {
                let child = child.measure(Proposal {
                    width: if axis.horizontal() {
                        None
                    } else {
                        proposal.width
                    },
                    height: if axis.vertical() {
                        None
                    } else {
                        proposal.height
                    },
                    stack_axis: None,
                    ..proposal
                })?;
                Layout {
                    width: proposal.width.unwrap_or(child.width),
                    height: proposal.height.unwrap_or(child.height),
                    content: Content::Scroll {
                        id,
                        axis,
                        position: hosted.as_ref().map(|state| state.position).or(position),
                        hosted: hosted.is_some(),
                        list_gestures,
                        scroll_enabled: hosted
                            .as_ref()
                            .map(|state| state.enabled)
                            .or(scroll_enabled)
                            .unwrap_or(true),
                        request: hosted.and_then(|state| state.request),
                        child: Box::new(child),
                    },
                }
            }
            Self::ScrollTarget { id, child } => {
                let child = child.measure(proposal)?;
                Layout {
                    width: child.width,
                    height: child.height,
                    content: Content::ScrollTarget(id, Box::new(child)),
                }
            }
            Self::Fill { id, rgba } => leaf(decoration(id, rgba), proposal, None),
            Self::HitTestingDisabled { child } => {
                let child = child.measure(proposal)?;
                Layout {
                    width: child.width,
                    height: child.height,
                    content: Content::HitTestingDisabled(Box::new(child)),
                }
            }
            Self::ContentShape { id, spec, child } => {
                let child = child.measure(proposal)?;
                Layout {
                    width: child.width,
                    height: child.height,
                    content: Content::ContentShape {
                        id,
                        spec,
                        child: Box::new(child),
                    },
                }
            }
            Self::Gesture {
                id,
                spec,
                priority,
                blocks_touch_scroll,
                context_menu,
                child,
            } => {
                let child = child.measure(proposal)?;
                let mut node = decoration(id, [0; 4]);
                node.blocks_touch_scroll = blocks_touch_scroll;
                node.context_menu = context_menu;
                node.enabled = context_menu;
                node.gesture = Some(GestureRegion {
                    spec,
                    priority,
                    parent: None,
                });
                Layout {
                    width: child.width,
                    height: child.height,
                    content: Content::Gesture {
                        node: Box::new(node),
                        child: Box::new(child),
                    },
                }
            }
            Self::PresentationAnchor { id, child } => {
                let child = child.measure(proposal)?;
                Layout {
                    width: child.width,
                    height: child.height,
                    content: Content::PresentationAnchor(id, Box::new(child)),
                }
            }
            Self::Slider {
                id,
                range,
                enabled,
                accessibility_label,
                native,
                tint,
            } => {
                let mut node = Node::new(id, String::new(), Role::Slider, enabled);
                node.range = Some(range);
                node.accessibility_label = accessibility_label;
                node.alpha = Some(0);
                node.native = native.unwrap_or(false);
                node.foreground = tint;
                let (width, height) = if node.native {
                    (proposal.width.unwrap_or(120.0), 44.0)
                } else {
                    (
                        proposal.width.unwrap_or(0.0),
                        proposal.height.unwrap_or(0.0),
                    )
                };
                Layout {
                    width,
                    height,
                    content: Content::Leaf(Box::new(node)),
                }
            }
            Self::PickerInput {
                id,
                label,
                picker,
                enabled,
            } => {
                let width = picker.width();
                let mut node = Node::new(id, label, Role::PickerInput, enabled);
                node.picker = Some(picker);
                node.alpha = Some(0);
                Layout {
                    width: width.min(proposal.width.unwrap_or(width)),
                    height: 44.0,
                    content: Content::Leaf(Box::new(node)),
                }
            }
            Self::WebView { id, document } => {
                let mut node = decoration(id, [0, 0, 0, 0]);
                node.web_view = Some(document);
                Layout {
                    width: proposal.width.unwrap_or(0.0),
                    height: proposal.height.unwrap_or(0.0),
                    content: Content::Leaf(Box::new(node)),
                }
            }
            Self::UiView {
                id,
                width,
                height,
                flexible,
                child,
            } => {
                let offered = UIViewProposal {
                    id,
                    width: proposal.width,
                    height: proposal.height,
                };
                let width = if flexible {
                    proposal.width.unwrap_or(width)
                } else {
                    width
                };
                let height = if flexible {
                    proposal.height.unwrap_or(height)
                } else {
                    height
                };
                let child = child.measure(Proposal {
                    width: Some(width),
                    height: Some(height),
                    ..proposal
                })?;
                Layout {
                    width,
                    height,
                    content: Content::UiView {
                        proposal: offered,
                        child: Box::new(child),
                    },
                }
            }
            Self::GeometryReader { id, children } => {
                let width = proposal.width.unwrap_or(GEOMETRY_IDEAL_LENGTH);
                let height = proposal.height.unwrap_or(GEOMETRY_IDEAL_LENGTH);
                let content_proposal = Proposal {
                    width: Some(width),
                    height: Some(height),
                    stack_axis: None,
                    ..proposal
                };
                let children = children
                    .into_iter()
                    .map(|child| child.measure(content_proposal))
                    .collect::<Result<_, _>>()?;
                Layout {
                    width,
                    height,
                    content: Content::GeometryReader { id, children },
                }
            }
            Self::Positioned {
                width,
                height,
                children,
            } => {
                let mut placed = Vec::with_capacity(children.len());
                for child in children {
                    let mut layout = child.element.measure(Proposal {
                        width: Some(child.width),
                        height: Some(child.height),
                        stack_axis: None,
                        ..proposal
                    })?;
                    layout.width = child.width;
                    layout.height = child.height;
                    placed.push((child.x, child.y, layout));
                }
                Layout {
                    width,
                    height,
                    content: Content::Group(placed),
                }
            }
        })
    }
}

fn decoration(id: u32, [r, g, b, alpha]: [u8; 4]) -> Node {
    let mut node = Node::new(id, String::new(), Role::Decoration, false);
    node.rgb = [r, g, b];
    node.alpha = Some(alpha);
    node.label = None;
    node
}

impl PickerInput {
    fn width(&self) -> f64 {
        match self.kind {
            crate::PickerInputKind::Date => 136.0,
            crate::PickerInputKind::Time => 116.0,
            crate::PickerInputKind::DateTime => 208.0,
            crate::PickerInputKind::Color => 52.0,
        }
    }
}

fn leaf<'a>(mut node: Node, proposal: Proposal<'a>, font: Option<&LabelStyle>) -> Layout<'a> {
    node.shape_label(font, Some(proposal.fonts));
    measured_leaf(node, proposal.width)
}

fn measured_leaf<'a>(node: Node, available: Option<f64>) -> Layout<'a> {
    let advance = node.shaped_label.advance;
    let (width, height) = match node.role {
        Role::Text => (advance.max(1.0), node.shaped_label.height),
        Role::Toggle | Role::TextField => (available.unwrap_or((advance + 24.0).max(44.0)), 44.0),
        Role::Button => (
            (advance + 24.0).max(44.0),
            node.shaped_label.height.max(44.0),
        ),
        Role::Decoration
        | Role::Image
        | Role::Slider
        | Role::Picker
        | Role::TextEditor
        | Role::PickerInput => (44.0, 44.0),
        Role::Progress => (0.0, 0.0),
    };
    Layout {
        width: width.min(available.unwrap_or(width)),
        height,
        content: Content::Leaf(Box::new(node)),
    }
}

#[derive(Clone, Copy)]
struct Proposal<'a> {
    width: Option<f64>,
    height: Option<f64>,
    stack_axis: Option<Axis>,
    images: &'a ImageResources,
    fonts: &'a FontResources,
    foreground: Option<[u8; 4]>,
}

impl Proposal<'_> {
    fn divider_axis(self) -> Axis {
        self.stack_axis.unwrap_or(Axis::Vertical)
    }

    fn along(self, axis: Axis) -> Option<f64> {
        match axis {
            Axis::Horizontal => self.width,
            Axis::Vertical => self.height,
        }
    }

    fn with_length(self, axis: Axis, length: Option<f64>) -> Self {
        match axis {
            Axis::Horizontal => Self {
                width: length,
                ..self
            },
            Axis::Vertical => Self {
                height: length,
                ..self
            },
        }
    }

    fn for_fixed_size(self, horizontal: bool, vertical: bool) -> Self {
        Self {
            width: if horizontal { None } else { self.width },
            height: if vertical { None } else { self.height },
            ..self
        }
    }

    fn for_aspect_ratio(self, ratio: f64, mode: ContentMode) -> Self {
        // A one-dimensional ideal has no finite fill that covers both axes.
        // Keep its collapsed axis at zero and use the available length.
        if ratio == 0.0 {
            return self.with_length(Axis::Horizontal, Some(0.0));
        }
        if ratio == f64::INFINITY {
            return self.with_length(Axis::Vertical, Some(0.0));
        }
        let from_width = |width: f64| (width, if width == 0.0 { 0.0 } else { width / ratio });
        let from_height = |height: f64| (if height == 0.0 { 0.0 } else { height * ratio }, height);
        let (width, height) = match (self.width, self.height) {
            (None, None) => return self,
            (Some(width), None) => from_width(width),
            (None, Some(height)) => from_height(height),
            (Some(width), Some(height)) => {
                let by_width = from_width(width);
                match mode {
                    ContentMode::Fit if by_width.1 <= height => by_width,
                    ContentMode::Fill if by_width.1 >= height => by_width,
                    _ => from_height(height),
                }
            }
        };
        Self {
            width: Some(width),
            height: Some(height),
            ..self
        }
    }

    fn inset(self, width: f64, height: f64) -> Self {
        Self {
            width: self.width.map(|p| (p - width).max(0.0)),
            height: self.height.map(|p| (p - height).max(0.0)),
            ..self
        }
    }
}

fn aspect_ratio(
    ratio: Option<f64>,
    child: &Element,
    proposal: Proposal<'_>,
) -> Result<f64, String> {
    if let Some(ratio) = ratio {
        return if ratio.is_finite() && ratio > 0.0 {
            Ok(ratio)
        } else {
            Err("Invalid SwiftUI aspect ratio.".into())
        };
    }

    let ideal = child.clone().measure(proposal.for_fixed_size(true, true))?;
    // The native modifier uses a square when both ideal dimensions are zero.
    Ok(if ideal.width == 0.0 && ideal.height == 0.0 {
        1.0
    } else {
        ideal.width / ideal.height
    })
}

#[derive(Clone, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct TextLayoutSpec {
    line_limit: Option<i64>,
}

impl TextLayoutSpec {
    fn line_limit(&self) -> Option<usize> {
        self.line_limit
            .map(|count| usize::try_from(count.max(1)).unwrap_or(usize::MAX))
    }
}

#[derive(Clone, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct FrameSpec {
    horizontal: FrameDimension,
    vertical: FrameDimension,
    horizontal_alignment: Alignment,
    vertical_alignment: Alignment,
}

#[derive(Clone, Deserialize)]
#[serde(deny_unknown_fields)]
struct FrameDimension {
    fixed: Option<f64>,
    minimum: Option<f64>,
    ideal: Option<f64>,
    maximum: Option<f64>,
    #[serde(default)]
    unbounded: bool,
}

#[derive(Clone, Copy)]
struct Limits {
    min: f64,
    max: f64,
}

impl Limits {
    fn fixed(value: f64) -> Self {
        Self {
            min: value,
            max: value,
        }
    }

    fn padded(self, amount: f64) -> Self {
        Self {
            min: (self.min + amount).max(0.0),
            max: (self.max + amount).max(0.0),
        }
    }

    fn flexibility(self) -> f64 {
        self.max - self.min
    }
}

impl FrameDimension {
    fn validate(&self) -> Result<(), String> {
        if [self.fixed, self.minimum, self.ideal, self.maximum]
            .into_iter()
            .flatten()
            .any(|size| size < 0.0 || !size.is_finite())
            || self.minimum.unwrap_or(0.0) > self.maximum.unwrap_or(f64::INFINITY)
        {
            return Err("Invalid SwiftUI frame dimensions.".into());
        }
        Ok(())
    }

    fn clamp(&self, size: f64) -> f64 {
        size.max(self.minimum.unwrap_or(0.0))
            .min(self.maximum.unwrap_or(f64::INFINITY))
    }

    fn proposal(&self, parent: Option<f64>) -> Option<f64> {
        self.fixed
            .or_else(|| parent.or(self.ideal).map(|size| self.clamp(size)))
    }

    fn size(&self, parent: Option<f64>, child: f64) -> f64 {
        if let Some(fixed) = self.fixed {
            return fixed;
        }
        let size = match parent.or(self.ideal) {
            Some(offered)
                if (self.minimum.is_some() && offered <= child)
                    || ((self.maximum.is_some() || self.unbounded) && offered >= child) =>
            {
                offered
            }
            _ => child,
        };
        self.clamp(size)
    }

    fn limits(&self, child: Limits) -> Limits {
        if let Some(fixed) = self.fixed {
            return Limits::fixed(fixed.max(0.0));
        }
        Limits {
            min: self.clamp(if self.minimum.is_some() {
                0.0
            } else {
                child.min
            }),
            max: self.clamp(if self.maximum.is_some() || self.unbounded {
                f64::INFINITY
            } else {
                child.max
            }),
        }
    }
}

impl FrameSpec {
    fn child_proposal<'a>(&self, parent: Proposal<'a>) -> Result<Proposal<'a>, String> {
        self.horizontal.validate()?;
        self.vertical.validate()?;
        Ok(Proposal {
            width: self.horizontal.proposal(parent.width),
            height: self.vertical.proposal(parent.height),
            ..parent
        })
    }

    fn wrap<'a>(&self, parent: Proposal<'a>, child: Layout<'a>) -> Layout<'a> {
        let width = self.horizontal.size(parent.width, child.width);
        let height = self.vertical.size(parent.height, child.height);
        let x = self.horizontal_alignment.offset(width - child.width);
        let y = self.vertical_alignment.offset(height - child.height);
        Layout {
            width,
            height,
            content: Content::Group(vec![(x, y, child)]),
        }
    }

    fn along(&self, axis: Axis) -> &FrameDimension {
        match axis {
            Axis::Horizontal => &self.horizontal,
            Axis::Vertical => &self.vertical,
        }
    }
}

impl Alignment {
    fn offset(self, remaining: f64) -> f64 {
        match self {
            Self::Start => 0.0,
            Self::Center => remaining / 2.0,
            Self::End => remaining,
        }
    }
}

impl Element {
    fn limits(&self, axis: Axis, proposal: Proposal<'_>) -> Limits {
        match self {
            Self::Canvas { width, height, .. } => Limits::fixed(match axis {
                Axis::Horizontal => *width,
                Axis::Vertical => *height,
            }),
            Self::Color { .. }
            | Self::Shape { .. }
            | Self::Image {
                resizable: true, ..
            } => Limits {
                min: 0.0,
                max: f64::INFINITY,
            },
            Self::Image {
                path, point_size, ..
            } => {
                let [width, height] = point_size.unwrap_or_else(|| {
                    crate::raster::resolve(proposal.images, path)
                        .map_or([0.0, 0.0], |(_, (width, height))| [width, height])
                });
                let length = match axis {
                    Axis::Horizontal => width,
                    Axis::Vertical => height,
                };
                Limits::fixed(length)
            }
            Self::Foreground { child, .. }
            | Self::Background { child, .. }
            | Self::Surface { child, .. }
            | Self::Clip { child, .. }
            | Self::AccessibilityLabel { child, .. }
            | Self::Accessibility { child, .. }
            | Self::AccessibilityHidden { child }
            | Self::Progress { child, .. }
            | Self::ScrollTarget { child, .. }
            | Self::Offset { child, .. }
            | Self::Transition { child, .. }
            | Self::Opacity { child, .. }
            | Self::AnimationScope { child, .. }
            | Self::Layer { child, .. } => child.limits(axis, proposal),
            Self::ProgressIndicator { indicator, .. } => {
                if axis == Axis::Horizontal && indicator.diameter.is_none() {
                    Limits {
                        min: 0.0,
                        max: f64::INFINITY,
                    }
                } else {
                    Limits::fixed(indicator.diameter.unwrap_or(4.0))
                }
            }
            Self::Text {
                label,
                font,
                layout: Some(layout),
                spans,
                ..
            } => {
                let shape = |width, line_limit| {
                    shape_text(
                        label,
                        spans,
                        font.as_ref(),
                        proposal.fonts,
                        TextConstraints {
                            width,
                            height: None,
                            line_limit,
                        },
                    )
                };
                match axis {
                    Axis::Horizontal => Limits {
                        min: 0.0,
                        max: shape(None, layout.line_limit()).advance.max(1.0),
                    },
                    Axis::Vertical => Limits {
                        min: shape(proposal.width, Some(1)).height,
                        max: shape(proposal.width, layout.line_limit()).height,
                    },
                }
            }
            Self::Text { label, font, .. } => {
                text_limits(label, font.as_ref(), axis, proposal.fonts)
            }
            Self::Button {
                label,
                label_frame,
                font,
                ..
            } => {
                let intrinsic = text_limits(label, font.as_ref(), axis, proposal.fonts);
                if let Some(frame) = label_frame {
                    frame.along(axis).limits(intrinsic)
                } else {
                    match axis {
                        Axis::Horizontal => Limits {
                            min: 0.0,
                            max: (intrinsic.max + 24.0).max(44.0),
                        },
                        Axis::Vertical => Limits::fixed(intrinsic.max.max(44.0)),
                    }
                }
            }
            Self::ButtonContent { child, plain, .. } => {
                let child = child.limits(axis, proposal);
                if *plain {
                    child
                } else {
                    let padding = if axis == Axis::Horizontal { 24.0 } else { 0.0 };
                    Limits {
                        min: (child.min + padding).max(44.0),
                        max: (child.max + padding).max(44.0),
                    }
                }
            }
            Self::Grid { .. } => Limits {
                min: 0.0,
                max: f64::INFINITY,
            },
            Self::TextEditor { .. } => Limits {
                min: 0.0,
                max: f64::INFINITY,
            },
            Self::Toggle { .. } | Self::TextField { .. } | Self::Picker { .. }
                if axis == Axis::Horizontal =>
            {
                Limits {
                    min: 0.0,
                    max: f64::INFINITY,
                }
            }
            Self::Toggle { .. }
            | Self::TextField { .. }
            | Self::Picker { .. }
            | Self::Fill { .. } => Limits::fixed(44.0),
            Self::Slider {
                native: Some(true), ..
            } if axis == Axis::Vertical => Limits::fixed(44.0),
            Self::PickerInput { picker, .. } if axis == Axis::Horizontal => Limits {
                min: 0.0,
                max: picker.width(),
            },
            Self::PickerInput { .. } => Limits::fixed(44.0),
            Self::Frame { spec, child } => spec.along(axis).limits(child.limits(axis, proposal)),
            Self::AspectRatio {
                ratio,
                content_mode,
                child,
            } => {
                let mut limits = child.limits(axis, proposal);
                let cross_proposal = proposal.with_length(axis, None);
                if let Ok(ratio) = aspect_ratio(*ratio, child, proposal)
                    && let Some(length) = cross_proposal
                        .for_aspect_ratio(ratio, *content_mode)
                        .along(axis)
                    && length.is_finite()
                {
                    let length = length.clamp(limits.min, limits.max);
                    match content_mode {
                        ContentMode::Fit => limits.max = length,
                        ContentMode::Fill => limits.min = length,
                    }
                }
                limits
            }
            Self::SafeAreaRoot { child } | Self::IgnoresSafeArea { child, .. } => {
                child.limits(axis, proposal)
            }
            Self::SafeAreaInset {
                edge,
                spacing,
                child,
                inset,
                ..
            } => {
                let child = child.limits(axis, proposal);
                let inset = inset.limits(axis, proposal);
                if edge.axis() == axis {
                    Limits {
                        min: (child.min + inset.min + spacing).max(0.0),
                        max: (child.max + inset.max + spacing).max(0.0),
                    }
                } else {
                    Limits {
                        min: child.min.max(inset.min),
                        max: child.max.max(inset.max),
                    }
                }
            }
            Self::FixedSize {
                horizontal,
                vertical,
                child,
            } => {
                let limits = child.limits(axis, proposal.for_fixed_size(*horizontal, *vertical));
                let fixed = match axis {
                    Axis::Horizontal => *horizontal,
                    Axis::Vertical => *vertical,
                };
                if fixed && limits.max.is_finite() {
                    Limits::fixed(limits.max)
                } else {
                    limits
                }
            }
            Self::Spacer { min_length } => {
                if proposal.stack_axis.is_none_or(|parent| parent == axis) {
                    Limits {
                        min: spacer_minimum(*min_length),
                        max: f64::INFINITY,
                    }
                } else {
                    Limits::fixed(0.0)
                }
            }
            Self::Divider { thickness, .. } => {
                if axis == proposal.divider_axis() {
                    Limits::fixed(*thickness)
                } else {
                    Limits {
                        min: 0.0,
                        max: f64::INFINITY,
                    }
                }
            }
            Self::Padding {
                top,
                bottom,
                leading,
                trailing,
                child,
            } => {
                let [top, bottom, leading, trailing] =
                    [*top, *bottom, *leading, *trailing].map(f64::from);
                child.limits(axis, proposal).padded(match axis {
                    Axis::Horizontal => leading + trailing,
                    Axis::Vertical => top + bottom,
                })
            }
            Self::Stack {
                axis: main,
                spacing,
                children,
                ..
            } => {
                let child_limits = children.iter().map(|child| {
                    child.limits(
                        axis,
                        Proposal {
                            stack_axis: Some(*main),
                            ..proposal
                        },
                    )
                });
                if *main == axis {
                    let spacing = stack_gaps(children, *spacing).sum::<f64>();
                    child_limits.fold(Limits::fixed(spacing), |sum, child| Limits {
                        min: sum.min + child.min,
                        max: sum.max + child.max,
                    })
                } else {
                    child_limits.fold(Limits::fixed(0.0), |cross, child| Limits {
                        min: cross.min.max(child.min),
                        max: cross.max.max(child.max),
                    })
                }
            }
            Self::ZStack { children, .. } => children
                .iter()
                .map(|child| {
                    child.limits(
                        axis,
                        Proposal {
                            stack_axis: None,
                            ..proposal
                        },
                    )
                })
                .fold(Limits::fixed(0.0), |stack, child| Limits {
                    min: stack.min.max(child.min),
                    max: stack.max.max(child.max),
                }),
            Self::HitTestingDisabled { child }
            | Self::ContentShape { child, .. }
            | Self::PresentationAnchor { child, .. }
            | Self::Gesture { child, .. } => child.limits(axis, proposal),
            Self::GeometryReader { .. } if proposal.along(axis).is_none() => {
                Limits::fixed(GEOMETRY_IDEAL_LENGTH)
            }
            Self::UiView { .. }
            | Self::WebView { .. }
            | Self::Slider { .. }
            | Self::GeometryReader { .. } => Limits {
                min: 0.0,
                max: f64::INFINITY,
            },
            Self::Positioned { width, height, .. } => Limits::fixed(match axis {
                Axis::Horizontal => *width,
                Axis::Vertical => *height,
            }),
            Self::Scroll { .. } => Limits {
                min: 0.0,
                max: f64::INFINITY,
            },
        }
    }
}

fn spacer_minimum(min_length: Option<i32>) -> f64 {
    f64::from(min_length.unwrap_or(8).max(0))
}

fn text_limits(
    label: &str,
    style: Option<&LabelStyle>,
    axis: Axis,
    fonts: &FontResources,
) -> Limits {
    let shaped = shape_with_style(label, style, Some(fonts));
    match axis {
        Axis::Horizontal => Limits {
            min: 0.0,
            max: shaped.advance.max(1.0),
        },
        Axis::Vertical => Limits::fixed(shaped.height),
    }
}

fn stack_gaps(children: &[Element], spacing: Option<f64>) -> impl Iterator<Item = f64> + '_ {
    children.windows(2).map(move |pair| {
        if let Some(spacing) = spacing {
            spacing
        } else if pair.iter().any(|mut child| {
            while let Element::Offset { child: content, .. }
            | Element::Transition { child: content, .. }
            | Element::Opacity { child: content, .. }
            | Element::Surface { child: content, .. }
            | Element::AnimationScope { child: content, .. }
            | Element::AccessibilityLabel { child: content, .. }
            | Element::Accessibility { child: content, .. }
            | Element::AccessibilityHidden { child: content }
            | Element::HitTestingDisabled { child: content }
            | Element::ContentShape { child: content, .. }
            | Element::Gesture { child: content, .. }
            | Element::PresentationAnchor { child: content, .. } = child
            {
                child = content;
            }
            matches!(child, Element::Spacer { .. })
        }) {
            0.0
        } else {
            8.0
        }
    })
}

fn measure_safe_area_inset<'a>(
    edge: Edge,
    alignment: Alignment,
    spacing: f64,
    child: Element,
    inset: Element,
    proposal: Proposal<'a>,
) -> Result<Layout<'a>, String> {
    let axis = edge.axis();
    let inset = inset.measure(Proposal {
        stack_axis: None,
        ..proposal.with_length(
            axis,
            proposal
                .along(axis)
                .map(|length| (length - spacing).max(0.0)),
        )
    })?;
    let reserved = inset.length(axis) + spacing;
    let child = child.measure(
        proposal.with_length(
            axis,
            proposal
                .along(axis)
                .map(|length| (length - reserved).max(0.0)),
        ),
    )?;
    let cross = axis.cross();
    let cross_length = child.length(cross).max(inset.length(cross));
    // Center the content in the reported size, then align the inset to
    // the content's own edges, even when the inset is wider than the content.
    let child_cross = (cross_length - child.length(cross)) / 2.0;
    let inset_cross = child_cross + alignment.offset(child.length(cross) - inset.length(cross));
    let (child_main, inset_main) = if edge.is_start() {
        (reserved, 0.0)
    } else {
        (0.0, child.length(axis) + spacing)
    };
    let (width, height) = axis.coordinates((child.length(axis) + reserved).max(0.0), cross_length);
    let (child_x, child_y) = axis.coordinates(child_main, child_cross);
    let (inset_x, inset_y) = axis.coordinates(inset_main, inset_cross);
    Ok(Layout {
        width,
        height,
        content: Content::SafeAreaInset {
            edge,
            reserved,
            content: (child_x, child_y, Box::new(child)),
            inset: (inset_x, inset_y, Box::new(inset)),
        },
    })
}

impl Axis {
    fn cross(self) -> Self {
        match self {
            Self::Horizontal => Self::Vertical,
            Self::Vertical => Self::Horizontal,
        }
    }

    fn coordinates(self, main: f64, cross: f64) -> (f64, f64) {
        match self {
            Self::Horizontal => (main, cross),
            Self::Vertical => (cross, main),
        }
    }
}

fn measure_stack<'a>(
    children: Vec<Element>,
    axis: Axis,
    alignment: Alignment,
    spacing: Option<f64>,
    proposal: Proposal<'a>,
) -> Result<Layout<'a>, String> {
    let gaps: Vec<_> = stack_gaps(&children, spacing).collect();
    let mut children: Vec<_> = children
        .into_iter()
        .enumerate()
        .map(|(index, child)| {
            let limits = child.limits(
                axis,
                Proposal {
                    stack_axis: Some(axis),
                    ..proposal
                },
            );
            (index, child, limits)
        })
        .collect();
    // Propose to the least flexible children first. Keep their original
    // order for placement and reserve the remaining children's minimums.
    children.sort_by(|a, b| a.2.flexibility().total_cmp(&b.2.flexibility()));
    let mut length = proposal
        .along(axis)
        .map(|length| (length - gaps.iter().sum::<f64>()).max(0.0));
    let mut remaining_minimum: f64 = children.iter().map(|child| child.2.min).sum();
    let mut remaining_count = children.len();
    let mut layouts = Vec::with_capacity(remaining_count);
    let cross_axis = axis.cross();
    let mut dividers = Vec::new();
    for (index, child, limits) in children {
        remaining_minimum -= limits.min;
        let offer = length.map(|length| {
            let share = length / remaining_count as f64;
            let after_minimums = (length - remaining_minimum).max(limits.min);
            share.min(after_minimums).max(limits.min)
        });
        let offer = Proposal {
            stack_axis: Some(axis),
            ..proposal.with_length(axis, offer)
        };
        if offer.along(cross_axis).is_none() && child.is_stack_divider() {
            dividers.push((layouts.len(), child.clone(), offer));
        }
        let layout = child.measure(offer)?;
        if let Some(length) = &mut length {
            *length = (*length - layout.length(axis)).max(0.0);
        }
        remaining_count -= 1;
        layouts.push((index, layout));
    }
    if !dividers.is_empty() {
        // An unspecified cross-axis proposal leaves the stack sized to its
        // content. Offer its dividers that length through their modifiers.
        let cross = layouts
            .iter()
            .map(|(_, child)| child.length(cross_axis))
            .fold(0.0, f64::max);
        for (index, divider, offer) in dividers {
            let layout = &mut layouts[index].1;
            if layout.length(cross_axis) < cross {
                *layout = divider.measure(offer.with_length(cross_axis, Some(cross)))?;
            }
        }
    }
    layouts.sort_by_key(|(index, _)| *index);
    Ok(stack(
        layouts.into_iter().map(|(_, child)| child).collect(),
        axis,
        alignment,
        &gaps,
    ))
}

fn stack<'a>(
    children: Vec<Layout<'a>>,
    axis: Axis,
    alignment: Alignment,
    gaps: &[f64],
) -> Layout<'a> {
    let cross_axis = axis.cross();
    let cross = children
        .iter()
        .map(|child| child.length(cross_axis))
        .fold(0.0, f64::max);
    let mut offset = 0.0;
    let mut placed = Vec::with_capacity(children.len());
    for (index, child) in children.into_iter().enumerate() {
        let cross_offset = alignment.offset(cross - child.length(cross_axis));
        let (x, y) = match axis {
            Axis::Vertical => (cross_offset, offset),
            Axis::Horizontal => (offset, cross_offset),
        };
        offset += child.length(axis) + gaps.get(index).copied().unwrap_or(0.0);
        placed.push((x, y, child));
    }
    let (width, height) = match axis {
        Axis::Vertical => (cross, offset),
        Axis::Horizontal => (offset, cross),
    };
    Layout {
        width,
        height,
        content: Content::Group(placed),
    }
}

#[derive(Clone, Copy)]
struct Placement {
    scroll: Option<usize>,
    scope: Option<usize>,
    safe_area: SafeArea,
    opacity: Option<usize>,
    inside_content_shape: bool,
}

impl Layout<'_> {
    fn length(&self, axis: Axis) -> f64 {
        match axis {
            Axis::Horizontal => self.width,
            Axis::Vertical => self.height,
        }
    }

    fn bounds(&self, left: f64, top: f64) -> Bounds {
        Bounds {
            left,
            top,
            right: left + self.width,
            bottom: top + self.height,
        }
    }

    fn hit_regions(&self, left: f64, top: f64, use_content: bool) -> Option<Vec<HitRegion>> {
        let mut regions = Vec::new();
        let explicit = self.collect_hit_regions(left, top, &mut regions);
        (explicit || use_content).then_some(regions)
    }

    // With an explicit shape, retain its position through layout wrappers. Other
    // children can still contribute their own hit regions to a composed label.
    fn collect_hit_regions(&self, left: f64, top: f64, regions: &mut Vec<HitRegion>) -> bool {
        match &self.content {
            Content::ContentShape { spec, child, .. } => {
                if !child.hit_testing_disabled() {
                    regions.push(HitRegion {
                        bounds: self.bounds(left, top),
                        shape: *spec,
                    });
                }
                true
            }
            Content::Group(children) => {
                let mut explicit = false;
                for (x, y, child) in children {
                    explicit |= child.collect_hit_regions(left + x, top + y, regions);
                }
                explicit
            }
            Content::Accessibility(_, _, child)
            | Content::AccessibilityHidden(child)
            | Content::Transition(_, _, child)
            | Content::ScrollTarget(_, child)
            | Content::AnimationScope(_, child)
            | Content::Opacity(_, _, child)
            | Content::PresentationAnchor(_, child)
            | Content::Surface { child, .. }
            | Content::Clip { child, .. }
            | Content::Gesture { child, .. } => child.collect_hit_regions(left, top, regions),
            Content::Button {
                child,
                inset,
                plain: true,
                ..
            } => child.collect_hit_regions(left + inset.0, top + inset.1, regions),
            Content::HitTestingDisabled(_) => true,
            Content::Leaf(node) if node.role == Role::Decoration && node.alpha == Some(0) => false,
            _ => {
                regions.push(HitRegion {
                    bounds: self.bounds(left, top),
                    shape: ShapeSpec::default(),
                });
                false
            }
        }
    }

    fn hit_testing_disabled(&self) -> bool {
        match &self.content {
            Content::HitTestingDisabled(_) => true,
            Content::ContentShape { child, .. }
            | Content::Accessibility(_, _, child)
            | Content::AccessibilityHidden(child)
            | Content::Transition(_, _, child)
            | Content::ScrollTarget(_, child)
            | Content::AnimationScope(_, child)
            | Content::Opacity(_, _, child)
            | Content::PresentationAnchor(_, child)
            | Content::Surface { child, .. }
            | Content::Clip { child, .. }
            | Content::Gesture { child, .. } => child.hit_testing_disabled(),
            Content::Group(children) if children.len() == 1 => children[0].2.hit_testing_disabled(),
            _ => false,
        }
    }

    fn place(
        self,
        left: f64,
        top: f64,
        scene: &mut Scene,
        placement: Placement,
    ) -> Result<(), String> {
        let scroll_index = placement.scroll;
        let safe_area = placement.safe_area;
        let bounds = self.bounds(left, top);
        let has_area = self.width > 0.0 && self.height > 0.0;
        match self.content {
            Content::Leaf(mut node) if has_area => {
                node.bounds = bounds;
                node.scroll_index = scroll_index;
                node.scope = placement.scope;
                node.opacity_group = placement.opacity;
                if let Some(label) = &mut node.label_bounds {
                    label.left += left;
                    label.right += left;
                    label.top += top;
                    label.bottom += top;
                }
                scene.nodes.push(*node);
            }
            Content::Surface {
                mut node,
                edges,
                child,
            } => {
                if has_area {
                    let (_, expansion) = safe_area.ignoring(bounds, &edges, true, true);
                    node.bounds = Bounds {
                        left: bounds.left - expansion.leading,
                        top: bounds.top - expansion.top,
                        right: bounds.right + expansion.trailing,
                        bottom: bounds.bottom + expansion.bottom,
                    };
                    node.scroll_index = scroll_index;
                    node.scope = placement.scope;
                    node.opacity_group = placement.opacity;
                    scene.nodes.push(*node);
                }
                child.place(left, top, scene, placement)?;
            }
            Content::Gesture { mut node, child } if has_area => {
                let id = node.id;
                let context_menu = node.context_menu;
                node.bounds = bounds;
                node.scroll_index = scroll_index;
                node.scope = placement.scope;
                node.hit_regions = child.hit_regions(left, top, placement.inside_content_shape);
                scene.nodes.push(*node);
                let first_child = scene.nodes.len();
                child.place(left, top, scene, placement)?;
                if context_menu {
                    let name = scene.nodes[first_child..].iter().find_map(|node| {
                        if node.is_accessibility_root() {
                            node.accessibility_label.as_ref().or(node.label.as_ref())
                        } else {
                            None
                        }
                    });
                    scene.nodes[first_child - 1].accessibility_label = name.cloned();
                }
                for node in &mut scene.nodes[first_child..] {
                    if let Some(gesture) = &mut node.gesture {
                        gesture.parent.get_or_insert(id);
                    } else {
                        node.gesture_parent.get_or_insert(id);
                    }
                }
            }
            Content::ContentShape { id, spec, child } => {
                // A shape outside a recognizer constrains its existing content.
                // It also supplies a replacement region to a recognizer applied later.
                begin_clip(scene, id, bounds, spec, placement, false, true);
                child.place(
                    left,
                    top,
                    scene,
                    Placement {
                        inside_content_shape: true,
                        ..placement
                    },
                )?;
                scene
                    .paint_events
                    .push((scene.nodes.len(), PaintEvent::EndClip { paint: false }));
            }
            Content::Clip {
                id,
                spec,
                affects_hit_testing,
                child,
            } if has_area => {
                begin_clip(
                    scene,
                    id,
                    bounds,
                    spec,
                    placement,
                    true,
                    affects_hit_testing,
                );
                child.place(left, top, scene, placement)?;
                scene
                    .paint_events
                    .push((scene.nodes.len(), PaintEvent::EndClip { paint: true }));
            }
            Content::Transition(id, spec, child) => {
                let nodes = scene.nodes.len();
                let events = scene.paint_events.len();
                let index = scene.transitions.len();
                scene
                    .transitions
                    .push(TransitionGroup::new(id, spec, bounds, placement.scope));
                scene
                    .paint_events
                    .push((nodes, PaintEvent::BeginGroup(PaintGroup::Transition(index))));
                child.place(left, top, scene, placement)?;
                let group = &mut scene.transitions[index];
                group.nodes = nodes..scene.nodes.len();
                group.events = events + 1..scene.paint_events.len();
                scene
                    .paint_events
                    .push((scene.nodes.len(), PaintEvent::EndGroup));
            }
            Content::Opacity(id, value, child) => {
                let index = scene.opacities.len();
                scene.opacities.push(OpacityGroup {
                    id,
                    value,
                    scope: placement.scope,
                    parent: placement.opacity,
                });
                let first_node = scene.nodes.len();
                let first_scroll = scene.scroll_viewports.len();
                scene.paint_events.push((
                    first_node,
                    PaintEvent::BeginGroup(PaintGroup::Opacity(index)),
                ));
                child.place(
                    left,
                    top,
                    scene,
                    Placement {
                        opacity: Some(index),
                        ..placement
                    },
                )?;
                if value == 0.0 {
                    for node in &mut scene.nodes[first_node..] {
                        node.hit_testing_disabled = true;
                    }
                    for viewport in &mut scene.scroll_viewports[first_scroll..] {
                        viewport.hit_testing_disabled = true;
                    }
                }
                scene
                    .paint_events
                    .push((scene.nodes.len(), PaintEvent::EndGroup));
            }
            Content::AnimationScope(mut scope, child) => {
                scope.parent = placement.scope;
                let index = scene.animation_scopes.len();
                scene.animation_scopes.push(scope);
                child.place(
                    left,
                    top,
                    scene,
                    Placement {
                        scope: Some(index),
                        ..placement
                    },
                )?;
            }
            Content::UiView { proposal, child } => {
                place_hosted_view(scene, scroll_index, proposal.id, bounds, None);
                scene.ui_view_proposals.push(proposal);
                if has_area {
                    child.place(left, top, scene, placement)?;
                }
            }
            Content::ScrollTarget(id, child) => {
                if let Some(index) = scroll_index
                    && let Some(host) = scene.scroll_viewports[index].hosted_layout
                {
                    let viewport = scene.scroll_viewports[index].bounds;
                    let bounds = bounds.translated(ScrollOffset {
                        x: -viewport.left,
                        y: -viewport.top,
                    });
                    scene.hosted_views[host]
                        .scroll_targets
                        .push(ScrollTargetLayout { id, bounds });
                }
                child.place(left, top, scene, placement)?;
            }
            Content::IgnoresSafeArea {
                container,
                keyboard,
                edges,
                element,
                proposal,
                child,
            } => {
                let (child_area, expansion) =
                    safe_area.ignoring(bounds, &edges, container, keyboard);
                // Edge contact is known only after placement. A larger child
                // proposal leaves the wrapper's reported size intact.
                let child = if expansion.horizontal() > 0.0 || expansion.vertical() > 0.0 {
                    element
                        .measure(proposal.inset(-expansion.horizontal(), -expansion.vertical()))?
                } else {
                    *child
                };
                child.place(
                    left - expansion.leading,
                    top - expansion.top,
                    scene,
                    Placement {
                        safe_area: child_area,
                        ..placement
                    },
                )?;
            }
            Content::SafeAreaInset {
                edge,
                reserved,
                content,
                inset,
            } => {
                let (x, y, child) = content;
                child.place(
                    left + x,
                    top + y,
                    scene,
                    Placement {
                        safe_area: safe_area.reserving(edge, bounds, reserved),
                        ..placement
                    },
                )?;
                let (x, y, inset) = inset;
                inset.place(left + x, top + y, scene, placement)?;
            }
            Content::GeometryReader { id, children } => {
                scene.geometry_readers.push(PlacedGeometry {
                    id,
                    x: left,
                    y: top,
                    width: self.width,
                    height: self.height,
                    safe_area_insets: safe_area.insets(bounds),
                    scroll_index,
                });
                for child in children {
                    child.place(left, top, scene, placement)?;
                }
            }
            Content::PresentationAnchor(id, child) => {
                scene.geometry_readers.push(PlacedGeometry {
                    id,
                    x: left,
                    y: top,
                    width: self.width,
                    height: self.height,
                    safe_area_insets: safe_area.insets(bounds),
                    scroll_index,
                });
                child.place(left, top, scene, placement)?;
            }
            Content::Accessibility(id, modifier, child) => {
                let start = scene.nodes.len();
                child.place(left, top, scene, placement)?;
                let descendants = &scene.nodes[start..];
                let mut roots = descendants
                    .iter()
                    .enumerate()
                    .filter(|(_, node)| node.is_accessibility_root());
                let first = roots.next();
                let single = first.filter(|_| roots.next().is_none());
                if let AccessibilityModifier::Children { behavior } = modifier {
                    if let Some(id) = id.filter(|_| has_area) {
                        if single.is_some_and(|(_, node)| behavior.reuses(node)) {
                            return Ok(());
                        }
                        let mut group = accessibility_element(id, bounds, placement);
                        group.accessibility_group = Some(behavior);
                        behavior.apply_to_children(&mut group, &mut scene.nodes[start..]);
                        scene.nodes.push(group);
                    }
                } else if let Some((index, _)) = single {
                    modifier.apply(&mut scene.nodes[start + index]);
                } else if let Some(id) = id.filter(|_| {
                    has_area
                        && first.is_none()
                        && modifier.creates_element()
                        && descendants.iter().any(|node| !node.accessibility_hidden)
                }) {
                    // A drawn view can have accessibility metadata without an element of its own.
                    let mut node = accessibility_element(id, bounds, placement);
                    modifier.apply(&mut node);
                    scene.nodes.push(node);
                }
            }
            Content::AccessibilityHidden(child) => {
                let start = scene.nodes.len();
                child.place(left, top, scene, placement)?;
                for node in &mut scene.nodes[start..] {
                    node.accessibility_hidden = true;
                }
            }
            Content::Progress { mut node, child } if has_area => {
                node.bounds = bounds;
                node.scroll_index = scroll_index;
                node.scope = placement.scope;
                node.opacity_group = placement.opacity;
                node.hit_testing_disabled = true;
                let index = scene.nodes.len();
                scene.nodes.push(*node);
                child.place(left, top, scene, placement)?;
                let (progress, children) = scene.nodes[index..].split_at_mut(1);
                let labels: Vec<_> = children
                    .iter_mut()
                    .filter(|child| child.role == Role::Text)
                    .filter_map(Node::merge_accessible_label)
                    .collect();
                progress[0].label = Some(if labels.is_empty() {
                    if progress[0].progress_fraction.is_some() {
                        "Progress"
                    } else {
                        "Loading"
                    }
                    .into()
                } else {
                    labels.join(" ")
                });
            }
            Content::HitTestingDisabled(child) => {
                let start = scene.nodes.len();
                let first_viewport = scene.scroll_viewports.len();
                child.place(left, top, scene, placement)?;
                for node in &mut scene.nodes[start..] {
                    node.hit_testing_disabled = true;
                }
                for viewport in &mut scene.scroll_viewports[first_viewport..] {
                    viewport.hit_testing_disabled = true;
                }
            }
            Content::Scroll {
                id,
                axis,
                position,
                hosted,
                list_gestures,
                scroll_enabled,
                request,
                child,
            } => {
                let hosted_id = id.filter(|_| hosted);
                let content_width = if axis.horizontal() {
                    child.width
                } else {
                    self.width
                };
                let content_height = if axis.vertical() {
                    child.height
                } else {
                    self.height
                };
                let hosted_layout = hosted_id.map(|id| {
                    let index = place_hosted_view(
                        scene,
                        scroll_index,
                        id,
                        bounds,
                        Some([content_width, content_height]),
                    );
                    scene.hosted_views[index].scroll_request = request;
                    index
                });
                if !has_area {
                    return Ok(());
                }
                let index = scene.scroll_viewports.len();
                let id = id.map_or_else(|| (1u64 << 32) + index as u64, u64::from);
                let mut viewport = ScrollViewport {
                    id,
                    parent: scroll_index,
                    bounds,
                    axis,
                    content_width: self.width.max(content_width),
                    content_height: self.height.max(content_height),
                    scroll_enabled,
                    list_gestures,
                    hosted_layout,
                    hit_testing_disabled: false,
                    position,
                    offset: Default::default(),
                };
                if let Some(position) = position {
                    viewport.offset = viewport.clamp_offset(ScrollOffset {
                        x: position.x,
                        y: position.y,
                    });
                }
                scene.scroll_viewports.push(viewport);
                begin_clip(
                    scene,
                    None,
                    bounds,
                    ShapeSpec::default(),
                    placement,
                    true,
                    true,
                );
                let x = if axis.horizontal() {
                    0.0
                } else {
                    (self.width - child.width) / 2.0
                };
                let y = if axis.vertical() {
                    0.0
                } else {
                    (self.height - child.height) / 2.0
                };
                child.place(
                    left + x,
                    top + y,
                    scene,
                    Placement {
                        scroll: Some(index),
                        ..placement
                    },
                )?;
                scene
                    .paint_events
                    .push((scene.nodes.len(), PaintEvent::EndClip { paint: true }));
            }
            Content::Button {
                mut node,
                child,
                inset,
                plain,
            } if has_area => {
                node.bounds = bounds;
                node.scroll_index = scroll_index;
                node.scope = placement.scope;
                node.opacity_group = placement.opacity;
                if plain {
                    node.hit_regions = child.hit_regions(
                        left + inset.0,
                        top + inset.1,
                        placement.inside_content_shape,
                    );
                }
                let button_index = scene.nodes.len();
                scene.nodes.push(*node);
                child.place(left + inset.0, top + inset.1, scene, placement)?;
                let (button, label) = scene.nodes[button_index..].split_at_mut(1);
                let mut text = Vec::new();
                for node in label {
                    match (node.role, node.accessibility_only) {
                        (Role::Text | Role::Image | Role::Progress, _)
                        | (Role::Decoration, true) => {
                            text.extend(node.merge_accessible_label());
                        }
                        (Role::Decoration, false) => {}
                        _ => {
                            return Err(
                                "A SwiftUI Button label cannot contain another control.".into()
                            );
                        }
                    }
                }
                button[0].label = Some(text.join(" "));
            }
            Content::Group(children) => {
                for (x, y, child) in children {
                    child.place(left + x, top + y, scene, placement)?;
                }
            }
            _ => {}
        }
        Ok(())
    }
}

fn accessibility_element(id: u32, bounds: Bounds, placement: Placement) -> Node {
    let mut node = decoration(id, [0, 0, 0, 0]);
    node.accessibility_only = true;
    node.bounds = bounds;
    node.scroll_index = placement.scroll;
    node.scope = placement.scope;
    node
}

impl AccessibilityGrouping {
    fn reuses(self, node: &Node) -> bool {
        match self {
            Self::Combine => node.accessibility_group != Some(Self::Contain),
            Self::Contain => node.accessibility_group == Some(Self::Contain),
            Self::Ignore => false,
        }
    }

    fn apply_to_children(self, group: &mut Node, descendants: &mut [Node]) {
        if self == Self::Contain {
            for node in descendants
                .iter_mut()
                .filter(|node| node.is_accessibility_root())
            {
                node.accessibility_parent = Some(group.id);
            }
            return;
        }

        if self == Self::Combine {
            let mut labels = Vec::new();
            let mut traits = AccessibilityTraits(0);
            let mut controls = Vec::new();
            for child in descendants.iter().filter(|node| {
                node.is_accessibility_element()
                    && !node.accessibility_hidden
                    && !node.accessibility_suppressed
            }) {
                if let Some(label) = child
                    .accessibility_label
                    .as_deref()
                    .or(child.label.as_deref())
                    .filter(|label| !label.is_empty())
                {
                    labels.push(label);
                }
                traits.merge_for_group(
                    child
                        .accessibility_traits
                        .unwrap_or_else(|| AccessibilityTraits::for_role(child.role)),
                );
                if child.accessibility_action.is_some()
                    || matches!(child.role, Role::Button | Role::Toggle | Role::TextField)
                {
                    controls.push(child);
                }
            }
            if !labels.is_empty() {
                group.accessibility_label = Some(labels.join(", "));
            }
            if let [control] = controls.as_slice()
                && let Some(action) = control
                    .accessibility_action
                    .or_else(|| (control.role == Role::Button).then_some(control.id))
            {
                traits.0 |= AccessibilityTraits::BUTTON;
                group.accessibility_action = Some(action);
                group.enabled = control.enabled;
            }
            group.accessibility_traits = Some(traits);
        }

        for node in descendants {
            node.accessibility_suppressed = true;
        }
    }
}

fn place_hosted_view(
    scene: &mut Scene,
    mut scroll_index: Option<usize>,
    id: u32,
    bounds: Bounds,
    content_size: Option<[f64; 2]>,
) -> usize {
    let (mut parent, mut left, mut top) = (None, 0.0, 0.0);
    while let Some(index) = scroll_index {
        let viewport = &scene.scroll_viewports[index];
        if let Some(index) = viewport.hosted_layout {
            (parent, left, top) = (
                Some(scene.hosted_views[index].id),
                viewport.bounds.left,
                viewport.bounds.top,
            );
            break;
        }
        scroll_index = viewport.parent;
    }
    let index = scene.hosted_views.len();
    scene.hosted_views.push(HostedViewLayout {
        id,
        parent,
        x: bounds.left - left,
        y: bounds.top - top,
        width: bounds.right - bounds.left,
        height: bounds.bottom - bounds.top,
        content_size,
        scroll_request: None,
        scroll_targets: Vec::new(),
    });
    index
}

fn begin_clip(
    scene: &mut Scene,
    id: Option<u32>,
    bounds: Bounds,
    shape: ShapeSpec,
    placement: Placement,
    paint: bool,
    affects_hit_testing: bool,
) {
    scene.paint_events.push((
        scene.nodes.len(),
        PaintEvent::BeginClip {
            id,
            bounds,
            shape,
            scroll_index: placement.scroll,
            scope: placement.scope,
            translation: ScrollOffset::default(),
            paint,
            affects_hit_testing,
        },
    ));
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::raster::{ImageResource, Raster};

    #[test]
    fn aspect_ratio_reproposes_size_and_reports_the_child_response() {
        let images = ImageResources::new();
        let fonts = FontResources::default();
        let mut proposal = Proposal {
            width: None,
            height: None,
            stack_axis: None,
            images: &images,
            fonts: &fonts,
            foreground: None,
        };
        let measure = |ratio, content_mode, fixed: bool, proposal| {
            let child = Element::Frame {
                spec: FrameSpec {
                    horizontal: FrameDimension {
                        fixed: fixed.then_some(40.0),
                        ideal: Some(40.0),
                        minimum: None,
                        maximum: None,
                        unbounded: false,
                    },
                    vertical: FrameDimension {
                        fixed: fixed.then_some(20.0),
                        ideal: Some(20.0),
                        minimum: None,
                        maximum: None,
                        unbounded: false,
                    },
                    horizontal_alignment: Alignment::Center,
                    vertical_alignment: Alignment::Center,
                },
                child: Box::new(Element::Color {
                    id: 1,
                    rgba: [0; 4],
                }),
            };
            let aspect = Element::AspectRatio {
                ratio,
                content_mode,
                child: Box::new(child),
            };
            let layout = aspect.measure(proposal).unwrap();
            (layout.width, layout.height)
        };

        for mode in [ContentMode::Fit, ContentMode::Fill] {
            assert_eq!(measure(Some(3.0), mode, false, proposal), (40.0, 20.0));
            proposal.width = Some(100.0);
            assert_eq!(measure(None, mode, false, proposal), (100.0, 50.0));
            proposal.width = None;
            proposal.height = Some(80.0);
            assert_eq!(measure(Some(1.5), mode, false, proposal), (120.0, 80.0));
            proposal.height = None;
        }

        proposal.width = Some(100.0);
        proposal.height = Some(80.0);
        assert_eq!(
            measure(None, ContentMode::Fit, false, proposal),
            (100.0, 50.0)
        );
        assert_eq!(
            measure(None, ContentMode::Fill, false, proposal),
            (160.0, 80.0)
        );
        assert_eq!(
            measure(Some(1.0), ContentMode::Fill, true, proposal),
            (40.0, 20.0)
        );
    }

    #[test]
    fn aspect_ratio_infers_image_size_in_points_from_catalog_metadata() {
        let path = "Resources/Cover".to_owned();
        let images = ImageResources::from([(
            path.clone(),
            ImageResource::Raster(Raster {
                pixels: (120, 90),
                catalog_size: Some((40.0, 20.0)),
            }),
        )]);
        let fonts = FontResources::default();
        let proposal = Proposal {
            width: Some(120.0),
            height: Some(120.0),
            stack_axis: None,
            images: &images,
            fonts: &fonts,
            foreground: None,
        };
        let image = |resizable| Element::Image {
            id: 1,
            path: path.clone(),
            resizable,
            point_size: None,
            aspect_ratio: None,
            content_mode: None,
            template_foreground: None,
            accessibility_label: None,
        };
        let plain = image(false).measure(proposal).unwrap();
        assert_eq!((plain.width, plain.height), (40.0, 20.0));

        let fit = Element::AspectRatio {
            ratio: None,
            content_mode: ContentMode::Fit,
            child: Box::new(image(true)),
        }
        .measure(proposal)
        .unwrap();
        assert_eq!((fit.width, fit.height), (120.0, 60.0));
    }
}
