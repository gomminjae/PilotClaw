use super::{
    NamedColor, PublishedImage, Result, StagedAssets, checked, image_prefix, raster, stage_raster,
};
mod colors;
use serde::{Deserialize, de::DeserializeOwned};
use serde_json::Value;
use std::{
    collections::{BTreeMap, HashMap},
    fs,
    io::{BufReader, ErrorKind},
    path::{Component, Path, PathBuf},
    process::Command,
};

#[derive(Deserialize)]
struct Group {
    #[serde(default)]
    properties: GroupProperties,
}

#[derive(Default, Deserialize)]
struct GroupProperties {
    #[serde(rename = "provides-namespace", default)]
    provides_namespace: bool,
}

#[derive(Deserialize)]
struct ImageSet {
    images: Vec<Variant>,
    #[serde(default)]
    properties: ImageProperties,
}

#[derive(Default, Deserialize)]
struct ImageProperties {
    #[serde(rename = "template-rendering-intent")]
    rendering_intent: Option<String>,
}

#[derive(Debug)]
struct SelectedImageSet {
    variants: Vec<(PathBuf, u8)>,
    template: bool,
}

#[derive(Deserialize)]
struct Variant {
    filename: Option<String>,
    idiom: Option<String>,
    scale: Option<String>,
    #[serde(default)]
    appearances: Vec<Value>,
    #[serde(default)]
    unassigned: bool,
    #[serde(flatten)]
    traits: HashMap<String, Value>,
}

impl Variant {
    fn rank(&self) -> Option<(u8, u8)> {
        let idiom = match self.idiom.as_deref() {
            Some("iphone") => 0,
            None | Some("universal") => 1,
            _ => return None,
        };
        let scale = match self.scale.as_deref() {
            None | Some("1x") => 1,
            Some("2x") => 2,
            Some("3x") => 3,
            _ => return None,
        };
        let supported_traits = self.traits.iter().all(|(name, value)| match name.as_str() {
            "color-space" => value == "srgb",
            "display-gamut" => value == "sRGB",
            "language-direction" => value == "left-to-right",
            "memory"
            | "graphics-feature-set"
            | "screen-width"
            | "width-class"
            | "height-class"
            | "subtype"
            | "locale" => false,
            _ => true,
        });
        (self.appearances.is_empty() && !self.unassigned && supported_traits)
            .then_some((idiom, scale))
    }
}

#[derive(Default)]
struct CatalogSets {
    images: BTreeMap<String, PathBuf>,
    colors: BTreeMap<String, PathBuf>,
}

pub(super) fn stage(
    root: &Path,
    bundles: &BTreeMap<PathBuf, Vec<PathBuf>>,
    scratch: &Path,
) -> Result<StagedAssets> {
    let mut staged = StagedAssets::default();
    let mut renderer = None;
    let mut index = 0;
    for (bundle, catalogs) in bundles {
        let mut sets = CatalogSets::default();
        for catalog in catalogs {
            collect_sets(&root.join(catalog), "", &mut sets)?;
        }
        let colors = staged.colors.entry(bundle.clone()).or_default();
        for (name, set) in sets.colors {
            if let Some(color) = colors::load(&set)? {
                colors.insert(name, color);
            }
        }
        let prefix = image_prefix(bundle);
        for (asset, set) in sets.images {
            let name = format!("{prefix}{asset}");
            let mut failure = None;
            match select_variants(&set)? {
                Ok(selection) => {
                    for (source, scale) in selection.variants {
                        match stage_variant(&source, &name, scale, index, scratch, &mut renderer) {
                            Ok((image, resource, published)) => {
                                if selection.template {
                                    staged.template_images.insert(resource.clone());
                                }
                                staged
                                    .resources
                                    .entry(name.clone())
                                    .or_insert(raster::ImageResource::Raster(image));
                                staged
                                    .resources
                                    .insert(resource, raster::ImageResource::Raster(image));
                                staged.manifest.push(published);
                            }
                            Err(error) => {
                                failure.get_or_insert_with(|| error.to_string());
                            }
                        }
                    }
                }
                Err(reason) => failure = Some(reason),
            }
            if let Some(reason) = failure
                && !staged.resources.contains_key(&name)
            {
                let entry = set.strip_prefix(root)?.display();
                let error = format!("Xcode image {asset:?} ({entry}): {reason}");
                let (image, published) = unavailable(name.clone(), error);
                staged.resources.insert(name, image);
                staged.manifest.push(published);
            }
            index += 1;
        }
    }
    Ok(staged)
}

fn stage_variant(
    source: &Path,
    name: &str,
    scale: u8,
    index: usize,
    scratch: &Path,
    renderer: &mut Option<PathBuf>,
) -> Result<(raster::Raster, String, PublishedImage)> {
    let extension = source
        .extension()
        .and_then(|part| part.to_str())
        .ok_or("Selected asset is missing its filename extension.")?;
    let resource = format!("pilotclaw:catalog/{index}/{scale}");
    let filename = format!("CatalogImages/{index}-{scale}");
    let (image, path, scale) = if is_pdf(source) {
        // Pre-render at Retina resolution for the canvas, preserving the PDF's exact point size.
        let scale = 3;
        let path = format!("{filename}.png");
        let output = scratch.join(&path);
        let image = stage_pdf(source, &output, scale, scratch, renderer)?;
        (image, path, scale)
    } else {
        let path = format!("{filename}.{extension}");
        let image = stage_raster(source, &scratch.join(&path), Some(scale))?;
        (image, path, scale)
    };
    Ok((
        image,
        resource.clone(),
        PublishedImage::Catalog {
            name: name.to_owned(),
            resource,
            path,
            scale,
            point_size: image.logical_size(),
        },
    ))
}

fn is_pdf(path: &Path) -> bool {
    path.extension()
        .is_some_and(|extension| extension.eq_ignore_ascii_case("pdf"))
}

fn stage_pdf(
    source: &Path,
    output: &Path,
    scale: u8,
    scratch: &Path,
    renderer: &mut Option<PathBuf>,
) -> Result<raster::Raster> {
    if renderer.is_none() {
        let binary = scratch.join("rasterize-catalog-pdf");
        let script =
            Path::new(env!("CARGO_MANIFEST_DIR")).join("../ios/Tools/RasterizeCatalogPDF.swift");
        checked(
            Command::new("/usr/bin/xcrun")
                .args(["--sdk", "macosx", "swiftc", "-O"])
                .arg(script)
                .arg("-o")
                .arg(&binary)
                .output()?,
            "Building the Core Graphics PDF renderer",
        )?;
        *renderer = Some(binary);
    }
    fs::create_dir_all(output.parent().ok_or("Missing catalog output directory")?)?;
    let points = checked(
        Command::new(
            renderer
                .as_ref()
                .ok_or("Missing Core Graphics PDF renderer")?,
        )
        .arg(source)
        .arg(output)
        .arg(scale.to_string())
        .output()?,
        "Rendering the PDF image",
    )?;
    let (width, height): (f64, f64) = serde_json::from_str(&points)?;
    if !width.is_finite() || !height.is_finite() || width <= 0.0 || height <= 0.0 {
        return Err("Invalid logical size for the PDF image.".into());
    }
    let raster = raster::decode("rendered.pdf.png", BufReader::new(fs::File::open(output)?))?;
    Ok(raster::Raster {
        pixels: (raster.width(), raster.height()),
        catalog_size: Some((width, height)),
    })
}

fn unavailable(name: String, error: String) -> (raster::ImageResource, PublishedImage) {
    (
        raster::ImageResource::Unavailable(error.clone()),
        PublishedImage::Unavailable { name, error },
    )
}

fn collect_sets(directory: &Path, namespace: &str, sets: &mut CatalogSets) -> Result<()> {
    let mut entries = fs::read_dir(directory)?.collect::<std::io::Result<Vec<_>>>()?;
    entries.sort_by_key(fs::DirEntry::file_name);
    for entry in entries {
        let path = entry.path();
        let extension = path.extension().and_then(|extension| extension.to_str());
        let kind = entry.file_type()?;
        if kind.is_symlink() && matches!(extension, None | Some("imageset" | "colorset")) {
            return Err(format!(
                "Xcode asset groups and sets must be directories inside their catalog: {}.",
                path.display()
            )
            .into());
        }
        if !kind.is_dir() {
            continue;
        }
        let matching_sets = match extension {
            Some("imageset") => Some(&mut sets.images),
            Some("colorset") => Some(&mut sets.colors),
            _ => None,
        };
        if let Some(matching_sets) = matching_sets {
            let name = qualified(namespace, &path)?;
            if let Some(previous) = matching_sets.insert(name.clone(), path.clone()) {
                return Err(format!(
                    "Duplicate Xcode asset {name:?} in {} and {}.",
                    previous.display(),
                    path.display()
                )
                .into());
            }
        } else if path.extension().is_none() {
            let use_namespace =
                metadata::<Group>(&path)?.is_some_and(|group| group.properties.provides_namespace);
            let name = if use_namespace {
                qualified(namespace, &path)?
            } else {
                namespace.to_owned()
            };
            collect_sets(&path, &name, sets)?;
        }
    }
    Ok(())
}

fn qualified(namespace: &str, path: &Path) -> Result<String> {
    let name = path
        .file_stem()
        .and_then(|part| part.to_str())
        .ok_or_else(|| format!("Asset names must be valid UTF-8: {}.", path.display()))?;
    if namespace.is_empty() {
        Ok(name.to_owned())
    } else {
        Ok(format!("{namespace}/{name}"))
    }
}

fn metadata<T: DeserializeOwned>(directory: &Path) -> Result<Option<T>> {
    let path = directory.join("Contents.json");
    let resolved = match fs::symlink_metadata(&path) {
        Ok(_) => path.canonicalize()?,
        Err(error) if error.kind() == ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(error.into()),
    };
    if !resolved.starts_with(directory) || !resolved.is_file() {
        return Err(format!(
            "{} must be a file inside its asset directory.",
            path.display()
        )
        .into());
    }
    serde_json::from_reader(fs::File::open(resolved)?)
        .map(Some)
        .map_err(|error| {
            format!("Invalid asset catalog metadata {}: {error}", path.display()).into()
        })
}

fn select_variants(set: &Path) -> Result<std::result::Result<SelectedImageSet, String>> {
    let Some(manifest) = metadata::<ImageSet>(set)? else {
        return Ok(Err("Contents.json is missing.".into()));
    };
    let mut candidates = Vec::new();
    for variant in manifest.images {
        let Some(filename) = &variant.filename else {
            continue;
        };
        let mut components = Path::new(filename).components();
        if !matches!((components.next(), components.next()), (Some(Component::Normal(name)), None) if name == filename.as_str())
        {
            return Err(format!("Asset variant filename {filename:?} escapes its image set {}. Use a filename inside the image set.", set.display()).into());
        }
        let path = set.join(filename);
        // Check containment even for variants the preview would not select.
        let resolved = match path.canonicalize() {
            Ok(resolved) => {
                if !resolved.starts_with(set) {
                    return Err(format!(
                        "Image {} resolves outside its image set.",
                        path.display()
                    )
                    .into());
                }
                Some(resolved)
            }
            Err(error) if error.kind() == ErrorKind::NotFound => None,
            Err(error) => {
                return Err(format!("Could not locate image {}: {error}", path.display()).into());
            }
        };
        if let Some(rank) = variant.rank()
            && (raster::format(&path).is_some() || is_pdf(&path))
        {
            candidates.push((rank, filename.clone(), resolved));
        }
    }
    candidates.sort_by(|left, right| (&left.0, &left.1).cmp(&(&right.0, &right.1)));
    candidates.dedup_by_key(|(rank, _, _)| *rank);
    let Some(((idiom, _), filename, _)) = candidates.first() else {
        return Ok(Err(
            "No PNG, JPEG, or single-page PDF for the iPhone or universal Any Appearance variant."
                .into(),
        ));
    };
    let (idiom, first_filename) = (*idiom, filename.clone());
    let variants: Vec<_> = candidates
        .into_iter()
        .take_while(|((candidate_idiom, _), _, _)| *candidate_idiom == idiom)
        .filter_map(|((_, scale), _, resolved)| {
            let path = resolved?;
            (path.is_file() && (raster::format(&path).is_some() || is_pdf(&path)))
                .then_some((path, scale))
        })
        .collect();
    if variants.is_empty() {
        Ok(Err(format!(
            "Image file {first_filename:?} is missing or unsupported."
        )))
    } else {
        Ok(Ok(SelectedImageSet {
            variants,
            template: manifest.properties.rendering_intent.as_deref() == Some("template"),
        }))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::cli::Scratch;
    use pilotclaw_engine::Scene;
    use std::os::unix::fs::symlink;

    const BADGE: &str = "Resources/PreviewArt/Badge";

    #[test]
    fn catalog_variants_keep_their_namespace_and_display_scale() {
        let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../examples/xcode-preview");
        let root = root.canonicalize().unwrap();
        let scratch = Scratch::new().unwrap();
        let catalogs =
            BTreeMap::from([(PathBuf::new(), vec!["App/PreviewAssets.xcassets".into()])]);
        let images = stage(&root, &catalogs, &scratch.0).unwrap();
        assert!(matches!(
            images.resources.get(BADGE),
            Some(raster::ImageResource::Raster(raster::Raster {
                pixels: (64, 48),
                catalog_size: Some((32.0, 24.0))
            }))
        ));
        match images.resources.get("Resources/PreviewArt/Alternate") {
            Some(raster::ImageResource::Raster(image)) => {
                assert_eq!(image.pixels, (97, 72));
                assert_eq!(image.logical_size(), (32.125, 24.0));
            }
            Some(raster::ImageResource::Unavailable(error)) => panic!("{error}"),
            None => panic!("the catalog PDF is missing from the staged index"),
        }
        let badge_variants = images
            .manifest
            .iter()
            .filter_map(|entry| match entry {
                PublishedImage::Catalog {
                    name,
                    resource,
                    scale,
                    ..
                } if name == BADGE => match &images.resources[resource] {
                    raster::ImageResource::Raster(image) => {
                        Some((*scale, image.pixels, image.logical_size()))
                    }
                    raster::ImageResource::Unavailable(error) => panic!("{error}"),
                },
                _ => None,
            })
            .collect::<Vec<_>>();
        assert_eq!(
            badge_variants,
            vec![(2, (64, 48), (32.0, 24.0)), (3, (96, 72), (32.0, 24.0))]
        );
        let tree = serde_json::json!({ "image": { "id": 1, "path": BADGE } });
        let scene =
            Scene::from_tree_with_images(&tree.to_string(), 320, 420, &images.resources).unwrap();
        let bounds = &scene.nodes()[0].bounds;
        assert_eq!(
            (bounds.right - bounds.left, bounds.bottom - bounds.top),
            (32.0, 24.0)
        );
    }

    #[test]
    fn a_missing_variant_names_its_catalog_entry_when_referenced() {
        let scratch = Scratch::new().unwrap();
        let set = scratch.0.join("Assets.xcassets/Logo.imageset");
        fs::create_dir_all(&set).unwrap();
        fs::write(
            set.join("Contents.json"),
            r#"{"images":[{"filename":"missing.png"}]}"#,
        )
        .unwrap();
        let catalogs = BTreeMap::from([(PathBuf::new(), vec!["Assets.xcassets".into()])]);
        let staged = stage(&scratch.0, &catalogs, &scratch.0).unwrap();
        let tree = r#"{"image":{"id":1,"path":"Resources/Logo"}}"#;
        let error = Scene::from_tree_with_images(tree, 320, 420, &staged.resources)
            .err()
            .unwrap();
        assert!(
            error.contains("Assets.xcassets/Logo.imageset") && error.contains("missing.png"),
            "{error}"
        );
    }

    #[test]
    fn rejects_parent_traversal_and_symlinks_outside_an_image_set() {
        let scratch = Scratch::new().unwrap();
        let set = scratch.0.join("Assets.xcassets/Logo.imageset");
        fs::create_dir_all(&set).unwrap();
        let manifest = set.join("Contents.json");
        fs::write(&manifest, r#"{"images":[{"filename":"../other.png"}]}"#).unwrap();
        let error = select_variants(&set).unwrap_err().to_string();
        assert!(error.contains("escapes its image set"), "{error}");

        let other = scratch.0.join("other.png");
        fs::write(&other, b"").unwrap();
        symlink(other, set.join("symlink.png")).unwrap();
        fs::write(
            &manifest,
            r#"{"images":[{"filename":"symlink.png","idiom":"mac"}]}"#,
        )
        .unwrap();
        let error = select_variants(&set).unwrap_err().to_string();
        assert!(error.contains("resolves outside its image set"), "{error}");
    }
}
