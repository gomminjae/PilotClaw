use std::ops::Range;

use serde::Deserialize;
use unicode_linebreak::{BreakOpportunity, linebreaks};
use unicode_segmentation::UnicodeSegmentation;

use super::{FontResources, LabelStyle, ShapedLabel, shape_with_style};

#[derive(Clone, Deserialize)]
pub struct TextSpan {
    pub text: String,
    pub font: Option<LabelStyle>,
}

pub struct TextConstraints {
    pub width: Option<f64>,
    pub height: Option<f64>,
    pub line_limit: Option<usize>,
}

pub fn shape_text(
    label: &str,
    spans: &[TextSpan],
    font: Option<&LabelStyle>,
    fonts: &FontResources,
    constraints: TextConstraints,
) -> ShapedLabel {
    let mut offset = 0;
    let mut styles: Vec<(Range<usize>, Option<&LabelStyle>)> = Vec::new();
    for span in spans {
        let Some(remaining) = label[offset..].strip_prefix(&span.text) else {
            break;
        };
        let end = label.len() - remaining.len();
        if end > offset {
            let style = span.font.as_ref().or(font);
            if let Some((range, _)) = styles.last_mut().filter(|(_, previous)| *previous == style) {
                range.end = end;
            } else {
                styles.push((offset..end, style));
            }
        }
        offset = end;
    }
    if offset != label.len() {
        styles.clear();
    }
    let shaper = LineShaper {
        label,
        styles,
        font,
        fonts,
    };
    shaper.layout(constraints)
}

struct LineShaper<'a> {
    label: &'a str,
    styles: Vec<(Range<usize>, Option<&'a LabelStyle>)>,
    font: Option<&'a LabelStyle>,
    fonts: &'a FontResources,
}

impl LineShaper<'_> {
    fn layout(&self, constraints: TextConstraints) -> ShapedLabel {
        if self.label.is_empty() {
            return self.shape(0..0, false);
        }
        let mut lines = Vec::new();
        let mut last_range = 0..0;
        let mut height = 0.0;
        let mut paragraph_start = 0;
        let paragraph_ends = linebreaks(self.label)
            .filter_map(|(end, kind)| (kind == BreakOpportunity::Mandatory).then_some(end))
            .chain(self.label.ends_with(hard_break).then_some(self.label.len()));
        'paragraphs: for end in paragraph_ends {
            let paragraph = self.label[paragraph_start..end].trim_end_matches(hard_break);
            let paragraph_end = paragraph_start + paragraph.len();
            let mut start = paragraph_start;
            let graphemes: Vec<_> = paragraph
                .grapheme_indices(true)
                .map(|(index, grapheme)| paragraph_start + index + grapheme.len())
                .collect();
            let breaks: Vec<_> = linebreaks(paragraph)
                .map(|(offset, _)| paragraph_start + offset)
                .filter(|end| graphemes.binary_search(end).is_ok())
                .collect();
            loop {
                let end =
                    self.line_end(start, paragraph_end, &breaks, &graphemes, constraints.width);
                let range = self.visible_range(start..end);
                let line = self.shape(range.clone(), false);
                if !lines.is_empty()
                    && (constraints
                        .line_limit
                        .is_some_and(|limit| lines.len() >= limit)
                        || constraints
                            .height
                            .is_some_and(|limit| height + line.height > limit))
                {
                    lines.pop();
                    lines.push(self.truncate(last_range, constraints.width));
                    break 'paragraphs;
                }
                height += line.height;
                lines.push(line);
                last_range = range;
                if end == paragraph_end {
                    break;
                }
                start = end;
            }
            paragraph_start = end;
        }
        stack_lines(lines)
    }

    fn visible_range(&self, range: Range<usize>) -> Range<usize> {
        let text = self.label[range.clone()].trim_end_matches([' ', '\t']);
        range.start..range.start + text.len()
    }

    fn line_end(
        &self,
        start: usize,
        end: usize,
        breaks: &[usize],
        graphemes: &[usize],
        width: Option<f64>,
    ) -> usize {
        let Some(width) = width else { return end };
        if start == end {
            return end;
        }
        let fits = |end| self.shape(self.visible_range(start..end), false).advance <= width;
        let breaks = &breaks[breaks.partition_point(|offset| *offset <= start)..];
        if let Some(end) = last_fitting(breaks, fits) {
            return end;
        }
        let graphemes = &graphemes[graphemes.partition_point(|offset| *offset <= start)..];
        let word_end = breaks.first().copied().unwrap_or(end);
        let word = &graphemes[..graphemes.partition_point(|offset| *offset <= word_end)];
        last_fitting(word, fits)
            .or_else(|| word.first().copied())
            .unwrap_or(end)
    }

    fn truncate(&self, range: Range<usize>, width: Option<f64>) -> ShapedLabel {
        let full = self.shape(range.clone(), true);
        let Some(width) = width.filter(|width| full.advance > *width) else {
            return full;
        };
        let ends: Vec<_> = self.label[range.clone()]
            .grapheme_indices(true)
            .map(|(offset, grapheme)| range.start + offset + grapheme.len())
            .collect();
        let end = last_fitting(&ends, |end| {
            self.shape(self.visible_range(range.start..end), true)
                .advance
                <= width
        })
        .unwrap_or(range.start);
        self.shape(self.visible_range(range.start..end), true)
    }

    fn shape(&self, range: Range<usize>, ellipsis: bool) -> ShapedLabel {
        let style_start = self
            .styles
            .partition_point(|(span, _)| span.end <= range.start);
        let mut line = ShapedLabel::default();
        let mut marker_font = self
            .styles
            .get(style_start)
            .map_or(self.font, |(_, font)| *font);
        for (span, font) in &self.styles[style_start..] {
            if span.start >= range.end {
                break;
            }
            let start = range.start.max(span.start);
            let end = range.end.min(span.end);
            append_inline(
                &mut line,
                shape_with_style(&self.label[start..end], *font, Some(self.fonts)),
            );
            marker_font = *font;
        }
        if line.height == 0.0 {
            line = shape_with_style(&self.label[range], marker_font, Some(self.fonts));
        }
        if ellipsis {
            append_inline(
                &mut line,
                shape_with_style("…", marker_font, Some(self.fonts)),
            );
        }
        line
    }
}

fn hard_break(character: char) -> bool {
    matches!(
        character,
        '\n' | '\r' | '\u{b}' | '\u{c}' | '\u{85}' | '\u{2028}' | '\u{2029}'
    )
}

fn last_fitting(ends: &[usize], fits: impl Fn(usize) -> bool) -> Option<usize> {
    // Probe nearby breaks first. Narrow layouts never shape most of a long paragraph.
    let mut lower = 0;
    let mut upper = 1;
    while upper <= ends.len() && fits(ends[upper - 1]) {
        lower = upper;
        upper = upper.saturating_mul(2);
    }
    let upper = upper.min(ends.len());
    let count = lower + ends[lower..upper].partition_point(|end| fits(*end));
    count.checked_sub(1).map(|index| ends[index])
}

fn append_inline(line: &mut ShapedLabel, mut part: ShapedLabel) {
    if line.height == 0.0 {
        *line = part;
        return;
    }
    let ascent =
        (line.height / 2.0 + line.baseline_offset).max(part.height / 2.0 + part.baseline_offset);
    let descent =
        (line.height / 2.0 - line.baseline_offset).max(part.height / 2.0 - part.baseline_offset);
    for run in &mut part.runs {
        for glyph in &mut run.glyphs {
            glyph.x += line.advance;
        }
    }
    line.height = ascent + descent;
    line.baseline_offset = (ascent - descent) / 2.0;
    line.advance += part.advance;
    line.runs.append(&mut part.runs);
}

fn stack_lines(mut lines: Vec<ShapedLabel>) -> ShapedLabel {
    if lines.len() == 1 {
        return lines.remove(0);
    }
    let height = lines.iter().map(|line| line.height).sum::<f64>();
    let mut block = ShapedLabel {
        height,
        ..ShapedLabel::default()
    };
    let mut top = 0.0;
    for mut line in lines {
        let baseline = top + line.height / 2.0 + line.baseline_offset - height / 2.0;
        for run in &mut line.runs {
            for glyph in &mut run.glyphs {
                glyph.y += baseline;
            }
        }
        block.advance = block.advance.max(line.advance);
        block.runs.append(&mut line.runs);
        top += line.height;
    }
    block
}

#[cfg(test)]
mod tests {
    use super::*;

    fn lines(
        label: &str,
        width: Option<f64>,
        height: Option<f64>,
        limit: Option<usize>,
    ) -> ShapedLabel {
        shape_text(
            label,
            &[],
            None,
            &FontResources::default(),
            TextConstraints {
                width,
                height,
                line_limit: limit,
            },
        )
    }

    #[test]
    fn styles_share_a_baseline_and_keep_their_own_font_sizes() {
        let spans = [
            TextSpan {
                text: "Date: ".into(),
                font: None,
            },
            TextSpan {
                text: "2026".into(),
                font: Some(LabelStyle {
                    size: 32.0,
                    name: None,
                    weight: Some(600),
                    cascade: Vec::new(),
                }),
            },
        ];
        let fonts = FontResources::default();
        let prefix = shape_with_style("Date: ", None, Some(&fonts));
        let year = shape_with_style("2026", spans[1].font.as_ref(), Some(&fonts));
        let shaped = shape_text(
            "Date: 2026",
            &spans,
            None,
            &fonts,
            TextConstraints {
                width: None,
                height: None,
                line_limit: None,
            },
        );
        assert_eq!(shaped.advance, prefix.advance + year.advance);
        assert_eq!(
            shaped.runs.iter().map(|run| run.size).collect::<Vec<_>>(),
            [22.0, 32.0]
        );
        assert_eq!(
            shaped.runs[1].glyphs[0].x,
            prefix.advance + year.runs[0].glyphs[0].x
        );
        assert_eq!(shaped.runs[0].glyphs[0].y, shaped.runs[1].glyphs[0].y);
    }

    #[test]
    fn kerning_is_preserved_across_segments_with_the_same_style() {
        let spans = [
            TextSpan {
                text: "A".into(),
                font: None,
            },
            TextSpan {
                text: "V".into(),
                font: None,
            },
        ];
        let joined = shape_text(
            "AV",
            &spans,
            None,
            &FontResources::default(),
            TextConstraints {
                width: None,
                height: None,
                line_limit: None,
            },
        );
        let original = shape_with_style("AV", None, None);
        assert_eq!(joined.runs.len(), 1);
        assert_eq!(joined.advance, original.advance);
    }

    #[test]
    fn wrap_and_truncate_korean_without_changing_the_final_line_baseline() {
        let width = shape_with_style("가나다", None, None).advance + 0.01;
        let full = lines("가나다라마바사아", Some(width), None, None);
        let limited = lines("가나다라마바사아", Some(width), None, Some(2));
        assert_eq!(full.height, 90.0);
        assert_eq!(limited.height, 60.0);
        assert!(limited.advance <= width);
        let last = limited.runs.last().unwrap().glyphs.last().unwrap();
        let ellipsis = shape_with_style("…", None, None);
        assert_eq!(last.id, ellipsis.runs[0].glyphs[0].id);
        assert!(last.y > limited.runs[0].glyphs[0].y);
    }

    #[test]
    fn respects_offered_height_and_preserves_explicit_empty_lines() {
        let label = "First\r\n\nSecond\n";
        assert_eq!(lines(label, None, None, None).height, 120.0);
        assert_eq!(lines(label, None, Some(60.0), None).height, 60.0);
        assert_eq!(lines("First", None, None, Some(2)).height, 30.0);
        assert_eq!(lines("", None, None, None).height, 30.0);
    }

    #[test]
    fn a_narrow_offer_does_not_split_a_unicode_grapheme() {
        let single = lines("e\u{301}", None, None, None);
        let split = lines("e\u{301}e\u{301}", Some(1.0), None, None);
        assert_eq!(split.height, single.height * 2.0);
        assert_eq!(split.runs.len(), 2);
        for run in split.runs {
            assert_eq!(run.glyphs.len(), 1);
            assert_eq!(run.glyphs[0].id, single.runs[0].glyphs[0].id);
        }
    }
}
