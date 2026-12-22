use crate::text::{LabelStyle, shape_with_style};
use cassowary::{
    AddConstraintError, Expression, Solver, Variable,
    WeightedRelation::{EQ, GE, LE},
    strength::{REQUIRED, WEAK},
};
use serde::Deserialize;

#[derive(Deserialize)]
pub struct Layout {
    items: Vec<Item>,
    constraints: Vec<Constraint>,
    #[serde(default)]
    fitting: bool,
}

#[derive(Deserialize)]
struct Item {
    parent: Option<usize>,
    frame: [f64; 4],
    fixed: bool,
    intrinsic: Option<Intrinsic>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Intrinsic {
    label: String,
    padding: f64,
    minimum_width: f64,
    height: f64,
    measured_height: Option<f64>,
    font: Option<LabelStyle>,
    hugging: [f64; 2],
    compression: [f64; 2],
}

#[derive(Deserialize)]
struct Constraint {
    first: Anchor,
    second: Option<Anchor>,
    relation: Relation,
    priority: f64,
    multiplier: f64,
    constant: f64,
    identifier: Option<String>,
}

#[derive(Deserialize)]
struct Anchor {
    item: usize,
    attribute: Attribute,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "camelCase")]
enum Attribute {
    Leading,
    Trailing,
    Top,
    Bottom,
    CenterX,
    CenterY,
    Width,
    Height,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "camelCase")]
enum Relation {
    Equal,
    AtLeast,
    AtMost,
}

struct SoftConstraint {
    expression: Expression,
    relation: Relation,
    priority: f64,
}

impl Layout {
    pub fn solve(&self) -> Result<Vec<[f64; 4]>, String> {
        let mut solver = Solver::new();
        let mut base = Vec::new();
        let mut required = Vec::new();
        let mut soft = Vec::new();
        let variables: Vec<[Variable; 4]> = self
            .items
            .iter()
            .map(|_| std::array::from_fn(|_| Variable::new()))
            .collect();

        for (index, item) in self.items.iter().enumerate() {
            let [x, y, width, height] = variables[index];
            let parent = match item.parent {
                Some(parent) if parent < index => {
                    [variables[parent][0].into(), variables[parent][1].into()]
                }
                Some(_) => return Err("An Auto Layout item has an invalid superview.".into()),
                None => [
                    Expression::from_constant(0.0),
                    Expression::from_constant(0.0),
                ],
            };
            let local = [
                x - parent[0].clone(),
                y - parent[1].clone(),
                width.into(),
                height.into(),
            ];
            if self.fitting && index == 0 {
                base.push(x | EQ(REQUIRED) | item.frame[0]);
                base.push(y | EQ(REQUIRED) | item.frame[1]);
                base.push(width | GE(REQUIRED) | 0.0);
                base.push(height | GE(REQUIRED) | 0.0);
            } else if item.fixed || item.parent.is_none() {
                for (value, original) in local.into_iter().zip(item.frame) {
                    base.push(value | EQ(REQUIRED) | original);
                }
            } else {
                base.push(width | GE(REQUIRED) | 0.0);
                base.push(height | GE(REQUIRED) | 0.0);
                for (value, original) in local.into_iter().zip(item.frame) {
                    soft.push(SoftConstraint {
                        expression: value - original,
                        relation: Relation::Equal,
                        priority: 0.0,
                    });
                }
                if let Some(intrinsic) = &item.intrinsic {
                    let shaped = shape_with_style(&intrinsic.label, intrinsic.font.as_ref(), None);
                    let content_width =
                        (shaped.advance + intrinsic.padding).max(intrinsic.minimum_width);
                    let content_height = intrinsic.measured_height.unwrap_or_else(|| {
                        if intrinsic.font.is_some() {
                            shaped.height
                        } else {
                            intrinsic.height
                        }
                    });
                    for (axis, (size, content)) in
                        [(width, content_width), (height, content_height)]
                            .into_iter()
                            .enumerate()
                    {
                        for (relation, priority) in [
                            (Relation::AtMost, intrinsic.hugging[axis]),
                            (Relation::AtLeast, intrinsic.compression[axis]),
                        ] {
                            validate_priority(priority)?;
                            let expression = size - content;
                            if priority == 1000.0 {
                                base.push(relation.required(expression));
                            } else {
                                soft.push(SoftConstraint {
                                    expression,
                                    relation,
                                    priority,
                                });
                            }
                        }
                    }
                }
            }
        }

        solver
            .add_constraints(&base)
            .map_err(|error| format!("{error:?}"))?;
        for (index, constraint) in self.constraints.iter().enumerate() {
            validate_priority(constraint.priority)?;
            let first = constraint.first.expression(&variables)?;
            let second = match &constraint.second {
                Some(anchor) => anchor.expression(&variables)? * constraint.multiplier,
                None => Expression::from_constant(0.0),
            };
            let expression = first - second - constraint.constant;
            if constraint.priority == 1000.0 {
                let row = constraint.relation.required(expression);
                match solver.add_constraint(row.clone()) {
                    Ok(()) => required.push((index, row)),
                    Err(AddConstraintError::UnsatisfiableConstraint) => {
                        let conflicting = conflicting_constraints(&base, required, &row)
                            .into_iter()
                            .chain(std::iter::once(index))
                            .map(|index| {
                                self.constraints[index]
                                    .identifier
                                    .clone()
                                    .unwrap_or_else(|| format!("#{}", index + 1))
                            })
                            .collect::<Vec<_>>()
                            .join(", ");
                        return Err(format!(
                            "Conflicting required Auto Layout constraints: {conflicting}."
                        ));
                    }
                    Err(error) => return Err(format!("{error:?}")),
                }
            } else {
                soft.push(SoftConstraint {
                    expression,
                    relation: constraint.relation,
                    priority: constraint.priority,
                });
            }
        }

        optimize(&mut solver, &mut soft)?;
        let mut frames = Vec::<[f64; 4]>::with_capacity(self.items.len());
        for (index, item) in self.items.iter().enumerate() {
            let mut frame = variables[index].map(|variable| solver.get_value(variable));
            if let Some(parent) = item.parent {
                for axis in 0..2 {
                    frame[axis] -= solver.get_value(variables[parent][axis]);
                }
            }
            if !frame.iter().all(|value| value.is_finite()) {
                return Err("Auto Layout produced a non-finite frame.".into());
            }
            frame[2] = frame[2].max(0.0);
            frame[3] = frame[3].max(0.0);
            frames.push(frame);
        }
        Ok(frames)
    }
}

impl Anchor {
    fn expression(&self, variables: &[[Variable; 4]]) -> Result<Expression, String> {
        let &[x, y, width, height] = variables
            .get(self.item)
            .ok_or("An Auto Layout constraint references an invalid view.")?;
        Ok(match self.attribute {
            Attribute::Leading => x.into(),
            Attribute::Trailing => x + width,
            Attribute::Top => y.into(),
            Attribute::Bottom => y + height,
            Attribute::CenterX => x + width * 0.5,
            Attribute::CenterY => y + height * 0.5,
            Attribute::Width => width.into(),
            Attribute::Height => height.into(),
        })
    }
}

impl Relation {
    fn required(self, expression: Expression) -> cassowary::Constraint {
        match self {
            Self::Equal => expression | EQ(REQUIRED) | 0.0,
            Self::AtLeast => expression | GE(REQUIRED) | 0.0,
            Self::AtMost => expression | LE(REQUIRED) | 0.0,
        }
    }
}

fn validate_priority(priority: f64) -> Result<(), String> {
    if priority > 0.0 && priority <= 1000.0 {
        Ok(())
    } else {
        Err(format!("Invalid Auto Layout priority {priority}."))
    }
}

fn add(solver: &mut Solver, constraint: cassowary::Constraint) -> Result<(), String> {
    solver
        .add_constraint(constraint)
        .map_err(|error| format!("{error:?}"))
}

fn conflicting_constraints(
    base: &[cassowary::Constraint],
    mut installed: Vec<(usize, cassowary::Constraint)>,
    failed: &cassowary::Constraint,
) -> Vec<usize> {
    let mut index = 0;
    while index < installed.len() {
        let candidates = installed
            .iter()
            .enumerate()
            .filter_map(|(candidate, (_, row))| (candidate != index).then_some(row));
        let rows = base.iter().chain(candidates).chain(std::iter::once(failed));
        if matches!(
            Solver::new().add_constraints(rows),
            Err(AddConstraintError::UnsatisfiableConstraint)
        ) {
            installed.remove(index);
        } else {
            index += 1;
        }
    }
    installed.into_iter().map(|(index, _)| index).collect()
}

fn optimize(solver: &mut Solver, soft: &mut [SoftConstraint]) -> Result<(), String> {
    soft.sort_by(|left, right| right.priority.total_cmp(&left.priority));
    for group in soft.chunk_by(|left, right| left.priority == right.priority) {
        let mut errors = Vec::with_capacity(group.len());
        let mut sum = Expression::from_constant(0.0);
        for row in group {
            let error = Variable::new();
            add(solver, error | GE(REQUIRED) | 0.0)?;
            if !matches!(row.relation, Relation::AtLeast) {
                add(solver, error | GE(REQUIRED) | row.expression.clone())?;
            }
            if !matches!(row.relation, Relation::AtMost) {
                add(solver, error | GE(REQUIRED) | -row.expression.clone())?;
            }
            sum = sum + error;
            errors.push(error);
        }

        // Minimize this priority's error before giving the next priority a chance to move the frames.
        let objective: cassowary::Constraint = sum.clone() | EQ(WEAK) | 0.0;
        add(solver, objective.clone())?;
        let minimum: f64 = errors
            .into_iter()
            .map(|error| solver.get_value(error))
            .sum();
        solver
            .remove_constraint(&objective)
            .map_err(|error| format!("{error:?}"))?;
        add(solver, sum | LE(REQUIRED) | minimum.max(0.0))?;
    }
    Ok(())
}

#[cfg(target_os = "wasi")]
#[unsafe(no_mangle)]
unsafe extern "C" fn pilotclaw_layout_solve(
    input: *const u8,
    input_length: usize,
    output: *mut f64,
    output_length: usize,
    error: *mut u8,
    error_length: usize,
) -> i32 {
    if input.is_null() || output.is_null() || error.is_null() || error_length == 0 {
        return -1;
    }
    // Swift keeps these three disjoint buffers alive and passes their element counts for this call.
    let input = unsafe { std::slice::from_raw_parts(input, input_length) };
    let output = unsafe { std::slice::from_raw_parts_mut(output, output_length) };
    let error = unsafe { std::slice::from_raw_parts_mut(error, error_length) };
    let result = serde_json::from_slice::<Layout>(input)
        .map_err(|error| error.to_string())
        .and_then(|layout| {
            if layout.items.len().checked_mul(4) != Some(output.len()) {
                return Err("Auto Layout frame count does not match the view hierarchy.".into());
            }
            layout.solve()
        });
    match result {
        Ok(frames) => {
            let (output, _) = output.as_chunks_mut::<4>();
            for (destination, frame) in output.iter_mut().zip(frames) {
                *destination = frame;
            }
            0
        }
        Err(message) => {
            let length = message.len().min(error.len() - 1);
            error[..length].copy_from_slice(&message.as_bytes()[..length]);
            error[length] = 0;
            -1
        }
    }
}

#[cfg(test)]
mod tests {
    use super::Layout;
    use serde_json::{Value, json};

    fn required(item: usize, attribute: &str, constant: f64) -> Value {
        json!({
            "first": { "item": item, "attribute": attribute },
            "relation": "equal", "priority": 1000, "multiplier": 1, "constant": constant
        })
    }

    fn solve(items: Value, constraints: Vec<Value>) -> Result<Vec<[f64; 4]>, String> {
        serde_json::from_value::<Layout>(json!({ "items": items, "constraints": constraints }))
            .expect("the test layout should decode")
            .solve()
    }

    #[test]
    fn solves_anchors_across_nested_views_and_returns_parent_relative_frames() {
        let items = json!([
            {"fixed":true, "frame":[0,0,320,420]},
            {"parent":0, "fixed":false, "frame":[0,0,0,0]},
            {"parent":1, "fixed":true, "frame":[6,8,40,22]},
            {"parent":0, "fixed":false, "frame":[0,0,0,0]},
        ]);
        let constraints = vec![
            required(1, "leading", 20.0),
            required(1, "top", 30.0),
            required(1, "width", 250.0),
            required(1, "height", 90.0),
            json!({
                "first":{"item":3,"attribute":"leading"}, "second":{"item":2,"attribute":"trailing"},
                "relation":"equal","priority":1000,"multiplier":1,"constant":5
            }),
            json!({
                "first":{"item":3,"attribute":"top"}, "second":{"item":2,"attribute":"bottom"},
                "relation":"equal","priority":1000,"multiplier":1,"constant":4
            }),
            json!({
                "first":{"item":3,"attribute":"width"}, "second":{"item":1,"attribute":"width"},
                "relation":"equal","priority":1000,"multiplier":0.5,"constant":-5
            }),
            required(3, "height", 44.0),
        ];
        let frames = solve(items, constraints).expect("the sibling anchors should resolve");
        assert_eq!(frames[1], [20.0, 30.0, 250.0, 90.0]);
        assert_eq!(frames[2], [6.0, 8.0, 40.0, 22.0]);
        assert_eq!(frames[3], [71.0, 64.0, 120.0, 44.0]);
    }

    #[test]
    fn intrinsic_size_uses_the_label_font_and_preserves_unstyled_height() {
        let mut items = json!([
            {"fixed": true, "frame": [0, 0, 320, 420]},
            {
                "parent": 0, "fixed": false, "frame": [0, 0, 0, 0],
                "intrinsic": {
                    "label": "Open studio", "padding": 0, "minimumWidth": 1, "height": 30,
                    "hugging": [250, 250], "compression": [750, 750]
                }
            }
        ]);
        let unstyled = solve(items.clone(), vec![]).unwrap()[1];
        items[1]["intrinsic"]["font"] = json!({"size": 36, "weight": 600});
        let styled = solve(items, vec![]).unwrap()[1];
        assert_eq!(unstyled[3], 30.0);
        assert!(styled[2] > unstyled[2] && styled[3] > unstyled[3]);
    }

    #[test]
    fn optional_constraints_respect_priority_and_required_inequalities() {
        let items = json!([
            {"fixed":true, "frame":[0,0,320,420]},
            {"parent":0, "fixed":false, "frame":[20,30,0,44]},
        ]);
        let mut width_limit = required(1, "width", 120.0);
        width_limit["relation"] = json!("atMost");
        let mut upper_priority = required(1, "width", 155.0);
        upper_priority["priority"] = json!(900);
        let mut lower_priority = required(1, "width", 90.0);
        lower_priority["priority"] = json!(899);
        let mut constraints = vec![width_limit, upper_priority];
        constraints.extend(std::iter::repeat_n(lower_priority, 4));

        let frames = solve(items, constraints).expect("the optional widths should be optimized");
        assert_eq!(frames[1], [20.0, 30.0, 120.0, 44.0]);
    }

    #[test]
    fn reports_the_identifier_of_a_conflicting_required_constraint() {
        let items = json!([
            {"fixed":true, "frame":[0,0,320,420]},
            {"parent":0, "fixed":false, "frame":[20,30,0,44]},
        ]);
        let mut already_installed = required(1, "width", 110.0);
        already_installed["identifier"] = json!("guest-width");
        let mut unrelated = required(1, "height", 50.0);
        unrelated["identifier"] = json!("guest-height");
        let error = solve(
            items,
            vec![already_installed, unrelated, required(1, "width", 120.0)],
        )
        .unwrap_err();
        assert_eq!(
            error,
            "Conflicting required Auto Layout constraints: guest-width, #3."
        );
    }
}
