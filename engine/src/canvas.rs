use serde::Deserialize;

use crate::StrokeSpec;

#[derive(Clone, Deserialize)]
#[cfg_attr(not(target_arch = "wasm32"), allow(dead_code))]
#[serde(rename_all = "camelCase")]
pub(super) struct CanvasCommand {
    pub(super) path: Vec<CanvasPathElement>,
    pub(super) rgba: [u8; 4],
    pub(super) transform: [f64; 6],
    pub(super) stroke: Option<StrokeSpec>,
    pub(super) even_odd: bool,
}

#[derive(Clone, Deserialize)]
#[cfg_attr(not(target_arch = "wasm32"), allow(dead_code))]
#[serde(rename_all = "camelCase", rename_all_fields = "camelCase")]
pub(super) enum CanvasPathElement {
    Move {
        x: f64,
        y: f64,
    },
    Line {
        x: f64,
        y: f64,
    },
    Curve {
        x: f64,
        y: f64,
        cx1: f64,
        cy1: f64,
        cx2: f64,
        cy2: f64,
    },
    Ellipse {
        x: f64,
        y: f64,
        radius_x: f64,
        radius_y: f64,
    },
    Arc {
        x: f64,
        y: f64,
        radius: f64,
        start: f64,
        end: f64,
        clockwise: bool,
    },
    Close {},
}
