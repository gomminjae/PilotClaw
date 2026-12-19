pub use pilotclaw_layout::bitmap::{decode, format};
use serde::Serialize;
use std::{
    collections::{BTreeMap, BTreeSet},
    path::Path,
};

pub type ImageResources = BTreeMap<String, ImageResource>;

pub fn bitmap_name(id: u32) -> String {
    format!("pilotclaw:bitmap/{id}")
}

pub enum ImageResource {
    Raster(Raster),
    Unavailable(String),
}

#[derive(Clone, Copy)]
pub struct Raster {
    pub pixels: (u32, u32),
    /// Catalog entries have exact names and a size in points independent of texture pixels.
    pub catalog_size: Option<(f64, f64)>,
}

impl Raster {
    pub fn logical_size(&self) -> (f64, f64) {
        self.catalog_size
            .unwrap_or((f64::from(self.pixels.0), f64::from(self.pixels.1)))
    }
}

#[derive(Serialize)]
pub struct NamedImage<'a> {
    path: &'a str,
    width: f64,
    height: f64,
    scale: f64,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    variants: Vec<NamedImage<'a>>,
}

impl<'a> NamedImage<'a> {
    pub fn add_variant(&mut self, path: &'a str, (width, height): (f64, f64), scale: u8) {
        self.variants.push(Self {
            path,
            width,
            height,
            scale: f64::from(scale),
            variants: Vec::new(),
        });
    }
}

pub fn named_images(images: &ImageResources) -> BTreeMap<String, NamedImage<'_>> {
    named_images_with_prefix(images, "Resources/")
}

pub fn named_images_with_prefix<'a>(
    images: &'a ImageResources,
    prefix: &str,
) -> BTreeMap<String, NamedImage<'a>> {
    let mut names = BTreeSet::new();
    for (key, resource) in images.range(prefix.to_owned()..) {
        let Some(name) = key.strip_prefix(prefix) else {
            break;
        };
        let ImageResource::Raster(raster) = resource else {
            continue;
        };
        names.insert(name.to_owned());
        if raster.catalog_size.is_none() && format(Path::new(name)).is_some() {
            names.insert(
                Path::new(name)
                    .with_extension("")
                    .to_string_lossy()
                    .into_owned(),
            );
        }
    }
    names
        .into_iter()
        .filter_map(|name| {
            let (path, (width, height)) = resolve(images, &format!("{prefix}{name}")).ok()?;
            let Some(ImageResource::Raster(image)) = images.get(path) else {
                return None;
            };
            let scale = f64::from(image.pixels.0) / width;
            Some((
                name,
                NamedImage {
                    path,
                    width,
                    height,
                    scale,
                    variants: Vec::new(),
                },
            ))
        })
        .collect()
}

pub(crate) fn resolve<'a>(
    images: &'a ImageResources,
    name: &str,
) -> Result<(&'a str, (f64, f64)), String> {
    if let Some((key, resource)) = images.get_key_value(name) {
        return match resource {
            ImageResource::Raster(image) => Ok((key, image.logical_size())),
            ImageResource::Unavailable(error) => Err(error.clone()),
        };
    }
    let prefix = format!("{name}.");
    let mut matches = images
        .range(prefix.clone()..)
        .take_while(|(key, _)| key.starts_with(&prefix))
        .filter_map(|(key, resource)| match resource {
            ImageResource::Raster(raster) if raster.catalog_size.is_none() => {
                let ext = &key[prefix.len()..];
                ["png", "jpg", "jpeg"]
                    .iter()
                    .any(|kind| ext.eq_ignore_ascii_case(kind))
                    .then_some((key, raster))
            }
            _ => None,
        });
    if let Some((key, image)) = matches.next() {
        if matches.next().is_some() {
            return Err(format!(
                "Image {name:?} is ambiguous. Include its extension."
            ));
        }
        return Ok((key, image.logical_size()));
    }
    Err(format!(
        "Image {name:?} is missing or unsupported. Check the target's asset catalogs or the app's Resources directory."
    ))
}
