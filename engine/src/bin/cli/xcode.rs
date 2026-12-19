mod synchronized;
mod workspace;

use super::{Result, Sources, SwiftLanguageMode, SwiftModule, checked};
use serde::Deserialize;
use serde_json::Value;
use std::collections::{BTreeMap, HashMap, HashSet};
use std::path::{Component, Path, PathBuf};
use std::process::Command;
use workspace::{Importer, InputProject, ProjectPaths, TargetRef, workspace_projects};

const PRIVACY_MANIFEST: &str = "PrivacyInfo.xcprivacy";

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Project {
    root_object: String,
    objects: HashMap<String, Object>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Object {
    isa: String,
    name: Option<String>,
    path: Option<PathBuf>,
    source_tree: Option<String>,
    explicit_file_type: Option<String>,
    last_known_file_type: Option<String>,
    main_group: Option<String>,
    project_dir_path: Option<PathBuf>,
    product_type: Option<String>,
    product_name: Option<String>,
    product_reference: Option<String>,
    file_ref: Option<String>,
    product_ref: Option<String>,
    target: Option<String>,
    target_proxy: Option<String>,
    remote_ref: Option<String>,
    #[serde(rename = "remoteGlobalIDString")]
    remote_global_id_string: Option<String>,
    container_portal: Option<String>,
    build_configuration_list: Option<String>,
    default_configuration_name: Option<String>,
    build_settings: Option<Value>,
    settings: Option<Value>,
    #[serde(default)]
    build_configurations: Vec<String>,
    platform_filter: Option<String>,
    #[serde(default)]
    platform_filters: Vec<String>,
    #[serde(default)]
    targets: Vec<String>,
    #[serde(default)]
    children: Vec<String>,
    #[serde(default)]
    build_phases: Vec<String>,
    #[serde(default)]
    build_rules: Vec<String>,
    #[serde(default)]
    dependencies: Vec<String>,
    #[serde(default)]
    package_product_dependencies: Vec<String>,
    #[serde(default)]
    file_system_synchronized_groups: Vec<String>,
    #[serde(default)]
    exceptions: Vec<String>,
    #[serde(default)]
    explicit_file_types: HashMap<PathBuf, Value>,
    #[serde(default)]
    explicit_folders: Vec<PathBuf>,
    #[serde(default)]
    membership_exceptions: Vec<PathBuf>,
    #[serde(default)]
    additional_compiler_flags_by_relative_path: HashMap<PathBuf, Value>,
    #[serde(default)]
    attributes_by_relative_path: HashMap<PathBuf, Value>,
    #[serde(default)]
    platform_filters_by_relative_path: HashMap<PathBuf, Value>,
    #[serde(default)]
    public_headers: Vec<PathBuf>,
    #[serde(default)]
    private_headers: Vec<PathBuf>,
    #[serde(default)]
    files: Vec<String>,
}

#[derive(Default)]
struct BuildInputs<'a> {
    sources: Vec<&'a str>,
    catalogs: Vec<&'a str>,
    fonts: Vec<&'a str>,
    privacy_manifests: Vec<&'a str>,
    bundle_files: Vec<&'a str>,
    dependencies: Vec<TargetRef<'a>>,
    issues: Vec<String>,
}

pub(super) fn sources(project: &Path, name: &str) -> Result<Sources> {
    read_sources(project, name).map_err(|error| {
        format!(
            "Could not stage Xcode target {name:?} from {}. {error}",
            project.display()
        )
        .into()
    })
}

fn read_project(bundle: &Path) -> Result<Project> {
    let output = Command::new("/usr/bin/plutil")
        .args(["-convert", "json", "-o", "-", "--"])
        .arg(bundle.join("project.pbxproj"))
        .output()?;
    Ok(serde_json::from_str(&checked(
        output,
        "Reading project.pbxproj",
    )?)?)
}

fn read_sources(bundle: &Path, name: &str) -> Result<Sources> {
    let workspace = bundle
        .extension()
        .is_some_and(|extension| extension == "xcworkspace");
    let parent = bundle
        .parent()
        .ok_or("The Xcode input needs a parent directory.")?;
    let workspace_root = if parent
        .extension()
        .is_some_and(|extension| extension == "xcodeproj")
    {
        parent
            .parent()
            .ok_or("The enclosing Xcode project needs a parent directory.")?
    } else {
        parent
    };
    let bundles = if workspace {
        workspace_projects(bundle, workspace_root)?
    } else {
        vec![bundle.to_owned()]
    };
    let projects = bundles
        .into_iter()
        .map(|bundle| {
            let model = read_project(&bundle)?;
            let settings = model.object(&model.root_object)?;
            let directory = settings
                .project_dir_path
                .as_deref()
                .unwrap_or(Path::new(""));
            let root = bundle
                .parent()
                .ok_or("The .xcodeproj needs a parent directory.")?
                .join(directory)
                .canonicalize()?;
            if workspace && !root.starts_with(workspace_root) {
                return Err(format!(
                    "Project root {} resolves outside its workspace directory.",
                    root.display()
                )
                .into());
            }
            Ok(InputProject {
                bundle,
                root,
                model,
            })
        })
        .collect::<Result<Vec<_>>>()?;
    let scope = if workspace {
        workspace_root
    } else {
        &projects.first().ok_or("Missing Xcode project.")?.root
    };
    let importer = Importer::new(&projects, scope)?;
    let app_id = importer.application_target(name)?;
    let graph = importer.dependency_graph(app_id)?;
    let mut names = HashMap::new();
    let mut owners = HashMap::new();
    let mut libraries = Vec::new();
    let mut app = None;
    let mut catalogs = Vec::new();
    let mut fonts = Vec::new();
    let mut privacy_manifests = BTreeMap::new();
    let mut bundle_files = BTreeMap::new();
    for (id, inputs) in graph {
        let project = &projects[id.project].model;
        let target = project.object(id.id)?;
        let label = target.name.as_deref().unwrap_or(id.id);
        let project_paths = &importer.paths[id.project];
        let synchronized =
            project.synchronized_inputs(id.id, target, project_paths, id == app_id)?;
        if !workspace
            && !(inputs.catalogs.is_empty()
                && inputs.fonts.is_empty()
                && inputs.privacy_manifests.is_empty()
                && inputs.bundle_files.is_empty()
                && synchronized.catalogs.is_empty()
                && synchronized.fonts.is_empty())
            && !scope.starts_with(parent)
        {
            return Err("Xcode resource paths must stay inside the project directory.".into());
        }
        if !inputs.privacy_manifests.is_empty() || !inputs.bundle_files.is_empty() {
            let directory = project.bundle_directory(target, id == app_id)?;
            for (files, resources) in [
                (&inputs.privacy_manifests, &mut privacy_manifests),
                (&inputs.bundle_files, &mut bundle_files),
            ] {
                for file in files {
                    let (_, reference, path) =
                        project.build_reference(file, "Copy Bundle Resources")?;
                    let resolved = project.reference_path(reference, path, project_paths)?;
                    if !resolved.is_file() {
                        return Err(format!(
                            "Bundle resource {} must be a file.",
                            resolved.display()
                        )
                        .into());
                    }
                    let source = resolved.strip_prefix(scope)?;
                    let file_name = path
                        .file_name()
                        .ok_or("Xcode bundle resource has no filename.")?;
                    let destination = directory.join(file_name);
                    let existing = resources
                        .entry(destination.clone())
                        .or_insert_with(|| source.to_owned());
                    if *existing != source {
                        return Err(format!(
                            "More than one bundle resource would occupy {}.",
                            destination.display()
                        )
                        .into());
                    }
                }
            }
        }
        if target.is_resource_bundle() {
            continue;
        }
        let (name, language_mode) =
            project.swift_module_settings(project.object(&project.root_object)?, target)?;
        if let Some(previous) = owners.insert(name.clone(), label) {
            return Err(format!(
                "Xcode targets {previous:?} and {label:?} both declare Swift module {name:?}."
            )
            .into());
        }
        if matches!(
            name.as_str(),
            "SwiftUI"
                | "UIKit"
                | "WebKit"
                | "ObjectiveC"
                | "os"
                | "OSLog"
                | "CoreGraphics"
                | "QuartzCore"
                | "ImageIO"
                | "Combine"
                | "SwiftOpenUI"
                | "PilotClawRuntime"
                | "PilotClawLayoutABI"
        ) {
            return Err(format!("Swift module {name:?} of Xcode target {label:?} conflicts with the preview runtime.").into());
        }
        let mut paths = inputs
            .sources
            .iter()
            .filter_map(|file| project.source_path(file, project_paths).transpose())
            .collect::<Result<Vec<_>>>()
            .map_err(|error| format!("Xcode target {label:?} ({name}): {error}"))?;
        paths.extend(synchronized.sources);
        paths.sort();
        paths.dedup();
        if paths.is_empty() {
            return Err(
                format!("Xcode target {label:?} has no Swift files in Compile Sources.").into(),
            );
        }
        let mut dependencies = Vec::new();
        for dependency in &inputs.dependencies {
            if projects[dependency.project]
                .model
                .object(dependency.id)?
                .is_resource_bundle()
            {
                continue;
            }
            dependencies.push(names.get(dependency).cloned().ok_or_else(|| {
                format!(
                    "Missing Swift module for Xcode dependency {}.",
                    dependency.id
                )
            })?);
        }
        names.insert(id, name.clone());
        let module = SwiftModule {
            name,
            paths,
            dependencies,
            language_mode,
        };
        if id == app_id {
            catalogs.extend(synchronized.catalogs);
            fonts.extend(synchronized.fonts);
            for file in inputs.catalogs {
                catalogs.push(project.catalog_path(file, project_paths)?);
            }
            for file in inputs.fonts {
                let (_, reference, path) =
                    project.build_reference(file, "Copy Bundle Resources")?;
                let resolved = project.reference_path(reference, path, project_paths)?;
                if !resolved.is_file() {
                    return Err(
                        format!("Bundled font {} must be a file.", resolved.display()).into(),
                    );
                }
                fonts.push(resolved.strip_prefix(scope)?.to_owned());
            }
            app = Some(module);
        } else {
            libraries.push(module);
        }
    }
    catalogs.sort();
    catalogs.dedup();
    fonts.sort();
    fonts.dedup();
    Ok(Sources {
        root: scope.to_owned(),
        app: app.ok_or("Missing imported Xcode application module.")?,
        target_name: Some(name.to_owned()),
        libraries,
        catalogs: Some(catalogs),
        font_paths: Some(fonts),
        privacy_manifests,
        bundle_files,
    })
}

impl Project {
    fn bundle_directory(&self, target: &Object, is_app: bool) -> Result<PathBuf> {
        if is_app {
            return Ok(PathBuf::new());
        }
        let product = self.object(
            target
                .product_reference
                .as_deref()
                .ok_or("A resource target needs an Xcode build product.")?,
        )?;
        let path = product
            .path
            .as_deref()
            .ok_or("Xcode bundle product has no path.")?;
        let mut components = path.components();
        let extension = if target.is_resource_bundle() {
            "bundle"
        } else {
            "framework"
        };
        if !matches!(components.next(), Some(Component::Normal(_)))
            || components.next().is_some()
            || path.extension().is_none_or(|actual| actual != extension)
        {
            return Err(format!(
                "Unsupported Xcode bundle resource destination {}.",
                path.display()
            )
            .into());
        }
        Ok(path.to_owned())
    }

    fn object(&self, id: &str) -> Result<&Object> {
        self.objects.get(id).ok_or_else(|| {
            format!(
                "project.pbxproj references missing object {id}. Repair the reference in Xcode."
            )
            .into()
        })
    }

    fn configuration<'a>(
        &'a self,
        object: &Object,
        preferred: Option<&str>,
    ) -> Result<Option<&'a Object>> {
        let Some(list) = object.build_configuration_list.as_deref() else {
            return Ok(None);
        };
        let list = self.object(list)?;
        let default = list.default_configuration_name.as_deref();
        let mut first = None;
        let mut fallback = None;
        for id in &list.build_configurations {
            let config = self.object(id)?;
            if preferred.is_some() && config.name.as_deref() == preferred {
                return Ok(Some(config));
            }
            if default.is_some() && config.name.as_deref() == default {
                fallback = Some(config);
            }
            first.get_or_insert(config);
        }
        Ok(fallback.or(first))
    }

    fn swift_module_settings(
        &self,
        settings: &Object,
        target: &Object,
    ) -> Result<(String, SwiftLanguageMode)> {
        let name = target
            .name
            .as_deref()
            .ok_or("A local Xcode target has no name.")?;
        let config = self.configuration(target, None)?;
        let project_config =
            self.configuration(settings, config.and_then(|config| config.name.as_deref()))?;
        let setting = |key: &str| -> Option<&str> {
            config
                .and_then(|x| x.build_settings.as_ref()?.get(key)?.as_str())
                .filter(|value| !value.is_empty() && *value != "$(inherited)")
                .or_else(|| {
                    project_config.and_then(|x| x.build_settings.as_ref()?.get(key)?.as_str())
                })
        };
        for key in ["SWIFT_OBJC_BRIDGING_HEADER", "MODULEMAP_FILE"] {
            if let Some(value) =
                setting(key).filter(|value| !value.is_empty() && *value != "$(inherited)")
            {
                return Err(format!("Target {name:?} has unsupported platform-specific Swift setting {key} ({value:?}).").into());
            }
        }
        let product = setting("PRODUCT_NAME")
            .or(target.product_name.as_deref())
            .unwrap_or(name);
        let product = product
            .replace("$(TARGET_NAME)", name)
            .replace("${TARGET_NAME}", name);
        let module = setting("PRODUCT_MODULE_NAME")
            .filter(|value| !value.is_empty() && *value != "$(inherited)")
            .unwrap_or("$(PRODUCT_NAME:c99extidentifier)");
        let module = module
            .replace("$(PRODUCT_NAME:c99extidentifier)", &identifier(&product))
            .replace("$(PRODUCT_NAME)", &product)
            .replace("$(TARGET_NAME)", name);
        if product.contains('$') || module.is_empty() || identifier(&module) != module {
            return Err(format!("Target {name:?} has an unsupported PRODUCT_MODULE_NAME {module:?}. Set it to a literal Swift module identifier.").into());
        }
        let language_mode = match setting("SWIFT_VERSION")
            .filter(|value| !value.is_empty() && *value != "$(inherited)")
        {
            None => SwiftLanguageMode::default(),
            Some("4" | "4.0") => SwiftLanguageMode::V4,
            Some("4.2") => SwiftLanguageMode::V4_2,
            Some(version) if version.split('.').next() == Some("5") => SwiftLanguageMode::V5,
            Some(version) if version.split('.').next() == Some("6") => SwiftLanguageMode::V6,
            Some(version) => {
                return Err(format!(
                    "Target {name:?} has unsupported Swift language version {version:?}."
                )
                .into());
            }
        };
        Ok((module, language_mode))
    }

    fn source_path(&self, entry: &str, paths: &ProjectPaths<'_>) -> Result<Option<PathBuf>> {
        let (build_file, id, path) = self.build_reference(entry, "Compile Sources")?;
        let file = self.object(id)?;
        let file_type = file
            .explicit_file_type
            .as_deref()
            .or(file.last_known_file_type.as_deref());
        if file.isa == "PBXFileReference"
            && path
                .extension()
                .is_some_and(|extension| extension == "docc")
            && file_type == Some("folder.documentationcatalog")
        {
            let catalog = self.reference_path(id, path, paths)?;
            if !catalog.is_dir() {
                return Err(format!(
                    "Documentation catalog {} must be a directory.",
                    catalog.display()
                )
                .into());
            }
            return Ok(None);
        }
        if file.isa != "PBXFileReference"
            || path
                .extension()
                .is_none_or(|extension| extension != "swift")
        {
            return Err(format!(
                "Compile Sources includes {}. Select a Swift-only app target.",
                path.display()
            )
            .into());
        }
        if build_file
            .settings
            .as_ref()
            .is_some_and(|settings| settings.get("COMPILER_FLAGS").is_some())
        {
            return Err(format!(
                "Compile Sources entry {} uses unsupported per-file compiler flags.",
                path.display()
            )
            .into());
        }

        let resolved = self.reference_path(id, path, paths)?;
        if !resolved.is_file() {
            return Err(format!("Use a Swift file for {}.", resolved.display()).into());
        }
        Ok(Some(resolved.strip_prefix(paths.scope)?.to_owned()))
    }

    fn catalog_path(&self, entry: &str, paths: &ProjectPaths<'_>) -> Result<PathBuf> {
        let (_, id, path) = self.build_reference(entry, "Copy Bundle Resources")?;
        if self.object(id)?.isa != "PBXFileReference"
            || path
                .extension()
                .is_none_or(|extension| extension != "xcassets")
        {
            return Err(format!("Unsupported Copy Bundle Resources entry {}. Xcode previews support .xcassets catalogs.", path.display()).into());
        }
        let resolved = self.reference_path(id, path, paths)?;
        if !resolved.is_dir() {
            return Err(
                format!("Asset catalog {} must be a directory.", resolved.display()).into(),
            );
        }
        Ok(resolved.strip_prefix(paths.scope)?.to_owned())
    }

    fn build_reference(&self, entry: &str, phase: &str) -> Result<(&Object, &str, &Path)> {
        let build_file = self.object(entry)?;
        let id = build_file
            .file_ref
            .as_deref()
            .ok_or_else(|| format!("Use file references in the target's {phase} phase."))?;
        let file = self.object(id)?;
        let path = file
            .path
            .as_deref()
            .ok_or_else(|| format!("A {phase} entry has no path. Re-add the file in Xcode."))?;
        Ok((build_file, id, path))
    }

    fn reference_path(&self, id: &str, path: &Path, paths: &ProjectPaths<'_>) -> Result<PathBuf> {
        let mut components = Vec::new();
        let mut seen = HashSet::new();
        let mut current = id;
        loop {
            if !seen.insert(current) {
                return Err(format!(
                    "Xcode groups for {} form a cycle. Repair the group hierarchy in Xcode.",
                    path.display()
                )
                .into());
            }
            let reference = self.object(current)?;
            components.extend(reference.path.as_deref());
            match reference.source_tree.as_deref() {
                Some("SOURCE_ROOT" | "PROJECT_DIR") => break,
                Some("<absolute>") if reference.path.as_deref().is_some_and(Path::is_absolute) => {
                    break;
                }
                Some("<group>") if current == paths.main_group => break,
                Some("<group>") => {
                    let Some([parent]) = paths.parents.get(current).map(Vec::as_slice) else {
                        return Err(format!("Could not locate {} in a single Xcode group. Re-add it to a group in Xcode.", path.display()).into());
                    };
                    current = parent;
                }
                _ => {
                    return Err(format!("Unsupported Xcode file location for {}. Use a group-relative or project-relative file reference.", path.display()).into());
                }
            }
        }
        let file = components
            .into_iter()
            .rev()
            .fold(paths.root.to_owned(), |base, component| {
                base.join(component)
            });
        let resolved = file.canonicalize().map_err(|error| {
            format!(
                "Could not locate {}. Check its path in Xcode. {error}",
                file.display()
            )
        })?;
        if !resolved.starts_with(paths.scope) || resolved.extension() != path.extension() {
            return Err(format!(
                "Xcode entry {} resolves outside the Xcode input directory or to a different file type.",
                file.display()
            ).into());
        }
        Ok(resolved)
    }
}

impl Object {
    fn is_resource_bundle(&self) -> bool {
        self.isa == "PBXNativeTarget"
            && self.product_type.as_deref() == Some("com.apple.product-type.bundle")
    }

    fn applies_to_ios(&self) -> bool {
        self.platform_filter
            .as_deref()
            .is_none_or(|platform| platform == "ios")
            && (self.platform_filters.is_empty()
                || self
                    .platform_filters
                    .iter()
                    .any(|platform| platform == "ios"))
    }

    fn label<'a>(&'a self, reference: &'a str) -> &'a str {
        self.path
            .as_deref()
            .and_then(Path::to_str)
            .or(self.product_name.as_deref())
            .or(self.name.as_deref())
            .unwrap_or(reference)
    }
}

fn identifier(name: &str) -> String {
    name.chars()
        .enumerate()
        .map(|(index, character)| {
            if character == '_'
                || character.is_alphabetic()
                || (index > 0 && character.is_alphanumeric())
            {
                character
            } else {
                '_'
            }
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    use super::super::Scratch;
    use std::fs;

    fn dependency_fixture() -> PathBuf {
        Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../examples/xcode-dependencies/DependencyPreview.xcodeproj")
            .canonicalize()
            .unwrap()
    }

    #[test]
    fn imports_synchronized_swift_sources_and_catalogs_with_membership_exceptions() {
        let project = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../examples/xcode-synchronized/SynchronizedPreview.xcodeproj")
            .canonicalize()
            .unwrap();
        let source = sources(&project, "SynchronizedPreview").unwrap();
        assert_eq!(
            source.app.paths,
            [
                PathBuf::from("App/PreviewApp.swift"),
                PathBuf::from("App/Views/PreviewScreen.swift"),
            ]
        );
        assert_eq!(
            source.catalogs.unwrap(),
            [PathBuf::from("App/Assets.xcassets")]
        );
        assert!(source.bundle_files.is_empty());
    }

    #[test]
    fn imports_workspace_products_and_sources_from_other_projects() {
        let workspace = dependency_fixture().with_extension("xcworkspace");
        let source = sources(&workspace, "WorkspacePreview").unwrap();
        assert_eq!(source.app.paths, [PathBuf::from("App/DependencyApp.swift")]);
        assert_eq!(source.app.dependencies, ["PreviewWidgets"]);
        assert_eq!(
            source
                .libraries
                .iter()
                .map(|m| m.name.as_str())
                .collect::<Vec<_>>(),
            ["ScoreValues", "PreviewWidgets"]
        );
    }

    #[test]
    fn stages_swift_files_from_hidden_dependency_folders() {
        let root = Scratch::new().unwrap();
        let destination = Scratch::new().unwrap();
        let files = [
            PathBuf::from("Tuist/.build/SDK/Sample.swift"),
            PathBuf::from("Tuist/.build/SDK/.Implementation.swift"),
        ];
        fs::create_dir_all(root.0.join("Tuist/.build/SDK")).unwrap();
        for path in &files {
            fs::write(root.0.join(path), path.to_str().unwrap()).unwrap();
        }

        let staged = super::super::stage_swift_sources(&root.0, &destination.0, &files).unwrap();
        assert_eq!(staged.len(), files.len());
        for ((result, source), path) in staged.iter().zip(&files) {
            assert_eq!(*source, root.0.join(path));
            assert_eq!(fs::read_to_string(result).unwrap(), path.to_str().unwrap());
            assert!(
                result
                    .strip_prefix(&destination.0)
                    .unwrap()
                    .components()
                    .all(|part| !part.as_os_str().to_string_lossy().starts_with('.'))
            );
        }
    }

    #[test]
    fn stages_app_framework_and_dependency_bundle_privacy_manifests() {
        use super::super::{stage_bundle_files, stage_privacy_manifests};
        use serde_json::json;

        let root = Scratch::new().unwrap();
        let staged = Scratch::new().unwrap();
        let workspace = root.0.join("Preview.xcworkspace");
        let app = root.0.join("App.xcodeproj");
        let dependency = root.0.join("SDK/SDK.xcodeproj");
        for directory in [&workspace, &app, &dependency, &root.0.join("SDK/Metadata")] {
            fs::create_dir_all(directory).unwrap();
        }
        fs::write(
            workspace.join("contents.xcworkspacedata"),
            r#"<Workspace><FileRef location="group:App.xcodeproj"/><FileRef location="group:SDK/SDK.xcodeproj"/></Workspace>"#,
        ).unwrap();
        fs::write(app.join("project.pbxproj"), json!({
            "rootObject": "Project",
            "objects": {
                "Project": {"isa":"PBXProject","mainGroup":"Root","targets":["App"]},
                "Root": {"isa":"PBXGroup","sourceTree":"<group>","children":[]},
                "App": {"isa":"PBXNativeTarget","name":"App","productType":"com.apple.product-type.application",
                        "buildPhases":["Compile","Link","Resources"]},
                "Compile": {"isa":"PBXSourcesBuildPhase","files":["AppSource"]},
                "AppSource": {"isa":"PBXBuildFile","fileRef":"Swift"},
                "Swift": {"isa":"PBXFileReference","path":"App.swift","sourceTree":"SOURCE_ROOT"},
                "Link": {"isa":"PBXFrameworksBuildPhase","files":["LinkSDK"]},
                "LinkSDK": {"isa":"PBXBuildFile","fileRef":"SDKProduct"},
                "SDKProduct": {"isa":"PBXFileReference","path":"SDK.framework","sourceTree":"BUILT_PRODUCTS_DIR"},
                "Resources": {"isa":"PBXResourcesBuildPhase","files":["CopyBundle","CopyManifest"]},
                "CopyBundle": {"isa":"PBXBuildFile","fileRef":"PrivacyProduct"},
                "PrivacyProduct": {"isa":"PBXFileReference","path":"SDKPrivacy.bundle","sourceTree":"BUILT_PRODUCTS_DIR"},
                "CopyManifest": {"isa":"PBXBuildFile","fileRef":"Manifest"},
                "Manifest": {"isa":"PBXFileReference","path":PRIVACY_MANIFEST,"sourceTree":"SOURCE_ROOT"}
            }
        }).to_string()).unwrap();
        fs::create_dir(root.0.join("SDK/Documentation.docc")).unwrap();
        let sdk = json!({
            "rootObject": "Project",
            "objects": {
                "Project": {"isa":"PBXProject","mainGroup":"Root","targets":["SDK","Privacy"]},
                "Root": {"isa":"PBXGroup","sourceTree":"<group>","children":[]},
                "SDK": {"isa":"PBXNativeTarget","name":"SDK","productReference":"SDKProduct",
                        "productType":"com.apple.product-type.framework","buildPhases":["Compile","FrameworkResources"],
                        "dependencies":["PrivacyDependency"]},
                "Compile": {"isa":"PBXSourcesBuildPhase","files":["SDKSource","SDKDocs"]},
                "SDKDocs": {"isa":"PBXBuildFile","fileRef":"Documentation"},
                "Documentation": {"isa":"PBXFileReference","lastKnownFileType":"folder.documentationcatalog","path":"Documentation.docc","sourceTree":"SOURCE_ROOT"},
                "SDKSource": {"isa":"PBXBuildFile","fileRef":"Swift"},
                "Swift": {"isa":"PBXFileReference","path":"SDK.swift","sourceTree":"SOURCE_ROOT"},
                "SDKProduct": {"isa":"PBXFileReference","path":"SDK.framework","sourceTree":"BUILT_PRODUCTS_DIR"},
                "FrameworkResources": {"isa":"PBXResourcesBuildPhase","files":["CopyFrameworkPrivacy"]},
                "CopyFrameworkPrivacy": {"isa":"PBXBuildFile","fileRef":"FrameworkManifest"},
                "FrameworkManifest": {"isa":"PBXFileReference","path":PRIVACY_MANIFEST,"sourceTree":"SOURCE_ROOT"},
                "PrivacyDependency": {"isa":"PBXTargetDependency","target":"Privacy"},
                "Privacy": {"isa":"PBXNativeTarget","name":"SDK Privacy","productReference":"PrivacyProduct",
                            "productType":"com.apple.product-type.bundle","buildPhases":["BundleResources"]},
                "PrivacyProduct": {"isa":"PBXFileReference","path":"SDKPrivacy.bundle","sourceTree":"BUILT_PRODUCTS_DIR"},
                "BundleResources": {"isa":"PBXResourcesBuildPhase","files":["CopyBundlePrivacy","CopyBundleData"]},
                "CopyBundlePrivacy": {"isa":"PBXBuildFile","fileRef":"BundleManifest"},
                "BundleManifest": {"isa":"PBXFileReference","path":"Metadata/PrivacyInfo.xcprivacy","sourceTree":"SOURCE_ROOT"},
                "CopyBundleData": {"isa":"PBXBuildFile","fileRef":"BundleData"},
                "BundleData": {"isa":"PBXFileReference","path":"Metadata/Preview Data.json","sourceTree":"SOURCE_ROOT"}
            }
        });
        fs::write(dependency.join("project.pbxproj"), sdk.to_string()).unwrap();
        fs::write(root.0.join("App.swift"), "import SDK").unwrap();
        fs::write(
            root.0.join("SDK/SDK.swift"),
            "public let title = \"Preview\"",
        )
        .unwrap();
        let expected = [
            (
                "PrivacyInfo.xcprivacy",
                "PrivacyInfo.xcprivacy",
                "Application",
            ),
            (
                "SDK.framework/PrivacyInfo.xcprivacy",
                "SDK/PrivacyInfo.xcprivacy",
                "Framework",
            ),
            (
                "SDKPrivacy.bundle/PrivacyInfo.xcprivacy",
                "SDK/Metadata/PrivacyInfo.xcprivacy",
                "Bundle",
            ),
        ];
        for (_, source, label) in expected {
            fs::write(
                root.0.join(source),
                format!(
                    r#"<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><!-- {label} --><dict><key>NSPrivacyTracking</key><false/></dict></plist>"#
                ),
            )
            .unwrap();
        }
        let bundle_data = r#"{"title":"Preview"}"#;
        fs::write(root.0.join("SDK/Metadata/Preview Data.json"), bundle_data).unwrap();

        let input = sources(&workspace, "App").unwrap();
        assert_eq!(input.app.dependencies, ["SDK"]);
        assert_eq!(input.libraries.len(), 1);
        assert_eq!(input.libraries[0].name, "SDK");
        assert_eq!(input.libraries[0].paths, [PathBuf::from("SDK/SDK.swift")]);
        assert!(input.libraries[0].dependencies.is_empty());
        let manifests = stage_privacy_manifests(&input, &staged.0).unwrap();
        assert_eq!(manifests.len(), expected.len());
        for (destination, source, _) in expected {
            assert!(manifests.contains(&PathBuf::from(destination)));
            assert_eq!(
                fs::read(staged.0.join(destination)).unwrap(),
                fs::read(root.0.join(source)).unwrap()
            );
        }
        let bundle = staged.0.join("App.app");
        let data = PathBuf::from("SDKPrivacy.bundle/Preview Data.json");
        assert_eq!(stage_bundle_files(&input, &bundle).unwrap(), [data.clone()]);
        assert_eq!(fs::read_to_string(bundle.join(data)).unwrap(), bundle_data);

        let outside = staged.0.join(PRIVACY_MANIFEST);
        let manifest = root.0.join("SDK/Metadata").join(PRIVACY_MANIFEST);
        fs::remove_file(&manifest).unwrap();
        std::os::unix::fs::symlink(outside, &manifest).unwrap();
        let error = sources(&workspace, "App").err().unwrap().to_string();
        assert!(
            error.contains("resolves outside the Xcode input directory"),
            "{error}"
        );
    }

    #[test]
    fn resolves_target_and_product_proxies_within_the_workspace() {
        let library_bundle = dependency_fixture();
        let scope = library_bundle.parent().unwrap();
        let lib = read_project(&library_bundle).unwrap();
        let (target_id, target) = lib
            .objects
            .iter()
            .find(|(_, object)| {
                object.name.as_deref() == Some("Widgets") && object.isa == "PBXNativeTarget"
            })
            .unwrap();
        let product_id = target.product_reference.as_deref().unwrap();
        let bundle = scope.join("WorkspaceApp/WorkspacePreview.xcodeproj");
        let mut app = read_project(&bundle).unwrap();
        let (app_id, _) = app
            .objects
            .iter()
            .find(|(_, object)| {
                object.name.as_deref() == Some("WorkspacePreview")
                    && object.isa == "PBXNativeTarget"
            })
            .unwrap();
        let app_id = app_id.clone();
        let reference = app
            .objects
            .iter()
            .find_map(|(id, object)| {
                (object.path.as_deref() == Some(Path::new("PreviewWidgets.framework")))
                    .then(|| id.clone())
            })
            .unwrap();
        for (id, value) in [
            (
                "LibraryPortal",
                serde_json::json!({"isa":"PBXFileReference","sourceTree":"SOURCE_ROOT","path":"../DependencyPreview.xcodeproj"}),
            ),
            (
                "LibraryTargetProxy",
                serde_json::json!({"isa":"PBXContainerItemProxy","containerPortal":"LibraryPortal","remoteGlobalIDString":target_id}),
            ),
            (
                "LibraryProductProxy",
                serde_json::json!({"isa":"PBXContainerItemProxy","containerPortal":"LibraryPortal","remoteGlobalIDString":product_id}),
            ),
            (
                "LibraryDependency",
                serde_json::json!({"isa":"PBXTargetDependency","targetProxy":"LibraryTargetProxy"}),
            ),
        ] {
            app.objects
                .insert(id.into(), serde_json::from_value(value).unwrap());
        }
        app.objects.insert(reference, serde_json::from_value(serde_json::json!({
            "isa":"PBXReferenceProxy","sourceTree":"BUILT_PRODUCTS_DIR","path":"PreviewWidgets.framework","remoteRef":"LibraryProductProxy"
        })).unwrap());
        app.objects
            .get_mut(&app_id)
            .unwrap()
            .dependencies
            .push("LibraryDependency".into());
        let projects = [
            InputProject {
                root: bundle.parent().unwrap().to_owned(),
                bundle,
                model: app,
            },
            InputProject {
                root: scope.to_owned(),
                bundle: library_bundle.clone(),
                model: lib,
            },
        ];
        let importer = Importer::new(&projects, scope).unwrap();
        let root = importer.application_target("WorkspacePreview").unwrap();
        let graph = importer.dependency_graph(root).unwrap();
        assert_eq!(
            graph
                .iter()
                .map(|(target, _)| target.project)
                .collect::<Vec<_>>(),
            [1, 1, 0]
        );
        assert_eq!(graph[2].1.dependencies.len(), 1);
        assert!(graph[2].1.dependencies[0] == graph[1].0);
    }

    #[test]
    fn reports_ambiguous_product_names_across_workspace_projects() {
        let original = dependency_fixture();
        let scope = original.parent().unwrap();
        let bundle = scope.join("WorkspaceApp/WorkspacePreview.xcodeproj");
        let projects = [
            InputProject {
                root: bundle.parent().unwrap().to_owned(),
                model: read_project(&bundle).unwrap(),
                bundle,
            },
            InputProject {
                root: scope.to_owned(),
                bundle: original.clone(),
                model: read_project(&original).unwrap(),
            },
            InputProject {
                root: scope.to_owned(),
                bundle: scope.join("Duplicate.xcodeproj"),
                model: read_project(&original).unwrap(),
            },
        ];
        let importer = Importer::new(&projects, scope).unwrap();
        let app = importer.application_target("WorkspacePreview").unwrap();
        let error = importer.dependency_graph(app).err().unwrap().to_string();
        assert!(
            error.contains("Ambiguous built product")
                && error.contains("PreviewWidgets.framework")
                && error.contains("Duplicate.xcodeproj"),
            "{error}"
        );
    }

    #[test]
    fn opens_the_workspace_embedded_in_an_xcode_project() {
        let scratch = Scratch::new().unwrap();
        let workspace = scratch
            .0
            .join("DependencyPreview.xcodeproj/project.xcworkspace");
        fs::create_dir_all(&workspace).unwrap();
        fs::copy(
            dependency_fixture().join("project.pbxproj"),
            workspace.parent().unwrap().join("project.pbxproj"),
        )
        .unwrap();
        fs::write(
            workspace.join("contents.xcworkspacedata"),
            r#"<Workspace version="1.0"><FileRef location="self:"/></Workspace>"#,
        )
        .unwrap();
        let fixture = dependency_fixture();
        let root = fixture.parent().unwrap();
        for source in [
            "App/DependencyApp.swift",
            "Libraries/Text/ScoreText.swift",
            "Libraries/Widgets/ScoreCaption.swift",
        ] {
            let target = scratch.0.join(source);
            fs::create_dir_all(target.parent().unwrap()).unwrap();
            fs::copy(root.join(source), target).unwrap();
        }
        let source = sources(&workspace, "DependencyPreview").unwrap();
        assert_eq!(source.root, scratch.0);
        assert_eq!(source.libraries.len(), 2);
    }

    #[test]
    fn rejects_a_workspace_project_outside_the_workspace_directory() {
        let scratch = Scratch::new().unwrap();
        let workspace = scratch.0.join("Site/Test.xcworkspace");
        fs::create_dir_all(&workspace).unwrap();
        fs::create_dir(scratch.0.join("Outside.xcodeproj")).unwrap();
        fs::write(workspace.join("contents.xcworkspacedata"), r#"
<Workspace version="1.0"><Group location="group:"><FileRef location="container:../Outside.xcodeproj"/></Group></Workspace>
"#).unwrap();
        let error = sources(&workspace, "DependencyPreview")
            .err()
            .unwrap()
            .to_string();
        assert!(
            error.contains("Outside.xcodeproj")
                && error.contains("outside its workspace directory"),
            "{error}"
        );
    }

    #[test]
    fn resolves_explicit_and_linked_targets_as_separate_modules_in_order() {
        let source = sources(&dependency_fixture(), "DependencyPreview").unwrap();
        assert_eq!(source.app.name, "DependencyPreview");
        assert_eq!(source.app.dependencies, ["PreviewWidgets"]);
        assert_eq!(
            source
                .libraries
                .iter()
                .map(|library| library.name.as_str())
                .collect::<Vec<_>>(),
            ["ScoreValues", "PreviewWidgets"],
        );
        assert!(source.libraries[0].dependencies.is_empty());
        assert_eq!(source.libraries[1].dependencies, ["ScoreValues"]);
        assert_eq!(
            source.libraries[0].paths,
            [PathBuf::from("Libraries/Text/ScoreText.swift")]
        );
        assert_eq!(
            source.libraries[1].paths,
            [PathBuf::from("Libraries/Widgets/ScoreCaption.swift")]
        );
    }

    #[test]
    fn inherits_xcode_swift_language_mode_and_honors_target_overrides() {
        let project: Project = serde_json::from_value(serde_json::json!({
            "rootObject": "Project",
            "objects": {
                "Project": {"isa": "PBXProject", "buildConfigurationList": "ProjectConfigs"},
                "ProjectConfigs": {"isa": "XCConfigurationList", "defaultConfigurationName": "Release",
                    "buildConfigurations": ["ProjectRelease", "ProjectDebug"]},
                "ProjectRelease": {"isa": "XCBuildConfiguration", "name": "Release",
                    "buildSettings": {"SWIFT_VERSION": "6.0"}},
                "ProjectDebug": {"isa": "XCBuildConfiguration", "name": "Debug",
                    "buildSettings": {"SWIFT_VERSION": "5.9"}},
                "TargetConfigs": {"isa": "XCConfigurationList", "defaultConfigurationName": "Debug",
                    "buildConfigurations": ["TargetDebug"]},
                "TargetDebug": {"isa": "XCBuildConfiguration", "name": "Debug",
                    "buildSettings": {"SWIFT_VERSION": "$(inherited)"}},
                "Target": {"isa": "PBXNativeTarget", "name": "Preview", "buildConfigurationList": "TargetConfigs"}
            }
        }))
        .unwrap();
        let settings = project.object("Project").unwrap();
        let target = project.object("Target").unwrap();
        assert_eq!(
            project.swift_module_settings(settings, target).unwrap(),
            ("Preview".into(), SwiftLanguageMode::V5)
        );

        let mut project = project;
        project
            .objects
            .get_mut("TargetDebug")
            .unwrap()
            .build_settings = Some(serde_json::json!({"SWIFT_VERSION": "6.0"}));
        assert_eq!(
            project
                .swift_module_settings(
                    project.object("Project").unwrap(),
                    project.object("Target").unwrap()
                )
                .unwrap()
                .1,
            SwiftLanguageMode::V6
        );
    }

    #[test]
    fn names_the_targets_and_unsupported_build_inputs() {
        let mut project = read_project(&dependency_fixture()).unwrap();
        let root = project.object(&project.root_object).unwrap();
        let app = root
            .targets
            .iter()
            .find(|id| project.object(id).unwrap().name.as_deref() == Some("DependencyPreview"))
            .unwrap()
            .to_owned();
        let widget = root
            .targets
            .iter()
            .find(|id| project.object(id).unwrap().name.as_deref() == Some("Widgets"))
            .unwrap()
            .to_owned();
        for (id, value) in [
            (
                "Run",
                serde_json::json!({"isa": "PBXShellScriptBuildPhase", "name": "Generate Settings"}),
            ),
            (
                "Link",
                serde_json::json!({"isa": "PBXFrameworksBuildPhase", "files": ["SDKBuild", "QuartzCoreBuild", "BinaryBuild", "OtherPlatformBuild"]}),
            ),
            (
                "SDKBuild",
                serde_json::json!({"isa": "PBXBuildFile", "fileRef": "SDKFile"}),
            ),
            (
                "QuartzCoreBuild",
                serde_json::json!({"isa": "PBXBuildFile", "fileRef": "QuartzCoreFile"}),
            ),
            (
                "QuartzCoreFile",
                serde_json::json!({"isa": "PBXFileReference", "sourceTree": "SDKROOT", "path": "System/Library/Frameworks/QuartzCore.framework"}),
            ),
            (
                "BinaryBuild",
                serde_json::json!({"isa": "PBXBuildFile", "fileRef": "BinaryFile"}),
            ),
            (
                "OtherPlatformBuild",
                serde_json::json!({"isa": "PBXBuildFile", "fileRef": "OtherPlatformFile", "platformFilter": "macos"}),
            ),
            (
                "SDKFile",
                serde_json::json!({"isa": "PBXFileReference", "sourceTree": "SDKROOT", "path": "System/Library/Frameworks/PDFKit.framework"}),
            ),
            (
                "BinaryFile",
                serde_json::json!({"isa": "PBXFileReference", "sourceTree": "<group>", "path": "Vendor.xcframework"}),
            ),
            (
                "OtherPlatformFile",
                serde_json::json!({"isa": "PBXFileReference", "sourceTree": "SDKROOT", "path": "System/Library/Frameworks/AppKit.framework"}),
            ),
        ] {
            project
                .objects
                .insert(id.into(), serde_json::from_value(value).unwrap());
        }
        project
            .objects
            .get_mut(&app)
            .unwrap()
            .build_phases
            .push("Link".into());
        project
            .objects
            .get_mut(&widget)
            .unwrap()
            .build_phases
            .push("Run".into());
        let bundle = dependency_fixture();
        let directory = bundle.parent().unwrap().to_owned();
        let projects = [InputProject {
            bundle,
            root: directory.clone(),
            model: project,
        }];
        let importer = Importer::new(&projects, &directory).unwrap();
        let target = importer.application_target("DependencyPreview").unwrap();
        let error = importer.dependency_graph(target).err().unwrap().to_string();
        assert!(
            error.contains(r#"Target "Widgets" has unsupported build script "Generate Settings""#),
            "{error}"
        );
        assert!(
            error.contains("platform-specific link item") && error.contains("PDFKit.framework"),
            "{error}"
        );
        assert!(
            error.contains("binary or external link dependency")
                && error.contains("Vendor.xcframework"),
            "{error}"
        );
        assert!(!error.contains("AppKit.framework"), "{error}");
        assert!(!error.contains("QuartzCore.framework"), "{error}");
    }

    #[test]
    fn rejects_a_cycle_in_the_swift_target_graph() {
        let mut project = read_project(&dependency_fixture()).unwrap();
        let root = project.object(&project.root_object).unwrap();
        let app = root
            .targets
            .iter()
            .find(|id| project.object(id).unwrap().name.as_deref() == Some("DependencyPreview"))
            .unwrap()
            .to_owned();
        let values = root
            .targets
            .iter()
            .find(|id| project.object(id).unwrap().name.as_deref() == Some("Score Text"))
            .unwrap()
            .to_owned();
        project.objects.insert(
            "Cycle".into(),
            serde_json::from_value(serde_json::json!({
                "isa": "PBXTargetDependency", "target": app
            }))
            .unwrap(),
        );
        project
            .objects
            .get_mut(&values)
            .unwrap()
            .dependencies
            .push("Cycle".into());
        let bundle = dependency_fixture();
        let directory = bundle.parent().unwrap().to_owned();
        let projects = [InputProject {
            bundle,
            root: directory.clone(),
            model: project,
        }];
        let importer = Importer::new(&projects, &directory).unwrap();
        let target = importer.application_target("DependencyPreview").unwrap();
        let error = importer.dependency_graph(target).err().unwrap().to_string();
        assert!(
            error.contains(r#"dependency cycle includes target "DependencyPreview""#),
            "{error}"
        );
    }

    #[test]
    fn rejects_a_catalog_reference_outside_the_project() {
        let scratch = Scratch::new().unwrap();
        let project_root = scratch.0.join("Project");
        let bundle = project_root.join("TargetPreview.xcodeproj");
        fs::create_dir_all(&bundle).unwrap();
        let fixture = Path::new(env!("CARGO_MANIFEST_DIR")).join("../examples/xcode-preview");
        let spec =
            fs::read_to_string(fixture.join("TargetPreview.xcodeproj/project.pbxproj")).unwrap();
        fs::write(
            bundle.join("project.pbxproj"),
            spec.replace(
                "path = PreviewAssets.xcassets;",
                r#"path = "../../Outside.xcassets";"#,
            ),
        )
        .unwrap();
        fs::create_dir(scratch.0.join("Outside.xcassets")).unwrap();
        let app = project_root.join("App");
        fs::create_dir(&app).unwrap();
        for path in ["PreviewApp.swift", "PreviewTitle.swift", "Button Label.txt"] {
            fs::copy(fixture.join("App").join(path), app.join(path)).unwrap();
        }
        let error = sources(&bundle, "TargetPreview").err().unwrap().to_string();
        assert!(
            error.contains("Outside.xcassets")
                && error.contains("outside the Xcode input directory"),
            "{error}"
        );
    }

    #[test]
    fn stages_only_the_named_targets_swift_files() {
        let bundle = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../examples/xcode-preview/TargetPreview.xcodeproj")
            .canonicalize()
            .unwrap();
        let preview = sources(&bundle, "TargetPreview").unwrap();
        assert_eq!(
            preview.app.paths,
            [
                PathBuf::from("App/PreviewApp.swift"),
                PathBuf::from("App/PreviewTitle.swift")
            ]
        );
        let other = sources(&bundle, "OtherPreview").unwrap();
        assert_eq!(other.app.paths, [PathBuf::from("App/OtherApp.swift")]);
        assert_eq!(
            preview.catalogs.unwrap(),
            [PathBuf::from("App/PreviewAssets.xcassets")]
        );
        assert_eq!(
            other.catalogs.unwrap(),
            [PathBuf::from("App/OtherAssets.xcassets")]
        );
        assert_eq!(
            preview.bundle_files,
            BTreeMap::from([(
                PathBuf::from("Button Label.txt"),
                PathBuf::from("App/Button Label.txt")
            )])
        );
        assert!(other.bundle_files.is_empty());
        let error = sources(&bundle, "Missing").err().unwrap().to_string();
        assert!(error.contains("Unknown target"));
        assert!(error.contains("TargetPreview, OtherPreview"));
    }
}
