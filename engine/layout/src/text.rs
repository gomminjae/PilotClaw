use std::{borrow::Cow, sync::LazyLock};

use rustybuzz::{Face, UnicodeBuffer};
use unicode_normalization::{UnicodeNormalization, is_nfc};
use unicode_script::{Script, UnicodeScript};
use unicode_segmentation::UnicodeSegmentation;

pub const LABEL_SIZE: f32 = 22.0;

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum LabelFont {
    Atkinson,
    Hangul,
}

impl LabelFont {
    pub const ALL: [Self; 2] = [Self::Atkinson, Self::Hangul];

    pub fn data(self) -> &'static [u8] {
        match self {
            Self::Atkinson => include_bytes!("../../assets/AtkinsonHyperlegible-Regular.ttf"),
            Self::Hangul => include_bytes!("../../assets/PilotClawHangul-Regular.ttf"),
        }
    }

    fn face(self) -> &'static Face<'static> {
        static FACES: LazyLock<[Face<'static>; 2]> = LazyLock::new(|| {
            LabelFont::ALL.map(|font| Face::from_slice(font.data(), 0).expect("valid bundled font"))
        });
        &FACES[self as usize]
    }
}

#[derive(Default)]
pub struct ShapedLabel {
    pub advance: f64,
    pub runs: Vec<GlyphRun>,
}

pub struct GlyphRun {
    pub font: LabelFont,
    pub glyphs: Vec<PositionedGlyph>,
}

pub struct PositionedGlyph {
    pub id: u32,
    pub x: f64,
    pub y: f64,
}

pub fn shape_label(label: &str) -> ShapedLabel {
    // Check the cmap after canonical composition so decomposed text can use the same face.
    let text: Cow<'_, str> = if is_nfc(label) {
        Cow::Borrowed(label)
    } else {
        Cow::Owned(label.nfc().collect())
    };
    let mut shaped = ShapedLabel::default();
    let mut start = 0;
    let mut run_font = LabelFont::Atkinson;
    let mut run_script = None;

    for (offset, cluster) in text.grapheme_indices(true) {
        let font = font_for_cluster(cluster);
        let script = cluster
            .chars()
            .map(|character| character.script())
            .find(|script| !matches!(script, Script::Common | Script::Inherited | Script::Unknown));
        let script_changes = matches!((run_script, script), (Some(a), Some(b)) if a != b);
        if font != run_font || script_changes {
            shaped.push_run(run_font, &text[start..offset]);
            start = offset;
            run_font = font;
            run_script = None;
        }
        run_script = run_script.or(script);
    }
    shaped.push_run(run_font, &text[start..]);
    shaped
}

fn font_for_cluster(cluster: &str) -> LabelFont {
    // Keep a base and its marks together. If neither face covers the entire cluster,
    // prefer the one that still draws the base.
    let covers = |font: LabelFont, character| font.face().glyph_index(character).is_some();
    LabelFont::ALL
        .into_iter()
        .find(|font| cluster.chars().all(|character| covers(*font, character)))
        .or_else(|| {
            let base = cluster.chars().next()?;
            LabelFont::ALL.into_iter().find(|font| covers(*font, base))
        })
        .unwrap_or(LabelFont::Atkinson)
}

impl ShapedLabel {
    fn push_run(&mut self, font: LabelFont, text: &str) {
        if text.is_empty() {
            return;
        }
        let face = font.face();
        let scale = f64::from(LABEL_SIZE) / f64::from(face.units_per_em());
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
        self.runs.push(GlyphRun { font, glyphs });
        self.advance += pen * scale;
    }
}
