use serde::{Deserialize, Serialize};

use super::Axis;
use crate::Bounds;

#[derive(Clone, Copy, Default, Deserialize, Serialize)]
pub struct SafeAreaInsets {
    pub top: f64,
    pub leading: f64,
    pub bottom: f64,
    pub trailing: f64,
}

impl SafeAreaInsets {
    pub(super) fn horizontal(self) -> f64 {
        self.leading + self.trailing
    }

    pub(super) fn vertical(self) -> f64 {
        self.top + self.bottom
    }

    fn at(self, edge: Edge) -> f64 {
        match edge {
            Edge::Top => self.top,
            Edge::Leading => self.leading,
            Edge::Bottom => self.bottom,
            Edge::Trailing => self.trailing,
        }
    }

    fn from_edges(f: impl Fn(Edge) -> f64) -> Self {
        Self {
            top: f(Edge::Top),
            leading: f(Edge::Leading),
            bottom: f(Edge::Bottom),
            trailing: f(Edge::Trailing),
        }
    }
}

#[derive(Clone, Copy, Default, Deserialize)]
pub struct SafeAreaRegions {
    pub container: SafeAreaInsets,
    pub keyboard: SafeAreaInsets,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(super) enum Edge {
    Top,
    Leading,
    Bottom,
    Trailing,
}

impl Edge {
    pub(super) fn axis(self) -> Axis {
        match self {
            Self::Top | Self::Bottom => Axis::Vertical,
            Self::Leading | Self::Trailing => Axis::Horizontal,
        }
    }

    pub(super) fn is_start(self) -> bool {
        matches!(self, Self::Top | Self::Leading)
    }

    // All edges use coordinates that increase toward the center.
    fn coordinate(self, bounds: Bounds) -> f64 {
        match self {
            Self::Top => bounds.top,
            Self::Leading => bounds.left,
            Self::Bottom => -bounds.bottom,
            Self::Trailing => -bounds.right,
        }
    }
}

const EDGES: [Edge; 4] = [Edge::Top, Edge::Leading, Edge::Bottom, Edge::Trailing];

#[derive(Clone, Copy)]
struct Band {
    // A reservation within a local frame can start at that frame's edge.
    outer: f64,
    inner: f64,
}

impl Band {
    fn reaches(self, coordinate: f64) -> bool {
        coordinate <= self.inner + 1e-6
    }
}

#[derive(Clone, Copy)]
pub(super) struct SafeArea {
    container: [Band; 4],
    keyboard: [Band; 4],
}

impl SafeArea {
    pub(super) fn new(viewport: Bounds, regions: SafeAreaRegions) -> Result<Self, String> {
        for region in [regions.container, regions.keyboard] {
            if EDGES.iter().any(|edge| {
                let amount = region.at(*edge);
                !amount.is_finite() || amount < 0.0
            }) {
                return Err("Safe area insets must be finite and nonnegative.".into());
            }
        }
        let bands = |insets: SafeAreaInsets| {
            EDGES.map(|edge| {
                let outer = edge.coordinate(viewport);
                Band {
                    outer,
                    inner: outer + insets.at(edge),
                }
            })
        };
        let area = Self {
            container: bands(regions.container),
            keyboard: bands(regions.keyboard),
        };
        let insets = area.viewport_insets();
        if insets.horizontal() > viewport.right - viewport.left
            || insets.vertical() > viewport.bottom - viewport.top
        {
            return Err("Safe area insets exceed the viewport.".into());
        }
        Ok(area)
    }

    fn band(self, edge: Edge) -> Band {
        // Both regions describe occlusion of the same viewport edge.
        let container = self.container[edge as usize];
        let keyboard = self.keyboard[edge as usize];
        if keyboard.inner > container.inner {
            keyboard
        } else {
            container
        }
    }

    pub(super) fn viewport_insets(self) -> SafeAreaInsets {
        SafeAreaInsets::from_edges(|edge| {
            let band = self.band(edge);
            band.inner - band.outer
        })
    }

    pub(super) fn insets(self, bounds: Bounds) -> SafeAreaInsets {
        SafeAreaInsets::from_edges(|edge| {
            let band = self.band(edge);
            let coordinate = edge.coordinate(bounds);
            if band.reaches(coordinate) {
                (coordinate - band.outer).clamp(0.0, band.inner - band.outer)
            } else {
                0.0
            }
        })
    }

    pub(super) fn ignoring(
        self,
        bounds: Bounds,
        edges: &[Edge],
        container: bool,
        keyboard: bool,
    ) -> (Self, SafeAreaInsets) {
        let mut area = self;
        for &edge in edges {
            let band = self.band(edge);
            if !band.reaches(edge.coordinate(bounds)) {
                continue;
            }
            let index = edge as usize;
            let clear = |band: &mut Band| band.inner = band.outer;
            if container {
                clear(&mut area.container[index]);
            }
            if keyboard {
                clear(&mut area.keyboard[index]);
            }
        }
        let expansion = SafeAreaInsets::from_edges(|edge| {
            let old = self.band(edge);
            let new = area.band(edge);
            if new.inner < old.inner {
                (edge.coordinate(bounds) - new.inner.max(old.outer)).max(0.0)
            } else {
                0.0
            }
        });
        (area, expansion)
    }

    pub(super) fn reserving(mut self, edge: Edge, bounds: Bounds, amount: f64) -> Self {
        let side = edge.coordinate(bounds);
        let band = self.band(edge);
        let outer = if band.reaches(side) { band.outer } else { side };
        self.container[edge as usize] = Band {
            outer,
            inner: (side + amount).max(outer),
        };
        self
    }
}

#[cfg(test)]
mod tests {
    use pilotclaw_layout::text::FontResources;
    use serde_json::{Value, json};

    use crate::{SafeAreaRegions, Scene, raster::ImageResources};

    fn geometry(child: Value, keyboard_bottom: f64) -> Vec<Value> {
        let tree = json!({ "safeAreaRoot": { "child": child } });
        let regions: SafeAreaRegions = serde_json::from_value(json!({
            "container": {"top": 73.0, "leading": 17.0, "bottom": 53.0, "trailing": 23.0},
            "keyboard": {"top": 0.0, "leading": 0.0, "bottom": keyboard_bottom, "trailing": 0.0}
        }))
        .unwrap();
        let scene = Scene::from_tree_with_safe_area(
            &tree.to_string(),
            402,
            874,
            &ImageResources::new(),
            &FontResources::default(),
            regions,
        )
        .unwrap();
        let feedback: Value = serde_json::from_str(&scene.layout_feedback_json().unwrap()).unwrap();
        feedback["geometry"].as_array().unwrap().clone()
    }

    fn reader(id: u32) -> Value {
        json!({ "geometryReader": { "id": id, "children": [] } })
    }

    fn ignore(container: bool, keyboard: bool, edges: &[&str], child: Value) -> Value {
        json!({ "ignoresSafeArea": { "container": container, "keyboard": keyboard,
            "edges": edges, "child": child } })
    }

    fn frame(width: Value, height: Value, alignment: &str, child: Value) -> Value {
        json!({ "frame": { "spec": {
            "horizontal": width, "vertical": height,
            "horizontalAlignment": alignment, "verticalAlignment": alignment
        }, "child": child } })
    }

    fn assert_frame(value: &Value, [x, y, width, height]: [f64; 4]) {
        assert_eq!(
            [
                value["x"].as_f64(),
                value["y"].as_f64(),
                value["width"].as_f64(),
                value["height"].as_f64()
            ],
            [Some(x), Some(y), Some(width), Some(height)],
        );
    }

    #[test]
    fn ignore_uses_placed_edges_and_expands_the_offer_inside_a_fixed_frame() {
        let child = frame(
            json!({}),
            json!({"fixed": 50}),
            "center",
            ignore(
                true,
                true,
                &["top", "leading", "bottom", "trailing"],
                reader(1),
            ),
        );
        let placement = |alignment| {
            frame(
                json!({"unbounded": true}),
                json!({"unbounded": true}),
                alignment,
                child.clone(),
            )
        };
        assert_frame(
            &geometry(placement("start"), 0.0)[0],
            [0.0, 0.0, 402.0, 123.0],
        );
        assert_frame(
            &geometry(placement("center"), 0.0)[0],
            [0.0, 422.0, 402.0, 50.0],
        );

        let small = ignore(
            true,
            true,
            &["top", "leading"],
            frame(
                json!({"fixed": 100}),
                json!({"fixed": 50}),
                "center",
                reader(1),
            ),
        );
        assert_frame(&geometry(small, 0.0)[0], [148.0, 422.0, 100.0, 50.0]);
    }

    #[test]
    fn region_selection_uses_overlapping_host_bands_and_never_supplies_a_keyboard() {
        let only_bottom = &["bottom"];
        let keyboard = || ignore(false, true, only_bottom, reader(1));
        assert_frame(&geometry(keyboard(), 0.0)[0], [17.0, 73.0, 362.0, 748.0]);
        assert_frame(&geometry(keyboard(), 300.0)[0], [17.0, 73.0, 362.0, 748.0]);
        let container = ignore(true, false, only_bottom, reader(1));
        assert_frame(&geometry(container, 300.0)[0], [17.0, 73.0, 362.0, 501.0]);
        let all = ignore(true, true, only_bottom, reader(1));
        assert_frame(&geometry(all, 300.0)[0], [17.0, 73.0, 362.0, 801.0]);
    }

    #[test]
    fn successive_insets_reserve_space_and_report_descendant_insets() {
        let inset = |child, id, width, height, alignment, spacing| {
            json!({
                "safeAreaInset": { "edge": "bottom", "alignment": alignment, "spacing": spacing,
                    "child": child,
                    "inset": frame(json!({"fixed": width}), json!({"fixed": height}), "center", reader(id))
                }
            })
        };
        let tree = inset(
            inset(reader(1), 2, 90, 30, "end", 7),
            3,
            110,
            20,
            "start",
            3,
        );
        let placed = geometry(tree, 0.0);
        assert_frame(&placed[0], [17.0, 73.0, 362.0, 688.0]);
        assert_eq!(
            placed[0]["safeAreaInsets"],
            json!({
                "top": 73.0, "leading": 17.0, "bottom": 113.0, "trailing": 23.0
            })
        );
        assert_frame(&placed[1], [289.0, 768.0, 90.0, 30.0]);
        assert_frame(&placed[2], [17.0, 801.0, 110.0, 20.0]);

        let child = ignore(true, false, &["bottom"], reader(1));
        let placed = geometry(inset(child, 2, 90, 30, "end", 7), 0.0);
        assert_frame(&placed[0], [17.0, 73.0, 362.0, 801.0]);
        assert_eq!(placed[0]["safeAreaInsets"]["bottom"], 0.0);
        assert_frame(&placed[1], [289.0, 791.0, 90.0, 30.0]);
    }
}
