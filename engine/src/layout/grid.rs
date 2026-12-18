use serde::Deserialize;

use super::{Alignment, Content, Element, Layout, Proposal};

#[derive(Clone, Copy, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
enum Size {
    Fixed,
    Flexible,
    Adaptive,
}

#[derive(Clone, Deserialize)]
pub(super) struct Column {
    kind: Size,
    minimum: f64,
    maximum: Option<f64>,
    spacing: f64,
    horizontal: Alignment,
    vertical: Alignment,
}

impl Column {
    fn validate(&self) -> Result<(), String> {
        if self.minimum < 0.0
            || self.maximum.is_some_and(|maximum| maximum < self.minimum)
            || (self.kind == Size::Adaptive && self.minimum + self.spacing <= 0.0)
        {
            return Err("Invalid LazyVGrid column dimensions or spacing.".into());
        }
        Ok(())
    }

    fn spacing_after(&self, index: usize, columns: &[Self]) -> f64 {
        if index + 1 < columns.len() {
            self.spacing
        } else {
            0.0
        }
    }
}

fn distribute(columns: &[Column], available: f64) -> Vec<f64> {
    let gaps = columns
        .iter()
        .enumerate()
        .map(|(i, column)| column.spacing_after(i, columns))
        .sum::<f64>();
    let mut remaining = available - gaps;
    let mut remaining_columns = columns.len();
    let mut widths = vec![0.0; columns.len()];

    // Fixed columns are allocated first, regardless of their placement order.
    for (index, column) in columns.iter().enumerate() {
        if column.kind == Size::Fixed {
            widths[index] = column.minimum;
            remaining -= column.minimum;
            remaining_columns -= 1;
        }
    }
    for (index, column) in columns.iter().enumerate() {
        if column.kind == Size::Fixed {
            continue;
        }
        let share = (remaining / remaining_columns as f64).max(0.0);
        let width = match column.kind {
            Size::Flexible => share.clamp(column.minimum, column.maximum.unwrap_or(f64::INFINITY)),
            _ => share,
        };
        widths[index] = width;
        remaining -= width;
        remaining_columns -= 1;
    }
    widths
}

#[derive(Clone, Copy)]
struct Track<'a> {
    x: f64,
    width: f64,
    column: &'a Column,
}

pub(super) fn measure<'a>(
    columns: &[Column],
    alignment: Alignment,
    spacing: f64,
    children: Vec<Element>,
    proposal: Proposal<'a>,
) -> Result<Layout<'a>, String> {
    for column in columns {
        column.validate()?;
    }
    let ideal = || {
        columns
            .iter()
            .enumerate()
            .map(|(index, column)| column.minimum + column.spacing_after(index, columns))
            .sum()
    };
    let reported_width: f64 = distribute(columns, proposal.width.unwrap_or_else(ideal))
        .into_iter()
        .enumerate()
        .map(|(index, width)| width + columns[index].spacing_after(index, columns))
        .sum();
    if children.is_empty() || columns.is_empty() {
        return Ok(Layout {
            width: reported_width.max(0.0),
            height: 0.0,
            content: Content::Group(Vec::new()),
        });
    }

    // SwiftUI calculates tracks again against the width reported during measurement.
    let mut tracks = Vec::with_capacity(columns.len().min(children.len()));
    let mut offset = 0.0;
    for (index, (column, width)) in columns
        .iter()
        .zip(distribute(columns, reported_width))
        .enumerate()
    {
        let count = if column.kind == Size::Adaptive {
            ((width + column.spacing) / (column.minimum + column.spacing))
                .floor()
                .max(1.0)
        } else {
            1.0
        };
        let space_per_cell = (width + column.spacing) / count - column.spacing;
        let track_width = if column.kind == Size::Adaptive {
            space_per_cell
                .max(0.0)
                .min(column.maximum.unwrap_or(f64::INFINITY))
        } else {
            width
        };
        let stride = track_width + column.spacing;
        // No cell beyond the last child needs a track record.
        let visible_count = (count as usize).min(children.len() - tracks.len());
        for subcolumn in 0..visible_count {
            tracks.push(Track {
                x: offset + subcolumn as f64 * stride,
                width: track_width,
                column,
            });
        }
        offset += track_width + (count - 1.0) * stride + column.spacing_after(index, columns);
    }

    let x = alignment.offset((reported_width - offset).max(0.0));
    let mut placed = Vec::with_capacity(children.len());
    let mut row = Vec::with_capacity(tracks.len());
    let mut y = 0.0;
    let mut child_iter = children.into_iter().peekable();
    while child_iter.peek().is_some() {
        let mut row_height = 0.0f64;
        for (track, child) in tracks.iter().zip(child_iter.by_ref()) {
            let layout = child.measure(Proposal {
                width: Some(track.width),
                height: None,
                spacer_axis: None,
                ..proposal
            })?;
            row_height = row_height.max(layout.height);
            row.push((track, layout));
        }
        for (track, layout) in row.drain(..) {
            let cell_x = track.column.horizontal.offset(track.width - layout.width);
            let cell_y = track.column.vertical.offset(row_height - layout.height);
            placed.push((x + track.x + cell_x, y + cell_y, layout));
        }
        y += row_height;
        if child_iter.peek().is_some() {
            y += spacing;
        }
    }
    Ok(Layout {
        width: reported_width.max(0.0),
        height: y.max(0.0),
        content: Content::Group(placed),
    })
}

#[cfg(test)]
mod tests {
    use serde_json::json;

    #[test]
    fn flexible_columns_use_the_reported_width_for_cell_placement() {
        let tree = json!({ "grid": {
            "columns": [
                {"kind": "flexible", "minimum": 50, "spacing": 10, "horizontal": "start", "vertical": "start"},
                {"kind": "flexible", "minimum": 120, "spacing": 10, "horizontal": "start", "vertical": "start"}
            ],
            "alignment": "center", "spacing": 8,
            "children": [
                {"color": {"id": 1, "rgba": [0, 0, 0, 255]}},
                {"color": {"id": 2, "rgba": [0, 0, 0, 255]}},
                {"color": {"id": 3, "rgba": [0, 0, 0, 255]}}
            ]
        }});
        let scene = crate::Scene::from_tree(&tree.to_string(), 200, 60).unwrap();
        let [first, second, third] = scene.nodes() else {
            panic!("Expected all three cells")
        };
        assert_eq!(first.bounds.right - first.bounds.left, 107.5);
        assert_eq!(second.bounds.left - first.bounds.right, 10.0);
        assert_eq!(second.bounds.right - second.bounds.left, 120.0);
        assert_eq!(third.bounds.top - first.bounds.bottom, 8.0);
    }
}
