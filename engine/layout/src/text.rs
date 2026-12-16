use std::{
    borrow::Cow,
    collections::BTreeMap,
    sync::{Arc, LazyLock},
};

use rustybuzz::{Face, UnicodeBuffer, Variation, ttf_parser::Tag};
use serde::Deserialize;
use skrifa::{FontRef, MetadataProvider, string::StringId};
use unicode_normalization::{UnicodeNormalization, is_nfc};
use unicode_script::{Script, UnicodeScript};
use unicode_segmentation::UnicodeSegmentation;

mod lines;
pub use lines::{TextConstraints, TextSpan, shape_text};

pub const LABEL_SIZE: f32 = 22.0;

#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum LabelFont {
    Atkinson,
    System,
    Hangul,
    Bundled(usize),
}

impl LabelFont {
    pub const BUILT_IN: [Self; 3] = [Self::Atkinson, Self::System, Self::Hangul];

    pub fn built_in_data(self) -> Option<&'static [u8]> {
        Some(match self {
            Self::Atkinson => include_bytes!("../../assets/AtkinsonHyperlegible-Regular.ttf"),
            Self::System => include_bytes!("../../assets/AtkinsonHyperlegibleNext-Variable.ttf"),
            Self::Hangul => include_bytes!("../../assets/PilotClawHangul-Regular.ttf"),
            Self::Bundled(_) => return None,
        })
    }

    fn built_in_face(self) -> Face<'static> {
        static FACES: LazyLock<[Face<'static>; 3]> = LazyLock::new(|| {
            LabelFont::BUILT_IN.map(|font| {
                Face::from_slice(font.built_in_data().expect("built-in face"), 0)
                    .expect("valid bundled font")
            })
        });
        FACES[match self {
            Self::Atkinson => 0,
            Self::System => 1,
            Self::Hangul => 2,
            Self::Bundled(_) => unreachable!("app font faces come from the registry"),
        }]
        .clone()
    }
}

#[derive(Default)]
pub struct FontResources {
    files: Vec<Arc<Vec<u8>>>,
    names: BTreeMap<String, (usize, Vec<Variation>)>,
}

impl FontResources {
    pub fn register(&mut self, data: Vec<u8>) -> Result<LabelFont, String> {
        let font = FontRef::new(&data).map_err(|error| format!("Invalid font: {error}"))?;
        if Face::from_slice(&data, 0).is_none() {
            return Err("Font could not be loaded for text shaping.".into());
        }
        let name = |id| {
            font.localized_strings(id)
                .english_or_first()
                .map(|s| s.to_string())
        };
        let base = name(StringId::POSTSCRIPT_NAME).ok_or("Font has no PostScript name.")?;
        let mut names = BTreeMap::from([(base, Vec::new())]);
        let axes = font.axes();
        for instance in font.named_instances().iter() {
            let Some(alias) = instance.postscript_name_id().and_then(name) else {
                continue;
            };
            let variations = axes
                .iter()
                .zip(instance.user_coords())
                .map(|(axis, value)| Variation {
                    tag: Tag::from_bytes(&axis.tag().into_bytes()),
                    value,
                })
                .collect();
            names.insert(alias, variations);
        }
        if let Some(duplicate) = names.keys().find(|name| self.names.contains_key(*name)) {
            return Err(format!(
                "Multiple bundled fonts define PostScript name {duplicate:?}."
            ));
        }
        let index = self.files.len();
        self.files.push(Arc::new(data));
        self.names.extend(
            names
                .into_iter()
                .map(|(name, settings)| (name, (index, settings))),
        );
        Ok(LabelFont::Bundled(index))
    }

    pub fn data(&self, font: LabelFont) -> Option<Arc<Vec<u8>>> {
        let LabelFont::Bundled(index) = font else {
            return None;
        };
        self.files.get(index).cloned()
    }

    pub fn names(&self) -> impl Iterator<Item = &str> {
        self.names.keys().map(String::as_str)
    }

    fn face(&self, name: &str) -> Option<(LabelFont, Face<'_>)> {
        let (index, settings) = self.names.get(name)?;
        let mut face = Face::from_slice(&self.files[*index], 0)?;
        face.set_variations(settings);
        Some((LabelFont::Bundled(*index), face))
    }
}

#[derive(Clone, Deserialize, PartialEq)]
pub struct LabelStyle {
    pub size: f32,
    pub name: Option<String>,
    pub weight: Option<u16>,
}

#[derive(Default)]
pub struct ShapedLabel {
    pub advance: f64,
    pub height: f64,
    pub baseline_offset: f64,
    pub size: f32,
    pub runs: Vec<GlyphRun>,
}

pub struct GlyphRun {
    pub size: f32,
    pub font: LabelFont,
    pub coordinates: Vec<i16>,
    pub glyphs: Vec<PositionedGlyph>,
}

pub struct PositionedGlyph {
    pub id: u32,
    pub x: f64,
    pub y: f64,
}

pub fn shape_label(label: &str) -> ShapedLabel {
    shape_with_style(label, None, None)
}

pub fn shape_with_style(
    label: &str,
    style: Option<&LabelStyle>,
    fonts: Option<&FontResources>,
) -> ShapedLabel {
    let primary = if style.is_some() {
        LabelFont::System
    } else {
        LabelFont::Atkinson
    };
    let mut system = primary.built_in_face();
    let mut custom = style.and_then(|style| fonts?.face(style.name.as_deref()?));
    if let Some(weight) = style.and_then(|style| style.weight) {
        let weight = Variation {
            tag: Tag::from_bytes(b"wght"),
            value: f32::from(weight),
        };
        system.set_variations(&[weight]);
        if let Some((_, face)) = &mut custom {
            face.set_variations(&[weight]);
        }
    }
    let hangul = LabelFont::Hangul.built_in_face();
    let mut faces = Vec::with_capacity(3);
    if let Some((key, face)) = &custom {
        faces.push((*key, face));
    }
    faces.extend([(primary, &system), (LabelFont::Hangul, &hangul)]);

    let size = style
        .map(|style| style.size)
        .filter(|size| size.is_finite() && *size > 0.0)
        .unwrap_or(LABEL_SIZE);
    let mut shaped = ShapedLabel {
        size,
        ..ShapedLabel::default()
    };
    let mut ascent = 0.0f64;
    let mut descent = 0.0f64;
    let mut line_gap = 0.0f64;
    let mut emit = |index: usize, sample: &str| {
        let (font, face) = faces[index];
        let scale = f64::from(size) / f64::from(face.units_per_em());
        ascent = ascent.max(f64::from(face.ascender()) * scale);
        descent = descent.max(-f64::from(face.descender()) * scale);
        line_gap = line_gap.max(f64::from(face.line_gap()) * scale);
        shaped.push_run(font, face, scale, sample);
    };

    // Check the cmap after canonical composition so decomposed text can use the same face.
    let text: Cow<'_, str> = if is_nfc(label) {
        Cow::Borrowed(label)
    } else {
        Cow::Owned(label.nfc().collect())
    };
    let mut start = 0;
    let mut run_font = 0;
    let mut run_script = None;

    for (offset, cluster) in text.grapheme_indices(true) {
        let font = font_for_cluster(cluster, &faces);
        let script = cluster
            .chars()
            .map(|character| character.script())
            .find(|script| !matches!(script, Script::Common | Script::Inherited | Script::Unknown));
        let script_changes = matches!((run_script, script), (Some(a), Some(b)) if a != b);
        if font != run_font || script_changes {
            if offset > start {
                emit(run_font, &text[start..offset]);
            }
            start = offset;
            run_font = font;
            run_script = None;
        }
        run_script = run_script.or(script);
    }
    emit(run_font, &text[start..]);
    shaped.height = if style.is_none() {
        30.0
    } else {
        (ascent + descent + line_gap).ceil().max(1.0)
    };
    shaped.baseline_offset = if style.is_none() {
        f64::from(system.ascender() + system.descender()) * f64::from(size)
            / (2.0 * f64::from(system.units_per_em()))
    } else {
        (ascent - descent) / 2.0
    };
    shaped
}

fn font_for_cluster(cluster: &str, faces: &[(LabelFont, &Face<'_>)]) -> usize {
    // Keep bases and their marks together, even when a mark has no fallback glyph.
    let base = cluster.chars().next();
    let mut base_face = None;
    for (index, (_, face)) in faces.iter().enumerate() {
        if cluster
            .chars()
            .all(|character| face.glyph_index(character).is_some())
        {
            return index;
        }
        if base_face.is_none() && base.is_some_and(|base| face.glyph_index(base).is_some()) {
            base_face = Some(index);
        }
    }
    base_face.unwrap_or(0)
}

impl ShapedLabel {
    fn push_run(&mut self, font: LabelFont, face: &Face<'_>, scale: f64, text: &str) {
        if text.is_empty() {
            return;
        }
        let mut buffer = UnicodeBuffer::new();
        buffer.push_str(text);
        buffer.guess_segment_properties();
        let shaped = rustybuzz::shape(face, &[], buffer);
        let mut pen = 0.0;
        let glyphs = shaped
            .glyph_infos()
            .iter()
            .zip(shaped.glyph_positions())
            .map(|(glyph, position)| {
                let positioned = PositionedGlyph {
                    id: glyph.glyph_id,
                    x: self.advance + (pen + f64::from(position.x_offset)) * scale,
                    // Font coordinates increase upwards from the baseline.
                    y: -f64::from(position.y_offset) * scale,
                };
                pen += f64::from(position.x_advance);
                positioned
            })
            .collect();
        self.runs.push(GlyphRun {
            size: self.size,
            font,
            coordinates: face
                .variation_coordinates()
                .iter()
                .map(|coordinate| coordinate.get())
                .collect(),
            glyphs,
        });
        self.advance += pen * scale;
    }
}
