use std::collections::HashMap;

use serde::Deserialize;

use crate::{Bounds, ClipEvent, Scene};

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "camelCase")]
enum Curve {
    Linear,
    EaseIn,
    EaseOut,
    EaseInOut,
}

impl Curve {
    fn value(self, time: f64) -> f64 {
        let (x1, x2) = match self {
            Self::Linear => return time,
            Self::EaseIn => (0.42, 1.0),
            Self::EaseOut => (0.0, 0.58),
            Self::EaseInOut => (0.42, 0.58),
        };
        if time == 0.0 || time == 1.0 {
            return time;
        }

        // The Bézier's x coordinate is time. Solve it before sampling y.
        let (mut low, mut high) = (0.0, 1.0);
        for _ in 0..20 {
            let t: f64 = (low + high) / 2.0;
            let remaining = 1.0 - t;
            let x = 3.0 * remaining * t * (remaining * x1 + t * x2) + t.powi(3);
            if x < time {
                low = t;
            } else {
                high = t;
            }
        }
        let t = (low + high) / 2.0;
        t * t * (3.0 - 2.0 * t)
    }
}

#[derive(Clone, Copy, Deserialize)]
pub(super) struct AnimationSpec {
    curve: Curve,
    duration: f64,
}

#[derive(Hash, PartialEq, Eq)]
enum Part {
    Node(u32, Option<u64>),
    Label(u32, Option<u64>),
    Clip(u32, Option<u64>),
}

#[derive(Clone, Copy)]
struct Track {
    from: Bounds,
    target: Bounds,
    animation: AnimationSpec,
    start: f64,
}

impl Track {
    fn sample(self, timestamp: f64) -> (Bounds, bool) {
        let time = ((timestamp - self.start) / 1000.0 / self.animation.duration).clamp(0.0, 1.0);
        let weight = self.animation.curve.value(time);
        let blend = |from, target| (1.0 - weight) * from + weight * target;
        let bounds = Bounds {
            left: blend(self.from.left, self.target.left),
            top: blend(self.from.top, self.target.top),
            right: blend(self.from.right, self.target.right),
            bottom: blend(self.from.bottom, self.target.bottom),
        };
        (bounds, time == 1.0)
    }
}

#[derive(Default)]
pub(super) struct SceneMotion {
    tracks: HashMap<Part, Track>,
}

impl SceneMotion {
    pub(super) fn is_active(&self) -> bool {
        !self.tracks.is_empty()
    }

    pub(super) fn update(
        &self,
        previous: &mut Scene,
        next: &mut Scene,
        animation: Option<AnimationSpec>,
        timestamp: f64,
    ) -> Self {
        let animation = animation.filter(|spec| spec.duration.is_finite() && spec.duration > 0.0);
        if animation.is_none() && !self.is_active() {
            return Self::default();
        }
        let previous: HashMap<_, _> = parts(previous)
            .map(|(part, bounds)| (part, *bounds))
            .collect();
        let mut tracks = HashMap::new();
        for (part, bounds) in parts(next) {
            let target = *bounds;
            let track = self
                .tracks
                .get(&part)
                .filter(|track| track.target == target)
                .copied()
                .or_else(|| {
                    let animation = animation?;
                    let from = *previous.get(&part)?;
                    (from != target).then_some(Track {
                        from,
                        target,
                        animation,
                        start: timestamp,
                    })
                });
            if let Some(track) = track {
                let (current, finished) = track.sample(timestamp);
                *bounds = current;
                if !finished {
                    tracks.insert(part, track);
                }
            }
        }
        Self { tracks }
    }

    pub(super) fn advance(&mut self, scene: &mut Scene, timestamp: f64) {
        for (part, bounds) in parts(scene) {
            if let Some(track) = self.tracks.get(&part) {
                let (current, finished) = track.sample(timestamp);
                *bounds = current;
                if finished {
                    self.tracks.remove(&part);
                }
            }
        }
    }
}

fn parts(scene: &mut Scene) -> impl Iterator<Item = (Part, &mut Bounds)> {
    let viewports = &scene.scroll_viewports;
    let scroll_id = move |index: Option<usize>| index.map(|index| viewports[index].id);
    let nodes = scene.nodes.iter_mut().flat_map(move |node| {
        let id = node.id;
        let scroll = scroll_id(node.scroll_index);
        let bounds = std::iter::once((Part::Node(id, scroll), &mut node.bounds));
        bounds.chain(
            node.label_bounds
                .as_mut()
                .map(|label| (Part::Label(id, scroll), label)),
        )
    });
    let clips = scene.clip_events.iter_mut().filter_map(move |(_, event)| {
        if let ClipEvent::Begin {
            id: Some(id),
            bounds,
            scroll_index,
            ..
        } = event
        {
            Some((Part::Clip(*id, scroll_id(*scroll_index)), bounds))
        } else {
            None
        }
    });
    nodes.chain(clips)
}

#[cfg(test)]
mod tests {
    use serde_json::json;

    use super::*;

    #[test]
    fn timing_curves_match_swiftui_unit_curve_samples() {
        for (curve, expected) in [
            (Curve::Linear, [0.25, 0.5, 0.75]),
            (Curve::EaseIn, [0.09346485, 0.31535721, 0.62186146]),
            (Curve::EaseOut, [0.37813854, 0.68464279, 0.90653515]),
            (Curve::EaseInOut, [0.12916183, 0.5, 0.87083817]),
        ] {
            assert_eq!(curve.value(0.0), 0.0);
            for (time, sample) in [0.25, 0.5, 0.75].into_iter().zip(expected) {
                assert!((curve.value(time) - sample).abs() < 0.00002);
            }
            assert_eq!(curve.value(1.0), 1.0);
        }
    }

    #[test]
    fn moving_clip_and_hit_target_continue_through_an_update_and_reverse_from_the_rendered_position()
     {
        let scene = |x, label| {
            Scene::from_tree(
                &json!({"offset": {"x": x, "y": 0, "child": {
                    "clip": {"id": 7, "spec": {"radius": 0, "continuous": false}, "child": {
                        "button": {"id": 8, "label": label, "enabled": true, "labelFrame": {
                            "horizontal": {"fixed": 44}, "vertical": {"fixed": 44},
                            "horizontalAlignment": "center", "verticalAlignment": "center"
                        }}
                    }}
                }}})
                .to_string(),
                320,
                420,
            )
            .unwrap()
        };
        let mut original = scene(-60, "Before");
        let mut next = scene(60, "Before");
        let left = original.nodes[0].bounds.left;
        let animation = Some(AnimationSpec {
            curve: Curve::Linear,
            duration: 1.0,
        });
        let mut motion = SceneMotion::default().update(&mut original, &mut next, animation, 10.0);
        motion.advance(&mut next, 510.0);
        assert_eq!(next.nodes[0].bounds.left, left + 60.0);
        assert_eq!(next.hit_test(left + 70.0, 210.0), Some(8));
        assert_eq!(next.hit_test(left + 10.0, 210.0), None);
        for (part, bounds) in parts(&mut next) {
            if part == Part::Clip(7, None) {
                assert_eq!(bounds.left, left + 60.0);
            }
        }

        let mut relabeled = scene(60, "After");
        let motion = motion.update(&mut next, &mut relabeled, None, 510.0);
        assert_eq!(relabeled.nodes[0].bounds.left, left + 60.0);

        let mut reversed = scene(-60, "After");
        let mut motion = motion.update(&mut relabeled, &mut reversed, animation, 510.0);
        assert_eq!(reversed.nodes[0].bounds.left, left + 60.0);
        motion.advance(&mut reversed, 1010.0);
        assert_eq!(reversed.nodes[0].bounds.left, left + 30.0);
        motion.advance(&mut reversed, 1510.0);
        assert_eq!(reversed.nodes[0].bounds.left, left);
        assert!(!motion.is_active());
    }
}
