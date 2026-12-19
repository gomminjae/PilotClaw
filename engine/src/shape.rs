use kurbo::{Affine, BezPath, Circle, Point, Rect, Shape};

use crate::{Bounds, ShapeSpec};

impl ShapeSpec {
    pub(super) fn contains(self, bounds: Bounds, x: f64, y: f64) -> bool {
        if !bounds.contains(x, y) {
            return false;
        }
        let rect = Rect::new(bounds.left, bounds.top, bounds.right, bounds.bottom);
        if self.is_circle {
            return Circle::new(rect.center(), rect.width().min(rect.height()) / 2.0)
                .contains(Point::new(x, y));
        }
        self.radius == 0.0 || shape_path(rect, self, 0.0).contains(Point::new(x, y))
    }
}

pub(super) fn shape_path(bounds: Rect, shape: ShapeSpec, inset: f64) -> BezPath {
    let rect = bounds.inset(-inset);
    if shape.is_circle {
        return Circle::new(rect.center(), rect.width().min(rect.height()) / 2.0).to_path(0.05);
    }
    let radius = (shape.radius - inset).clamp(0.0, rect.width().min(rect.height()) / 2.0);
    if radius == 0.0 {
        return rect.to_path(0.1);
    }
    // SwiftUI's continuous corners use three cubic segments. For short edges,
    // shorten the outer tangents so adjacent corners meet without overlapping.
    let tangent = |length: f64| {
        let reach = (length / 2.0 / radius).min(1.52866495);
        [
            reach * radius,
            (0.96 + (reach - 1.0) * 0.24304621) * radius,
            (0.82 + (reach - 1.0) * 0.09156463) * radius,
        ]
    };
    let x = tangent(rect.width());
    let y = tangent(rect.height());
    let near = 0.07491140 * radius;
    let far = 0.63149399 * radius;
    let inner = 0.16906001 * radius;
    let outer = 0.37282401 * radius;

    let corners = [
        (Affine::new([0.0, -1.0, -1.0, 0.0, rect.x1, rect.y1]), y, x),
        (Affine::new([1.0, 0.0, 0.0, -1.0, rect.x0, rect.y1]), x, y),
        (Affine::new([0.0, 1.0, 1.0, 0.0, rect.x0, rect.y0]), y, x),
        (Affine::new([-1.0, 0.0, 0.0, 1.0, rect.x1, rect.y0]), x, y),
    ];
    let mut path = BezPath::new();
    // The right edge midpoint anchors the dashes in SwiftUI.
    path.move_to((rect.x1, rect.center().y));
    for (
        index,
        (transform, [start, start_handle, start_tangent], [end, end_handle, end_tangent]),
    ) in corners.into_iter().enumerate()
    {
        let point = |x, y| transform * Point::new(x, y);
        if shape.top_corners_only && index < 2 {
            path.line_to(point(0.0, 0.0));
            continue;
        }
        if !shape.continuous {
            let handle = radius * 0.4477152502;
            path.line_to(point(radius, 0.0));
            path.curve_to(point(handle, 0.0), point(0.0, handle), point(0.0, radius));
            continue;
        }
        path.line_to(point(start, 0.0));
        path.curve_to(
            point(start_handle, 0.0),
            point(start_tangent, 0.0),
            point(far, near),
        );
        path.curve_to(point(outer, inner), point(inner, outer), point(near, far));
        path.curve_to(
            point(0.0, end_tangent),
            point(0.0, end_handle),
            point(0.0, end),
        );
    }
    path.close_path();
    path
}

#[cfg(test)]
mod tests {
    use serde_json::{Value, json};

    use crate::{PaintEvent, Scene, ScrollOffset};

    fn content_shape(child: Value, circle: bool) -> Value {
        json!({"contentShape": {"spec": {"radius": 0, "continuous": false, "isCircle": circle},
            "child": child}})
    }

    fn frame(child: Value, width: u32, height: u32) -> Value {
        json!({"frame": {"spec": {
            "horizontal": {"fixed": width},
            "vertical": {"fixed": height},
            "horizontalAlignment": "center",
            "verticalAlignment": "center"
        }, "child": child}})
    }

    fn gesture(id: u32, child: Value) -> Value {
        json!({"gesture": {"id": id, "spec": {"tap": {"count": 1}},
            "priority": "normal", "child": child}})
    }

    fn button(id: u32, child: Value) -> Value {
        json!({"buttonContent": {"id": id, "enabled": true, "plain": true, "child": child}})
    }

    fn color(id: u32) -> Value {
        json!({"color": {"id": id, "rgba": [0, 0, 255, 255]}})
    }

    fn scene(tree: Value) -> Scene {
        Scene::from_tree(&tree.to_string(), 160, 100).unwrap()
    }

    #[test]
    fn content_shape_uses_its_own_measured_frame_on_either_side_of_a_gesture() {
        let tile = || frame(color(1), 20, 20);
        let wide = |child| frame(child, 120, 70);
        let before = scene(gesture(2, wide(content_shape(tile(), false))));
        let after = scene(gesture(2, content_shape(wide(tile()), false)));
        let outer = scene(content_shape(gesture(2, wide(tile())), false));
        assert!(before.gesture_hits(30.0, 20.0).is_empty());
        assert!(outer.gesture_hits(30.0, 20.0).is_empty());
        for scene in [&before, &after, &outer] {
            assert_eq!(scene.gesture_hits(80.0, 50.0)[0].id, 2);
            assert!(scene.paint_events.iter().all(|(_, event)| matches!(
                event,
                PaintEvent::BeginClip { paint: false, .. } | PaintEvent::EndClip { paint: false }
            )));
        }
        assert_eq!(after.gesture_hits(30.0, 20.0)[0].id, 2);

        let outer_circle = scene(content_shape(gesture(2, wide(color(1))), true));
        assert!(outer_circle.gesture_hits(30.0, 20.0).is_empty());
        assert_eq!(outer_circle.gesture_hits(80.0, 50.0)[0].id, 2);

        let wrapped = scene(content_shape(wide(gesture(2, wide(color(1)))), true));
        assert!(wrapped.gesture_hits(30.0, 20.0).is_empty());
        let label = || wide(color(1));
        let nested_before = scene(gesture(
            2,
            content_shape(content_shape(label(), true), false),
        ));
        let nested_after = scene(content_shape(
            content_shape(gesture(2, label()), true),
            false,
        ));
        assert_eq!(nested_before.gesture_hits(30.0, 20.0)[0].id, 2);
        assert!(nested_after.gesture_hits(30.0, 20.0).is_empty());

        let shaped_label = scene(button(2, content_shape(wide(tile()), false)));
        let shaped_button = scene(content_shape(button(2, wide(tile())), false));
        assert_eq!(shaped_label.hit_test(30.0, 20.0), Some(2));
        assert_eq!(shaped_button.hit_test(30.0, 20.0), None);
        assert_eq!(shaped_button.hit_test(80.0, 50.0), Some(2));
    }

    #[test]
    fn circular_button_label_uses_the_short_side_and_allows_fallthrough() {
        let label = frame(color(1), 120, 60);
        let background = button(2, frame(color(3), 120, 60));
        let foreground = button(4, content_shape(label, true));
        let scene = scene(
            json!({"zStack": {"horizontal": "center", "vertical": "center",
            "children": [background, foreground]}}),
        );
        assert_eq!(scene.hit_test(80.0, 50.0), Some(4));
        assert_eq!(scene.hit_test(108.0, 50.0), Some(4));
        assert_eq!(scene.hit_test(112.0, 50.0), Some(2));
        assert_eq!(scene.hit_test(22.0, 22.0), Some(2));
        assert_eq!(scene.hit_test(15.0, 50.0), None);
        assert!(scene.paint_events.iter().all(|(_, event)| matches!(
            event,
            PaintEvent::BeginClip { paint: false, .. } | PaintEvent::EndClip { paint: false }
        )));
    }

    #[test]
    fn clips_scroll_and_disabled_ancestors_apply_to_content_shapes() {
        let shape = content_shape(frame(color(1), 120, 60), false);
        let clipped = json!({"clip": {"spec": {"radius": 0, "continuous": false, "isCircle": true},
            "child": button(2, gesture(3, shape))}});
        let tree = json!({"scroll": {"id": 4, "axis": "vertical",
            "child": {"positioned": {"width": 160, "height": 160,
                "children": [{"x": 20, "y": 60, "width": 120, "height": 60,
                    "element": clipped}]}}}});
        let mut scrolled = scene(tree.clone());
        assert!(scrolled.gesture_hits(80.0, 25.0).is_empty());
        assert_eq!(scrolled.hit_test(80.0, 25.0), None);
        scrolled.scroll_viewports[0].offset = ScrollOffset { x: 0.0, y: 60.0 };
        assert_eq!(scrolled.hit_test(80.0, 25.0), Some(2));
        assert_eq!(scrolled.gesture_hits(80.0, 25.0)[0].id, 3);
        assert_eq!(scrolled.hit_test(30.0, 25.0), None);
        assert!(scrolled.gesture_hits(30.0, 25.0).is_empty());

        let mut disabled = scene(json!({"hitTestingDisabled": {"child": tree}}));
        disabled.scroll_viewports[0].offset = ScrollOffset { x: 0.0, y: 60.0 };
        assert_eq!(disabled.hit_test(80.0, 25.0), None);
        assert!(disabled.gesture_hits(80.0, 25.0).is_empty());
    }
}
