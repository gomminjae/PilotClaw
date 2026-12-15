use pilotclaw_layout::text::{ShapedLabel, shape_label};
use serde::{Deserialize, Serialize};
use std::{borrow::Cow, collections::HashSet};

#[cfg(target_arch = "wasm32")]
mod browser;
mod layout;

#[derive(Clone, Copy, Default, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Role {
    Text,
    Decoration,
    #[default]
    Button,
    Toggle,
    TextField,
}

#[derive(Default, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Scene {
    nodes: Vec<Node>,
    #[serde(skip)]
    scroll_limit: f64,
}

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Node {
    pub id: u32,
    pub bounds: Bounds,
    pub rgb: [u8; 3],
    pub alpha: Option<u8>,
    pub ink: Option<[u8; 3]>,
    pub label: Option<String>,
    #[serde(rename = "accessibilityLabel")]
    pub accessibility_label: Option<String>,
    #[serde(default)]
    pub role: Role,
    #[serde(default = "enabled_by_default")]
    pub enabled: bool,
    pub checked: Option<bool>,
    pub value: Option<String>,
    #[serde(skip)]
    shaped_label: ShapedLabel,
}

fn enabled_by_default() -> bool {
    true
}

#[derive(Default, Deserialize, Serialize)]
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
            node.shape_label();
        }
        Ok(scene)
    }

    pub fn from_tree(json: &str, width: u16, height: u16) -> Result<Self, String> {
        layout::layout(json, width, height)?.validate()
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
        Ok(self)
    }

    pub fn nodes(&self) -> &[Node] {
        &self.nodes
    }

    pub fn scroll_limit(&self) -> f64 {
        self.scroll_limit
    }

    pub fn hit_test(&self, x: f64, y: f64) -> Option<u32> {
        // The last painted node is on top.
        self.nodes
            .iter()
            .rev()
            .find(|node| {
                !matches!(node.role, Role::Text | Role::Decoration) && node.bounds.contains(x, y)
            })
            .and_then(|node| node.enabled.then_some(node.id))
    }
}

impl Node {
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
            role,
            enabled,
            rgb,
            alpha: None,
            ink: None,
            checked: None,
            value: None,
            bounds: Bounds::default(),
            shaped_label: ShapedLabel::default(),
        }
    }

    fn shape_label(&mut self) {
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
            Role::TextField => Cow::Borrowed(
                self.value
                    .as_deref()
                    .filter(|s| !s.is_empty())
                    .unwrap_or(label),
            ),
            _ => Cow::Borrowed(label),
        };
        self.shaped_label = shape_label(&display);
    }
}

impl Bounds {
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
    use pilotclaw_layout::{constraints, text::LabelFont};
    use serde_json::json;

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
        let scene = Scene::from_tree(tree, 200, 80).expect("the scroll view should lay out");
        assert_eq!(scene.scroll_limit(), 76.0);
        assert_eq!(scene.hit_test(8.0, 10.0), None);
        assert_eq!(scene.hit_test(8.0, 46.0), None);
        assert_eq!(scene.hit_test(8.0, 96.0), Some(3));
        assert_eq!(scene.hit_test(191.0, 139.0), Some(3));
        assert_eq!(scene.hit_test(192.0, 139.0), None);
        assert_eq!(scene.nodes()[2].value.as_deref(), Some("Seoul"));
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
