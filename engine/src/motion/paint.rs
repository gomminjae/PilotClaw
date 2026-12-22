use std::collections::HashMap;

use color::{AlphaColor, Oklab, PremulColor, Srgb};

use crate::{PaintShape, Scene};

use super::{Part, ScopeAnimations, Track};

pub(crate) type FillColor = PremulColor<Oklab>;

fn fill_color(rgba: [u8; 4]) -> FillColor {
    AlphaColor::<Srgb>::new(rgba.map(|value| f32::from(value) / 255.0))
        .convert::<Oklab>()
        .premultiply()
}

impl Track<FillColor> {
    fn sample_fill(self, timestamp: f64) -> (FillColor, bool) {
        let (progress, finished) = self.animation.progress(self.start, timestamp);
        (self.from.lerp_rect(self.target, progress as f32), finished)
    }
}

pub(crate) struct OpacityGroup {
    pub(crate) id: u32,
    pub(crate) value: f64,
    pub(crate) scope: Option<usize>,
    #[cfg_attr(not(target_arch = "wasm32"), allow(dead_code))]
    pub(crate) parent: Option<usize>,
}

impl Track<f64> {
    fn sample_opacity(self, timestamp: f64) -> (f64, bool) {
        let (blend, finished) = self.animation.blend(self.start, timestamp);
        (blend(self.from, self.target), finished)
    }
}

#[derive(Default)]
pub(super) struct PaintMotion {
    fills: HashMap<Part, Track<FillColor>>,
    opacities: HashMap<u32, Track<f64>>,
}

impl PaintMotion {
    pub(super) fn is_active(&self) -> bool {
        !self.fills.is_empty() || !self.opacities.is_empty()
    }

    pub(super) fn update(
        &self,
        previous: &mut Scene,
        next: &mut Scene,
        scopes: &ScopeAnimations,
        timestamp: f64,
    ) -> Self {
        let previous_opacity: HashMap<_, _> = previous
            .opacities
            .iter()
            .map(|group| (group.id, group.value))
            .collect();
        let mut opacities = HashMap::new();
        for group in &mut next.opacities {
            if let Some(track) = Track::resolve(
                self.opacities
                    .get(&group.id)
                    .filter(|_| !scopes.suppresses(group.scope)),
                previous_opacity.get(&group.id).copied(),
                group.value,
                scopes.for_scope(group.scope),
                timestamp,
            ) {
                let (value, finished) = track.sample_opacity(timestamp);
                group.value = value;
                if !finished {
                    opacities.insert(group.id, track);
                }
            }
        }

        let previous: HashMap<_, _> = fill_nodes(previous)
            .map(|(part, shape, rgba, _)| {
                (
                    part,
                    shape.animated_fill.unwrap_or_else(|| fill_color(rgba)),
                )
            })
            .collect();

        let mut fills = HashMap::new();
        for (part, shape, rgba, scope) in fill_nodes(next) {
            let track = Track::resolve(
                self.fills.get(&part).filter(|_| !scopes.suppresses(scope)),
                previous.get(&part).copied(),
                fill_color(rgba),
                scopes.for_scope(scope),
                timestamp,
            );
            if let Some(track) = track {
                let (current, finished) = track.sample_fill(timestamp);
                if !finished {
                    shape.animated_fill = Some(current);
                    fills.insert(part, track);
                }
            }
        }
        Self { fills, opacities }
    }

    pub(super) fn advance(&mut self, scene: &mut Scene, timestamp: f64) {
        if !self.opacities.is_empty() {
            for group in &mut scene.opacities {
                if let Some(track) = self.opacities.get(&group.id) {
                    let (value, finished) = track.sample_opacity(timestamp);
                    group.value = value;
                    if finished {
                        self.opacities.remove(&group.id);
                    }
                }
            }
        }
        if self.fills.is_empty() {
            return;
        }
        for (part, shape, _, _) in fill_nodes(scene) {
            if let Some(track) = self.fills.get(&part) {
                let (current, finished) = track.sample_fill(timestamp);
                // Draw the original sRGB color at rest to preserve exact endpoints.
                shape.animated_fill = (!finished).then_some(current);
                if finished {
                    self.fills.remove(&part);
                }
            }
        }
    }
}

fn fill_nodes(
    scene: &mut Scene,
) -> impl Iterator<Item = (Part, &mut PaintShape, [u8; 4], Option<usize>)> {
    let viewports = &scene.scroll_viewports;
    scene.nodes.iter_mut().filter_map(|node| {
        let rgba = node.rgba();
        let scroll = node.scroll_index.map(|index| viewports[index].id);
        let shape = node.shape.as_mut().filter(|shape| shape.animatable_fill)?;
        Some((Part::Node(node.id, scroll), shape, rgba, node.scope))
    })
}

#[cfg(test)]
mod tests {
    use serde_json::json;

    use super::*;
    use crate::motion::{AnimationSpec, Curve, SceneMotion};

    #[test]
    fn a_retained_fill_uses_the_resolved_scope_and_retargets_from_its_sample() {
        let scene = |rgba, revision, animation| {
            Scene::from_tree(
                &json!({"animationScope": {
                    "id": 5, "revision": revision, "animation": animation,
                    "child": {"shape": {
                        "id": 9, "spec": {"radius": 0, "continuous": false, "isCircle": true},
                        "rgba": rgba
                    }}
                }})
                .to_string(),
                40,
                40,
            )
            .unwrap()
        };
        let linear = json!({"curve": "linear", "duration": 1});
        let mut red = scene([255, 0, 0, 255], 0, linear.clone());
        let mut blue = scene([0, 0, 255, 255], 1, linear.clone());
        let bounds = red.nodes[0].bounds;
        let mut motion = SceneMotion::default().update(&mut red, &mut blue, None, 0.0);
        motion.advance(&mut blue, 500.0);
        let midpoint = blue.nodes[0].shape.as_ref().unwrap().animated_fill.unwrap();
        let rgb = midpoint.un_premultiply().convert::<Srgb>().to_rgba8();
        assert_eq!([rgb.r, rgb.g, rgb.b, rgb.a], [140, 83, 162, 255]);
        assert!(blue.nodes[0].bounds == bounds);

        let mut unchanged = scene([0, 0, 255, 255], 1, linear.clone());
        let motion = motion.update(&mut blue, &mut unchanged, None, 500.0);
        assert_eq!(
            unchanged.nodes[0].shape.as_ref().unwrap().animated_fill,
            Some(midpoint)
        );

        let mut green = scene([0, 255, 0, 128], 2, linear);
        let mut motion = motion.update(&mut unchanged, &mut green, None, 500.0);
        assert_eq!(
            green.nodes[0].shape.as_ref().unwrap().animated_fill,
            Some(midpoint)
        );
        motion.advance(&mut green, 1000.0);
        let alpha = green.nodes[0]
            .shape
            .as_ref()
            .unwrap()
            .animated_fill
            .unwrap()
            .components[3];
        assert!((alpha - (1.0 + 128.0 / 255.0) / 2.0).abs() < 0.000_01);
        motion.advance(&mut green, 1500.0);
        assert_eq!(green.nodes[0].shape.as_ref().unwrap().animated_fill, None);
        assert_eq!(green.nodes[0].rgba(), [0, 255, 0, 128]);
        assert!(!motion.is_active());

        let mut clear = scene([255, 0, 0, 0], 3, json!(null));
        let global = Some(AnimationSpec {
            curve: Curve::Linear,
            duration: 1.0,
        });
        let motion = motion.update(&mut green, &mut clear, global, 1600.0);
        assert!(!motion.is_active());
        assert_eq!(clear.nodes[0].rgba(), [255, 0, 0, 0]);
    }
}
