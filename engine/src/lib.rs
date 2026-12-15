use pilotclaw_layout::LABEL_FONT;
#[cfg(target_arch = "wasm32")]
use pilotclaw_layout::LABEL_SIZE;
use serde::{Deserialize, Serialize};
use std::collections::HashSet;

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
}

fn enabled_by_default() -> bool {
    true
}

#[derive(Deserialize, Serialize)]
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
        scene.validate()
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
