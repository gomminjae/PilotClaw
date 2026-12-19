use super::{Element, Proposal};
use crate::raster::{ImageResource, Raster};
use pilotclaw_layout::text::FontResources;
use serde::Deserialize;
use std::{collections::BTreeMap, slice, sync::OnceLock};

#[derive(Deserialize)]
struct FittingRequest {
    root: Element,
    width: Option<f64>,
    height: Option<f64>,
    images: BTreeMap<String, (f64, f64)>,
}

fn fonts() -> &'static FontResources {
    static FONTS: OnceLock<FontResources> = OnceLock::new();
    FONTS.get_or_init(|| {
        let mut fonts = FontResources::default();
        if let Ok(entries) = std::fs::read_dir("/PilotClawFonts") {
            let mut paths: Vec<_> = entries.flatten().map(|entry| entry.path()).collect();
            paths.sort_unstable();
            for path in paths {
                if let Ok(bytes) = std::fs::read(path) {
                    // The CLI validates each bundled font while preparing the app.
                    let _ = fonts.register(bytes);
                }
            }
        }
        fonts
    })
}

#[unsafe(no_mangle)]
unsafe extern "C" fn pilotclaw_layout_fit(input: *const u8, length: usize, size: *mut f64) -> i32 {
    if input.is_null() || size.is_null() {
        return -1;
    }
    // The Swift caller owns the request bytes and reserves two output doubles.
    let Ok(FittingRequest {
        root,
        width,
        height,
        images,
    }) = serde_json::from_slice(unsafe { slice::from_raw_parts(input, length) })
    else {
        return -1;
    };
    let images = images
        .into_iter()
        .map(|(path, size)| {
            (
                path,
                ImageResource::Raster(Raster {
                    pixels: (0, 0),
                    catalog_size: Some(size),
                }),
            )
        })
        .collect();
    let Ok(layout) = root.measure(Proposal {
        width,
        height,
        images: &images,
        fonts: fonts(),
        stack_axis: None,
        foreground: None,
    }) else {
        return -1;
    };
    if !layout.width.is_finite() || !layout.height.is_finite() {
        return -1;
    }
    unsafe { slice::from_raw_parts_mut(size, 2) }.copy_from_slice(&[layout.width, layout.height]);
    0
}
