use std::{
    collections::{HashMap, HashSet},
    ops::Range,
    sync::Arc,
};

use serde::Deserialize;

use crate::{Bounds, Node, PaintEvent, PaintGroup, Scene, ScrollOffset};

use super::{AnimationSpec, ScopeAnimations};

#[derive(Clone, Deserialize)]
pub(crate) struct TransitionSpec {
    x: f64,
    y: f64,
    fades: bool,
}

#[derive(Clone, Copy, PartialEq)]
pub(crate) struct Effect {
    pub(crate) offset: ScrollOffset,
    pub(crate) opacity: f32,
}

impl Default for Effect {
    fn default() -> Self {
        Self {
            offset: ScrollOffset::default(),
            opacity: 1.0,
        }
    }
}

pub(crate) struct TransitionGroup {
    id: String,
    bounds: Bounds,
    hidden: Effect,
    scope: Option<usize>,
    pub(crate) effect: Effect,
    pub(crate) nodes: Range<usize>,
    pub(crate) events: Range<usize>,
}

impl TransitionGroup {
    pub(crate) fn new(
        id: String,
        spec: TransitionSpec,
        bounds: Bounds,
        scope: Option<usize>,
    ) -> Self {
        Self {
            id,
            bounds,
            hidden: Effect {
                offset: ScrollOffset {
                    x: spec.x * (bounds.right - bounds.left),
                    y: spec.y * (bounds.bottom - bounds.top),
                },
                opacity: if spec.fades { 0.0 } else { 1.0 },
            },
            scope,
            effect: Effect::default(),
            nodes: 0..0,
            events: 0..0,
        }
    }
}

#[derive(Clone, Copy)]
struct EffectTrack {
    from: Effect,
    target: Effect,
    animation: AnimationSpec,
    start: f64,
}

impl EffectTrack {
    fn sample(self, timestamp: f64) -> (Effect, bool) {
        let (blend, finished) = self.animation.blend(self.start, timestamp);
        (
            Effect {
                offset: ScrollOffset {
                    x: blend(self.from.offset.x, self.target.offset.x),
                    y: blend(self.from.offset.y, self.target.offset.y),
                },
                opacity: blend(f64::from(self.from.opacity), f64::from(self.target.opacity)) as f32,
            },
            finished,
        )
    }
}

#[derive(Default)]
pub(super) struct TransitionMotion {
    insertions: HashMap<String, EffectTrack>,
    pub(super) departures: Vec<Departure>,
}

#[derive(Clone)]
pub(crate) struct Departure {
    id: String,
    scope: Option<u32>,
    bounds: Bounds,
    track: EffectTrack,
    pub(crate) effect: Effect,
    pub(crate) snapshot: Arc<Snapshot>,
}

pub(crate) struct Snapshot {
    pub(crate) nodes: Vec<Node>,
    pub(crate) ancestors: Vec<PaintEvent>,
    #[cfg_attr(not(target_arch = "wasm32"), allow(dead_code))]
    pub(crate) opacity_ancestors: Vec<(u32, usize)>,
    pub(crate) events: Vec<(usize, PaintEvent)>,
    pub(crate) opacities: Vec<f32>,
    pub(crate) scroll_anchors: Vec<(u64, ScrollOffset)>,
}

impl Snapshot {
    fn capture(scene: &Scene, group: &TransitionGroup) -> Self {
        let mut ancestors = Vec::new();
        for (_, event) in &scene.paint_events[..group.events.start - 1] {
            match event {
                PaintEvent::BeginClip { .. } | PaintEvent::BeginGroup(_) => {
                    ancestors.push(event.clone());
                }
                PaintEvent::EndClip { .. } | PaintEvent::EndGroup => {
                    ancestors.pop();
                }
            }
        }
        let mut opacities = Vec::new();
        let mut capture_opacity = |group| {
            opacities.push(scene.paint_opacity(group));
            PaintGroup::Opacity(opacities.len() - 1)
        };
        let mut opacity_ancestors = Vec::new();
        for (position, event) in ancestors.iter_mut().enumerate() {
            if let PaintEvent::BeginGroup(group) = event {
                if let PaintGroup::Opacity(index) = group {
                    opacity_ancestors.push((scene.opacities[*index].id, position));
                }
                *group = capture_opacity(*group);
            }
        }
        // Keep the currently drawn positions, including any in-flight layout
        // animation. The outgoing group's own translation is animated separately.
        let reset = |offset: &mut ScrollOffset| {
            offset.x -= group.effect.offset.x;
            offset.y -= group.effect.offset.y;
        };
        let mut nodes = scene.nodes[group.nodes.clone()].to_vec();
        for node in &mut nodes {
            reset(&mut node.translation);
        }
        let mut events = scene.paint_events[group.events.clone()].to_vec();
        for (at, event) in &mut events {
            *at -= group.nodes.start;
            match event {
                PaintEvent::BeginClip { translation, .. } => reset(translation),
                PaintEvent::BeginGroup(group) => *group = capture_opacity(*group),
                _ => {}
            }
        }
        let scroll_anchors = scene
            .scroll_viewports
            .iter()
            .map(|viewport| viewport.id)
            .zip(scene.scroll_offsets())
            .collect();
        Self {
            nodes,
            ancestors,
            opacity_ancestors,
            events,
            opacities,
            scroll_anchors,
        }
    }
}

impl TransitionMotion {
    pub(super) fn is_active(&self) -> bool {
        !self.insertions.is_empty() || !self.departures.is_empty()
    }

    pub(super) fn update(
        &self,
        previous: &Scene,
        next: &mut Scene,
        scopes: &ScopeAnimations,
        timestamp: f64,
    ) -> Self {
        let visible_keys = |scene: &Scene| {
            scene
                .transitions
                .iter()
                .filter(|group| !group.nodes.is_empty())
                .map(|group| group.id.clone())
                .collect::<HashSet<_>>()
        };
        let old = visible_keys(previous);
        let new = visible_keys(next);
        let mut motion = Self::default();
        let mut covered_until = 0;
        for group in &previous.transitions {
            if new.contains(group.id.as_str())
                || group.events.start < covered_until
                || group.nodes.is_empty()
            {
                continue;
            }
            let Some(animation) = scopes.for_departure(previous, group.scope) else {
                continue;
            };
            if group.effect == group.hidden {
                continue;
            }
            covered_until = group.events.end;
            motion.departures.push(Departure {
                id: group.id.clone(),
                scope: group.scope.map(|index| previous.animation_scopes[index].id),
                bounds: group.bounds,
                track: EffectTrack {
                    from: group.effect,
                    target: group.hidden,
                    animation,
                    start: timestamp,
                },
                effect: group.effect,
                snapshot: Arc::new(Snapshot::capture(previous, group)),
            });
        }
        motion.departures.extend(
            self.departures
                .iter()
                .filter(|departure| {
                    !new.contains(departure.id.as_str())
                        && !departure
                            .scope
                            .is_some_and(|id| matches!(scopes.active.get(&id), Some(None)))
                })
                .cloned(),
        );

        let reversing: HashMap<_, _> = self
            .departures
            .iter()
            .map(|departure| (departure.id.as_str(), departure))
            .collect();
        covered_until = 0;
        for group in &next.transitions {
            let ongoing = self
                .insertions
                .get(&group.id)
                .copied()
                .filter(|_| !scopes.suppresses(group.scope));
            let entering = || {
                if old.contains(group.id.as_str())
                    || group.events.start < covered_until
                    || group.nodes.is_empty()
                {
                    return None;
                }
                let animation = scopes.for_scope(group.scope)?;
                let from = reversing
                    .get(group.id.as_str())
                    .map_or(group.hidden, |departure| {
                        let mut effect = departure.effect;
                        effect.offset.x += departure.bounds.left - group.bounds.left;
                        effect.offset.y += departure.bounds.top - group.bounds.top;
                        effect
                    });
                (from != Effect::default()).then_some(EffectTrack {
                    from,
                    target: Effect::default(),
                    animation,
                    start: timestamp,
                })
            };
            if let Some(track) = ongoing.or_else(entering) {
                covered_until = group.events.end;
                motion.insertions.insert(group.id.clone(), track);
            }
        }
        motion.advance(next, timestamp);
        motion
    }

    pub(super) fn advance(&mut self, scene: &mut Scene, timestamp: f64) {
        for group in &mut scene.transitions {
            if let Some(track) = self.insertions.get(&group.id) {
                let (effect, finished) = track.sample(timestamp);
                group.effect = effect;
                if finished {
                    self.insertions.remove(&group.id);
                }
            }
        }
        self.departures.retain_mut(|departure| {
            let (effect, finished) = departure.track.sample(timestamp);
            departure.effect = effect;
            !finished
        });

        let mut events = scene.paint_events.iter_mut().peekable();
        let mut offsets = Vec::new();
        let mut current = ScrollOffset::default();
        for (index, node) in scene.nodes.iter_mut().enumerate() {
            while let Some((_, event)) = events.next_if(|(at, _)| *at == index) {
                match event {
                    PaintEvent::BeginGroup(group) => {
                        offsets.push(current);
                        if let PaintGroup::Transition(index) = group {
                            let offset = scene.transitions[*index].effect.offset;
                            current.x += offset.x;
                            current.y += offset.y;
                        }
                    }
                    PaintEvent::EndGroup => current = offsets.pop().unwrap_or_default(),
                    PaintEvent::BeginClip { translation, .. } => *translation = current,
                    PaintEvent::EndClip { .. } => {}
                }
            }
            node.translation = current;
        }
    }
}
