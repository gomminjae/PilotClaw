use serde::Deserialize;

use crate::{Bounds, Node, Role, Scene};

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", rename_all_fields = "camelCase")]
enum Element {
    Text {
        id: u32,
        label: String,
        ink: Option<[u8; 3]>,
    },
    Button {
        id: u32,
        label: String,
        enabled: bool,
        accessibility_label: Option<String>,
    },
    Toggle {
        id: u32,
        label: String,
        checked: bool,
        enabled: bool,
        accessibility_label: Option<String>,
    },
    TextField {
        id: u32,
        label: String,
        value: String,
        enabled: bool,
        accessibility_label: Option<String>,
    },
    Stack {
        axis: Axis,
        alignment: Alignment,
        spacing: i32,
        children: Vec<Element>,
    },
    Padding {
        top: i32,
        bottom: i32,
        leading: i32,
        trailing: i32,
        child: Box<Element>,
    },
    Scroll {
        child: Box<Element>,
    },
    Fill {
        id: u32,
        rgba: [u8; 4],
    },
    Positioned {
        width: f64,
        height: f64,
        children: Vec<PositionedElement>,
    },
}

#[derive(Deserialize)]
struct PositionedElement {
    x: f64,
    y: f64,
    width: f64,
    height: f64,
    element: Element,
}

#[derive(Clone, Copy, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
enum Axis {
    Vertical,
    Horizontal,
}

#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "camelCase")]
enum Alignment {
    Start,
    Center,
    End,
}

struct Layout {
    width: f64,
    height: f64,
    content: Content,
}

enum Content {
    Leaf(Node),
    Group(Vec<(f64, f64, Layout)>),
}

pub(super) fn layout(json: &str, width: u16, height: u16) -> Result<Scene, String> {
    let root = serde_json::from_str(json).map_err(|error| error.to_string())?;
    let (root, scrolls) = match root {
        Element::Scroll { child } => (*child, true),
        other => (other, false),
    };
    let full_width = f64::from(width);
    let full_height = f64::from(height);
    let layout = root.measure(full_width)?;
    let mut nodes = Vec::new();
    let left = ((full_width - layout.width) / 2.0).max(0.0);
    let top = if scrolls {
        0.0
    } else {
        ((full_height - layout.height) / 2.0).max(0.0)
    };
    let scroll_limit = if scrolls {
        (layout.height - full_height).max(0.0)
    } else {
        0.0
    };
    layout.place(left, top, &mut nodes);
    Ok(Scene {
        nodes,
        scroll_limit,
    })
}

impl Element {
    fn measure(self, available: f64) -> Result<Layout, String> {
        Ok(match self {
            Self::Text { id, label, ink } => {
                let mut node = Node::new(id, label, Role::Text, false);
                node.ink = ink;
                leaf(node, available)
            }
            Self::Button {
                id,
                label,
                enabled,
                accessibility_label,
            } => {
                let mut node = Node::new(id, label, Role::Button, enabled);
                node.accessibility_label = accessibility_label;
                leaf(node, available)
            }
            Self::Toggle {
                id,
                label,
                checked,
                enabled,
                accessibility_label,
            } => {
                let mut node = Node::new(id, label, Role::Toggle, enabled);
                node.checked = Some(checked);
                node.accessibility_label = accessibility_label;
                leaf(node, available)
            }
            Self::TextField {
                id,
                label,
                value,
                enabled,
                accessibility_label,
            } => {
                let mut node = Node::new(id, label, Role::TextField, enabled);
                node.value = Some(value);
                node.accessibility_label = accessibility_label;
                leaf(node, available)
            }
            Self::Padding {
                top,
                bottom,
                leading,
                trailing,
                child,
            } => {
                let [top, bottom, leading, trailing] =
                    [top, bottom, leading, trailing].map(f64::from);
                let child = child.measure((available - leading - trailing).max(0.0))?;
                Layout {
                    width: (child.width + leading + trailing).max(0.0).min(available),
                    height: (child.height + top + bottom).max(0.0),
                    content: Content::Group(vec![(leading, top, child)]),
                }
            }
            Self::Stack {
                axis,
                alignment,
                spacing,
                children,
            } => {
                let gap = f64::from(spacing.max(0));
                let count = children.len().max(1) as f64;
                let limit = if axis == Axis::Horizontal {
                    ((available - gap * (count - 1.0)) / count).max(0.0)
                } else {
                    available
                };
                let children = children.into_iter().map(|child| child.measure(limit));
                stack(children.collect::<Result<_, _>>()?, axis, alignment, gap)
            }
            Self::Scroll { .. } => {
                return Err("ScrollView must be the outermost layout container.".into());
            }
            Self::Fill {
                id,
                rgba: [r, g, b, alpha],
            } => {
                let mut node = Node::new(id, String::new(), Role::Decoration, false);
                node.rgb = [r, g, b];
                node.alpha = Some(alpha);
                node.label = None;
                leaf(node, available)
            }
            Self::Positioned {
                width,
                height,
                children,
            } => {
                let mut placed = Vec::with_capacity(children.len());
                for child in children {
                    let mut layout = child.element.measure(child.width)?;
                    layout.width = child.width;
                    layout.height = child.height;
                    placed.push((child.x, child.y, layout));
                }
                Layout {
                    width,
                    height,
                    content: Content::Group(placed),
                }
            }
        })
    }
}

fn leaf(mut node: Node, available: f64) -> Layout {
    node.shape_label();
    let advance = node.shaped_label.advance;
    let (width, height) = match node.role {
        Role::Text => (advance.max(1.0), 30.0),
        Role::Toggle | Role::TextField => (available, 44.0),
        _ => ((advance + 24.0).max(44.0), 44.0),
    };
    Layout {
        width: width.min(available),
        height,
        content: Content::Leaf(node),
    }
}

fn stack(children: Vec<Layout>, axis: Axis, alignment: Alignment, gap: f64) -> Layout {
    let vertical = axis == Axis::Vertical;
    let cross_size = |child: &Layout| if vertical { child.width } else { child.height };
    let cross = children.iter().map(cross_size).fold(0.0, f64::max);
    let mut offset = 0.0;
    let mut placed = Vec::with_capacity(children.len());
    for child in children {
        let remaining = cross - cross_size(&child);
        let cross_offset = match alignment {
            Alignment::Start => 0.0,
            Alignment::Center => remaining / 2.0,
            Alignment::End => remaining,
        };
        let (x, y, size) = if vertical {
            (cross_offset, offset, child.height)
        } else {
            (offset, cross_offset, child.width)
        };
        placed.push((x, y, child));
        offset += size + gap;
    }
    let along = (offset - gap).max(0.0);
    let (width, height) = if vertical {
        (cross, along)
    } else {
        (along, cross)
    };
    Layout {
        width,
        height,
        content: Content::Group(placed),
    }
}

impl Layout {
    fn place(self, left: f64, top: f64, nodes: &mut Vec<Node>) {
        match self.content {
            Content::Leaf(mut node) if self.width > 0.0 && self.height > 0.0 => {
                node.bounds = Bounds {
                    left,
                    top,
                    right: left + self.width,
                    bottom: top + self.height,
                };
                nodes.push(node);
            }
            Content::Leaf(_) => {}
            Content::Group(children) => {
                for (x, y, child) in children {
                    child.place(left + x, top + y, nodes);
                }
            }
        }
    }
}
