use skrifa::{
    FontRef, MetadataProvider,
    instance::{LocationRef, Size},
};

pub mod constraints;

pub const LABEL_FONT: &[u8] = include_bytes!("../../assets/AtkinsonHyperlegible-Regular.ttf");
pub const LABEL_SIZE: f32 = 22.0;

pub fn label_width(font: &FontRef<'_>, label: &str) -> f64 {
    let advances = font.glyph_metrics(Size::new(LABEL_SIZE), LocationRef::default());
    let charmap = font.charmap();
    label
        .chars()
        .map(|character| {
            advances
                .advance_width(charmap.map(character).unwrap_or_default())
                .unwrap_or(0.0)
        })
        .map(f64::from)
        .sum()
}
