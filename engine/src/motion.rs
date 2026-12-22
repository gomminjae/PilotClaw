use std::collections::HashMap;

use serde::Deserialize;

use crate::{Bounds, PaintEvent, Scene};

mod paint;
mod transition;

use paint::PaintMotion;
pub(crate) use paint::{FillColor, OpacityGroup};
#[cfg(target_arch = "wasm32")]
pub(crate) use transition::Departure;
use transition::TransitionMotion;
pub(crate) use transition::{TransitionGroup, TransitionSpec};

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

impl AnimationSpec {
    fn valid(self) -> bool {
        self.duration.is_finite() && self.duration > 0.0
    }

    fn progress(self, start: f64, timestamp: f64) -> (f64, bool) {
        let time = ((timestamp - start) / 1000.0 / self.duration).clamp(0.0, 1.0);
        (self.curve.value(time), time == 1.0)
    }

    fn blend(self, start: f64, timestamp: f64) -> (impl Fn(f64, f64) -> f64, bool) {
        let (weight, finished) = self.progress(start, timestamp);
        (
            move |from, target| (1.0 - weight) * from + weight * target,
            finished,
        )
    }
}

pub(crate) struct AnimationScope {
    pub(crate) id: u32,
    pub(crate) revision: Option<u32>,
    pub(crate) animation: Option<AnimationSpec>,
    pub(crate) parent: Option<usize>,
}

struct ScopeAnimations {
    global: Option<AnimationSpec>,
    active: HashMap<u32, Option<AnimationSpec>>,
    next: Vec<Option<AnimationSpec>>,
    suppressed: Vec<bool>,
}

impl ScopeAnimations {
    fn new(previous: &Scene, next: &Scene, global: Option<AnimationSpec>) -> Self {
        let global = global.filter(|spec| spec.valid());
        let revisions: HashMap<_, _> = previous
            .animation_scopes
            .iter()
            .map(|scope| (scope.id, scope.revision))
            .collect();
        let mut resolved = Self {
            global,
            active: HashMap::new(),
            next: Vec::new(),
            suppressed: Vec::new(),
        };
        for scope in &next.animation_scopes {
            let changed = scope.revision.is_none()
                || revisions
                    .get(&scope.id)
                    .is_some_and(|previous| *previous != scope.revision);
            let (selected, suppressed) = if changed {
                let animation = scope.animation.filter(|spec| spec.valid());
                resolved.active.insert(scope.id, animation);
                (animation, animation.is_none())
            } else {
                (
                    resolved.for_scope(scope.parent),
                    resolved.suppresses(scope.parent),
                )
            };
            resolved.suppressed.push(suppressed);
            resolved.next.push(selected);
        }
        resolved
    }

    fn for_scope(&self, scope: Option<usize>) -> Option<AnimationSpec> {
        scope.map_or(self.global, |index| self.next[index])
    }

    fn suppresses(&self, scope: Option<usize>) -> bool {
        scope.is_some_and(|index| self.suppressed[index])
    }

    fn for_departure(&self, previous: &Scene, mut scope: Option<usize>) -> Option<AnimationSpec> {
        while let Some(index) = scope {
            let old = &previous.animation_scopes[index];
            if let Some(animation) = self.active.get(&old.id) {
                return *animation;
            }
            scope = old.parent;
        }
        self.global
    }
}

#[derive(Hash, PartialEq, Eq)]
enum Part {
    Node(u32, Option<u64>),
    Label(u32, Option<u64>),
    HitRegion(u32, Option<u64>, usize),
    Clip(u32, Option<u64>),
}

#[derive(Clone, Copy)]
struct Track<T> {
    from: T,
    target: T,
    animation: AnimationSpec,
    start: f64,
}

impl<T: Copy + PartialEq> Track<T> {
    fn resolve(
        ongoing: Option<&Self>,
        previous: Option<T>,
        target: T,
        animation: Option<AnimationSpec>,
        timestamp: f64,
    ) -> Option<Self> {
        ongoing
            .filter(|track| track.target == target)
            .copied()
            .or_else(|| {
                let animation = animation?;
                let from = previous?;
                (from != target).then_some(Self {
                    from,
                    target,
                    animation,
                    start: timestamp,
                })
            })
    }
}

impl Track<Bounds> {
    fn sample(self, timestamp: f64) -> (Bounds, bool) {
        let (blend, finished) = self.animation.blend(self.start, timestamp);
        let bounds = Bounds {
            left: blend(self.from.left, self.target.left),
            top: blend(self.from.top, self.target.top),
            right: blend(self.from.right, self.target.right),
            bottom: blend(self.from.bottom, self.target.bottom),
        };
        (bounds, finished)
    }
}

#[derive(Default)]
pub(super) struct SceneMotion {
    tracks: HashMap<Part, Track<Bounds>>,
    paint: PaintMotion,
    transitions: TransitionMotion,
}

impl SceneMotion {
    pub(super) fn is_active(&self) -> bool {
        !self.tracks.is_empty() || self.paint.is_active() || self.transitions.is_active()
    }

    pub(super) fn update(
        &self,
        previous: &mut Scene,
        next: &mut Scene,
        animation: Option<AnimationSpec>,
        timestamp: f64,
    ) -> Self {
        let scopes = ScopeAnimations::new(previous, next, animation);
        if scopes.global.is_none() && scopes.active.is_empty() && !self.is_active() {
            return Self::default();
        }
        let transitions = self.transitions.update(previous, next, &scopes, timestamp);
        let paint = self.paint.update(previous, next, &scopes, timestamp);
        let previous: HashMap<_, _> = parts(previous)
            .map(|(part, bounds, _)| (part, *bounds))
            .collect();
        let mut tracks = HashMap::new();
        for (part, bounds, scope) in parts(next) {
            let target = *bounds;
            let track = Track::resolve(
                self.tracks.get(&part).filter(|_| !scopes.suppresses(scope)),
                previous.get(&part).copied(),
                target,
                scopes.for_scope(scope),
                timestamp,
            );
            if let Some(track) = track {
                let (current, finished) = track.sample(timestamp);
                *bounds = current;
                if !finished {
                    tracks.insert(part, track);
                }
            }
        }
        Self {
            tracks,
            paint,
            transitions,
        }
    }

    pub(super) fn advance(&mut self, scene: &mut Scene, timestamp: f64) {
        for (part, bounds, _) in parts(scene) {
            if let Some(track) = self.tracks.get(&part) {
                let (current, finished) = track.sample(timestamp);
                *bounds = current;
                if finished {
                    self.tracks.remove(&part);
                }
            }
        }
        self.paint.advance(scene, timestamp);
        self.transitions.advance(scene, timestamp);
    }

    #[cfg(target_arch = "wasm32")]
    pub(super) fn departures(&self) -> &[Departure] {
        &self.transitions.departures
    }
}

fn parts(scene: &mut Scene) -> impl Iterator<Item = (Part, &mut Bounds, Option<usize>)> {
    let viewports = &scene.scroll_viewports;
    let scroll_id = move |index: Option<usize>| index.map(|index| viewports[index].id);
    let nodes =
        scene.nodes.iter_mut().flat_map(move |node| {
            let id = node.id;
            let scroll = scroll_id(node.scroll_index);
            let bounds = std::iter::once((Part::Node(id, scroll), &mut node.bounds, node.scope));
            let scope = node.scope;
            bounds
                .chain(
                    node.label_bounds
                        .as_mut()
                        .map(|label| (Part::Label(id, scroll), label, node.scope)),
                )
                .chain(node.hit_regions.iter_mut().flatten().enumerate().map(
                    move |(index, region)| {
                        (
                            Part::HitRegion(id, scroll, index),
                            &mut region.bounds,
                            scope,
                        )
                    },
                ))
        });
    let clips = scene.paint_events.iter_mut().filter_map(move |(_, event)| {
        if let PaintEvent::BeginClip {
            id: Some(id),
            bounds,
            scroll_index,
            scope,
            ..
        } = event
        {
            Some((Part::Clip(*id, scroll_id(*scroll_index)), bounds, *scope))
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
        for (part, bounds, _) in parts(&mut next) {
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

    #[test]
    fn a_changed_scope_drives_both_transition_phases_without_retaining_live_nodes() {
        let scene = |shown, revision| {
            let children = if shown {
                vec![json!({"transition": {
                    "id": "panel", "spec": {"x": 0, "y": -1, "fades": true},
                    "child": {"transition": {
                        "id": "nested", "spec": {"x": 0, "y": 0, "fades": true},
                        "child": {"button": {"id": 2, "label": "Panel", "enabled": true}}
                    }}
                }})]
            } else {
                Vec::new()
            };
            Scene::from_tree(
                &json!({"animationScope": {
                    "id": 4, "revision": revision, "animation": {"curve": "linear", "duration": 1},
                    "child": {"scroll": {"id": 7, "child": {"zStack": {
                        "horizontal": "center", "vertical": "center", "children": children
                    }}}}
                }})
                .to_string(),
                320,
                420,
            )
            .unwrap()
        };
        let mut absent = scene(false, 0);
        let mut immediate = scene(true, 0);
        let motion = SceneMotion::default().update(&mut absent, &mut immediate, None, 0.0);
        assert!(!motion.is_active());
        assert_eq!(immediate.transitions[0].effect.opacity, 1.0);

        let mut entering = scene(true, 1);
        let mut motion = motion.update(&mut absent, &mut entering, None, 0.0);
        motion.advance(&mut entering, 250.0);
        assert_eq!(entering.transitions[0].effect.opacity, 0.25);
        assert_eq!(entering.transitions[1].effect.opacity, 1.0);

        let mut leaving = scene(false, 2);
        let mut motion = motion.update(&mut entering, &mut leaving, None, 250.0);
        assert!(leaving.nodes().is_empty());
        assert_eq!(motion.transitions.departures.len(), 1);
        let departure = &motion.transitions.departures[0];
        assert_eq!(departure.effect.opacity, 0.25);
        assert_eq!(departure.snapshot.nodes[0].id, 2);
        assert_eq!(departure.snapshot.ancestors.len(), 1);
        assert_eq!(departure.snapshot.events.len(), 2);
        assert_eq!(departure.snapshot.opacities, [1.0]);
        assert_eq!(departure.snapshot.scroll_anchors[0].0, 7);

        motion.advance(&mut leaving, 500.0);
        let mut reversing = scene(true, 3);
        let expected = motion.transitions.departures[0].effect;
        let mut motion = motion.update(&mut leaving, &mut reversing, None, 500.0);
        assert!(motion.transitions.departures.is_empty());
        assert!(reversing.transitions[0].effect == expected);
        motion.advance(&mut reversing, 1500.0);
        assert_eq!(reversing.transitions[0].effect.opacity, 1.0);
        assert!(!motion.is_active());
    }
}
