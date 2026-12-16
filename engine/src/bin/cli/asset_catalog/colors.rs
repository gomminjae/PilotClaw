use super::{NamedColor, Result, metadata};
use serde::Deserialize;
use serde_json::Value;
use std::path::Path;

#[derive(Deserialize)]
struct ColorSet {
    colors: Vec<Variant>,
}

#[derive(Deserialize)]
#[serde(rename_all = "kebab-case")]
struct Variant {
    color: Option<Components>,
    idiom: Option<String>,
    display_gamut: Option<String>,
    #[serde(default)]
    appearances: Vec<Appearance>,
}

#[derive(Deserialize)]
struct Appearance {
    appearance: String,
    value: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "kebab-case")]
struct Components {
    color_space: Option<String>,
    components: Option<Rgba>,
}

#[derive(Deserialize)]
struct Rgba {
    red: Value,
    green: Value,
    blue: Value,
    alpha: Value,
}

pub(super) fn load(path: &Path) -> Result<Option<NamedColor>> {
    let Some(set) = metadata::<ColorSet>(path)? else {
        return Ok(None);
    };
    let mut slots = [None; 3];
    for variant in set.colors {
        let idiom = match variant.idiom.as_deref() {
            Some("iphone") => 1,
            Some("universal") | None => 0,
            _ => continue,
        };
        let gamut = match variant.display_gamut.as_deref() {
            Some("sRGB" | "srgb") => 2,
            None => 1,
            Some("display-P3" | "display-p3") => 0,
            _ => continue,
        };
        let slot = match variant.appearances.as_slice() {
            [] => 0,
            [Appearance { appearance, value }] if appearance == "luminosity" => {
                match value.as_str() {
                    "light" => 1,
                    "dark" => 2,
                    _ => continue,
                }
            }
            _ => continue,
        };
        let score = (idiom, gamut);
        if slots[slot].is_none_or(|(previous, _)| score > previous)
            && let Some(color) = variant.color.and_then(Components::to_srgb)
        {
            slots[slot] = Some((score, color));
        }
    }

    let [any, light, dark] = slots.map(|entry| entry.map(|(_, color)| color));
    let light = light.or(any).or(dark);
    Ok(light.map(|light| NamedColor {
        light,
        dark: dark.or(any).unwrap_or(light),
    }))
}

impl Components {
    fn to_srgb(self) -> Option<[u8; 4]> {
        let fields = self.components?;
        let mut rgb = [
            component(&fields.red)?,
            component(&fields.green)?,
            component(&fields.blue)?,
        ];
        if self.color_space.as_deref() == Some("display-p3") {
            rgb = display_p3(rgb);
        } else if !matches!(self.color_space.as_deref(), Some("srgb") | None) {
            return None;
        }
        let [r, g, b] = rgb.map(to_byte);
        Some([r, g, b, to_byte(component(&fields.alpha)?)])
    }
}

fn component(value: &Value) -> Option<f64> {
    let channel = if let Some(text) = value.as_str() {
        if let Some(hex) = text.strip_prefix("0x").or_else(|| text.strip_prefix("0X")) {
            f64::from(u8::from_str_radix(hex, 16).ok()?) / 255.0
        } else {
            text.parse().ok()?
        }
    } else {
        value.as_f64()?
    };
    (0.0..=1.0).contains(&channel).then_some(channel)
}

fn to_byte(channel: f64) -> u8 {
    (channel.clamp(0.0, 1.0) * 255.0).round() as u8
}

fn display_p3(rgb: [f64; 3]) -> [f64; 3] {
    let [r, g, b] = rgb.map(|channel| {
        if channel <= 0.04045 {
            channel / 12.92
        } else {
            ((channel + 0.055) / 1.055).powf(2.4)
        }
    });

    // Product of CSS Color 4's linear Display P3 to XYZ D65 and XYZ
    // D65 to linear sRGB matrices. The current canvas uses sRGB.
    [
        1.2249401763 * r - 0.2249401763 * g,
        -0.0420569547 * r + 1.0420569547 * g,
        -0.0196375546 * r - 0.0786360456 * g + 1.0982736001 * b,
    ]
    .map(|channel| {
        if channel <= 0.0031308 {
            12.92 * channel
        } else {
            1.055 * channel.powf(1.0 / 2.4) - 0.055
        }
    })
}
