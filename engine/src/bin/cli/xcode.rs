mod app_info;
mod c_library;
mod host_tools;
mod macros;
mod synchronized;
mod workspace;

use super::{
    BrowserModule, Result, Sources, SwiftLanguageMode, SwiftModule, XcodePreviewOptions, checked,
};
pub(super) use c_library::{CLibrary, stage_c_library};
pub(super) use host_tools::{HostTool, build_host_tools};
pub(super) use macros::{MacroPlugin, plugin_setting};
use serde::Deserialize;
use serde_json::Value;
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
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
    shell_path: Option<String>,
    shell_script: Option<String>,
    #[serde(default)]
    input_paths: Vec<String>,
    #[serde(default)]
    output_paths: Vec<String>,
    #[serde(default)]
    input_file_list_paths: Vec<String>,
    #[serde(default)]
    output_file_list_paths: Vec<String>,
    target: Option<String>,
    target_proxy: Option<String>,
    remote_ref: Option<String>,
    #[serde(rename = "remoteGlobalIDString")]
    remote_global_id_string: Option<String>,
    container_portal: Option<String>,
    build_configuration_list: Option<String>,
    base_configuration_reference: Option<String>,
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
    headers: Vec<&'a str>,
    is_c_library: bool,
    catalogs: Vec<&'a str>,
    privacy_manifests: Vec<&'a str>,
    bundle_files: Vec<&'a str>,
    dependencies: Vec<TargetRef<'a>>,
    browser_modules: BTreeSet<BrowserModule>,
    skipped_sdk_links: Vec<String>,
    scripts: Vec<&'a Object>,
    host_tools: Vec<(TargetRef<'a>, &'a str)>,
    plugins: Vec<macros::DeclaredPlugin<'a>>,
    issues: Vec<String>,
}

pub(super) fn sources(
    project: &Path,
    name: &str,
    target_project: Option<&Path>,
    options: XcodePreviewOptions,
) -> Result<Sources> {
    read_sources(project, name, target_project, options).map_err(|error| {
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

fn project_inputs(bundle: &Path) -> Result<(Vec<InputProject>, PathBuf)> {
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
        workspace_root.to_owned()
    } else {
        projects
            .first()
            .ok_or("Missing Xcode project.")?
            .root
            .clone()
    };
    Ok((projects, scope))
}

pub(super) fn application_targets(bundle: &Path) -> Result<Value> {
    let (projects, scope) = project_inputs(bundle)?;
    let importer = Importer::new(&projects, &scope)?;
    Ok(serde_json::to_value(importer.application_targets()?)?)
}

fn read_sources(
    bundle: &Path,
    name: &str,
    target_project: Option<&Path>,
    options: XcodePreviewOptions,
) -> Result<Sources> {
    let workspace = bundle.extension().is_some_and(|ext| ext == "xcworkspace");
    let parent = bundle
        .parent()
        .ok_or("The Xcode input needs a parent directory.")?;
    let (projects, scope) = project_inputs(bundle)?;
    let scope = scope.as_path();
    let mut importer = Importer::new(&projects, scope)?;
    importer.options = options;
    let app_id = importer.application_target(name, target_project)?;
    let graph = importer.dependency_graph(app_id)?;
    let mut names = HashMap::new();
    let mut owners = HashMap::new();
    let mut libraries = Vec::new();
    let mut c_libraries = Vec::new();
    let mut tool_indices = HashMap::new();
    let mut host_tools = Vec::new();
    let mut app = None;
    let mut catalogs = BTreeMap::<PathBuf, Vec<PathBuf>>::new();
    let mut bundle_owners = HashMap::new();
    let mut privacy_manifests = BTreeMap::new();
    let mut bundle_files = BTreeMap::new();
    let mut skipped_sdk_links = Vec::new();
    let mut browser_modules = BTreeSet::new();
    for (id, inputs) in graph {
        skipped_sdk_links.extend(inputs.skipped_sdk_links);
        let project = &projects[id.project].model;
        let target = project.object(id.id)?;
        let label = target.name.as_deref().unwrap_or(id.id);
        let project_paths = &importer.paths[id.project];
        let macro_plugins =
            importer.stage_macro_plugins(inputs.plugins, &mut tool_indices, &mut host_tools)?;
        let synchronized = project.synchronized_inputs(
            id.id,
            target,
            project_paths,
            target.can_bundle_files(id == app_id),
        )?;
        let has_resources = !(inputs.catalogs.is_empty()
            && inputs.privacy_manifests.is_empty()
            && inputs.bundle_files.is_empty()
            && synchronized.catalogs.is_empty()
            && synchronized.fonts.is_empty());
        if has_resources {
            if !workspace && !scope.starts_with(parent) {
                return Err("Xcode resource paths must stay inside the project directory.".into());
            }
            let directory = project.bundle_directory(target, id == app_id)?;
            if let Some(previous) = bundle_owners.insert(directory.clone(), label) {
                return Err(format!(
                    "Xcode targets {previous:?} and {label:?} both stage resources in {}.",
                    directory.display()
                )
                .into());
            }
            if !(inputs.catalogs.is_empty() && synchronized.catalogs.is_empty()) {
                let catalogs = catalogs.entry(directory.clone()).or_default();
                catalogs.extend(synchronized.catalogs);
                for file in inputs.catalogs {
                    catalogs.push(project.catalog_path(file, project_paths)?);
                }
                catalogs.sort();
                catalogs.dedup();
            }
            for (files, resources) in [
                (&inputs.privacy_manifests, &mut privacy_manifests),
                (&inputs.bundle_files, &mut bundle_files),
            ] {
                for file in files {
                    project.add_bundle_resources(file, project_paths, &directory, resources)?;
                }
            }
            for source in synchronized.fonts {
                let filename = source.file_name().ok_or("Bundled font has no filename.")?;
                insert_bundle_file(&mut bundle_files, directory.join(filename), &source)?;
            }
        }
        if target.is_resource_bundle() {
            if !synchronized.sources.is_empty() {
                return Err(
                    format!("Resource bundle {label:?} must contain only resources.").into(),
                );
            }
            continue;
        }
        let (name, language_mode) = if inputs.is_c_library {
            (
                Project::swift_module_name(target, &project.build_settings(target)?)?,
                SwiftLanguageMode::default(),
            )
        } else {
            project.swift_module_settings(target)?
        };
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
                | "CoreGraphics"
                | "QuartzCore"
                | "ObjectiveC"
                | "ImageIO"
                | "Combine"
                | "os"
                | "OSLog"
                | "SwiftOpenUI"
                | "PilotClawRuntime"
                | "PilotClawLayoutABI"
        ) {
            return Err(format!("Swift module {name:?} of Xcode target {label:?} conflicts with the preview runtime.").into());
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
                format!("Missing module for Xcode dependency {}.", dependency.id)
            })?);
        }
        dependencies.extend(
            inputs
                .browser_modules
                .iter()
                .map(|module| module.name().into()),
        );
        browser_modules.extend(inputs.browser_modules);
        names.insert(id, name.clone());
        if inputs.is_c_library {
            if !synchronized.sources.is_empty() || !macro_plugins.is_empty() {
                return Err(format!("Xcode target {label:?} mixes a C library with Swift sources or macro plugins. Use a separate C library target.").into());
            }
            c_libraries.push(
                project
                    .c_library(
                        name,
                        target,
                        project_paths,
                        &inputs.sources,
                        &inputs.headers,
                        dependencies,
                    )
                    .map_err(|error| format!("Xcode C target {label:?}: {error}"))?,
            );
            continue;
        }
        let paths = project
            .swift_paths(&inputs.sources, project_paths, synchronized.sources)
            .map_err(|error| format!("Xcode target {label:?} ({name}): {error}"))?;
        if paths.is_empty() {
            return Err(
                format!("Xcode target {label:?} has no Swift files in Compile Sources.").into(),
            );
        }
        let module = SwiftModule {
            name,
            paths,
            dependencies,
            language_mode,
            macro_plugins,
        };
        if id == app_id {
            app = Some(module);
        } else {
            libraries.push(module);
        }
    }
    let mut fonts = bundle_files
        .iter()
        .filter(|(destination, _)| super::is_font(destination))
        .map(|(_, source)| source.clone())
        .collect::<Vec<_>>();
    fonts.sort();
    fonts.dedup();
    let app_project = &projects[app_id.project];
    let api_info_plist =
        app_info::api_plist(app_project, app_project.model.object(app_id.id)?, scope)?;
    Ok(Sources {
        root: scope.to_owned(),
        app: app.ok_or("Missing imported Xcode application module.")?,
        target_name: Some(name.to_owned()),
        libraries,
        c_libraries,
        browser_modules,
        host_tools,
        catalogs: Some(catalogs),
        font_paths: Some(fonts),
        skipped_sdk_links,
        api_info_plist,
        privacy_manifests,
        bundle_files,
    })
}

fn insert_bundle_file(
    files: &mut BTreeMap<PathBuf, PathBuf>,
    destination: PathBuf,
    source: &Path,
) -> Result<()> {
    let existing = files
        .entry(destination.clone())
        .or_insert_with(|| source.to_owned());
    if *existing != source {
        return Err(format!(
            "More than one bundle resource would occupy {}.",
            destination.display()
        )
        .into());
    }
    Ok(())
}

impl Project {
    fn add_bundle_resources(
        &self,
        entry: &str,
        paths: &ProjectPaths<'_>,
        directory: &Path,
        files: &mut BTreeMap<PathBuf, PathBuf>,
    ) -> Result<()> {
        let reference = self
            .object(entry)?
            .file_ref
            .as_deref()
            .ok_or("Use file references in the target's Copy Bundle Resources phase.")?;
        let file = self.object(reference)?;
        let mut add_file = |id, path: &Path, destination| {
            let resolved = self.reference_path(id, path, paths)?;
            if !resolved.is_file() {
                return Err(
                    format!("Bundle resource {} must be a file.", resolved.display()).into(),
                );
            }
            insert_bundle_file(files, destination, resolved.strip_prefix(paths.scope)?)
        };
        if file.isa == "PBXVariantGroup" {
            let label = file.label(reference);
            if file.children.is_empty() {
                return Err(format!("Localized strings group {label:?} has no variants.").into());
            }
            for id in &file.children {
                let child = self.object(id)?;
                if child.isa == "PBXFileReference"
                    && let Some(path) = child.path.as_deref()
                    && path.extension().is_some_and(|ext| ext == "strings")
                    && let Some(locale) = path.parent().and_then(Path::file_name)
                    && Path::new(locale)
                        .extension()
                        .is_some_and(|ext| ext == "lproj")
                    && let Some(filename) = path.file_name()
                {
                    add_file(id, path, directory.join(locale).join(filename))?;
                } else {
                    return Err(format!(
                        "Localized strings group {label:?} needs a .strings file inside a .lproj directory for variant {:?}.",
                        child.label(id)
                    ).into());
                };
            }
        } else {
            let path = file
                .path
                .as_deref()
                .ok_or("A Copy Bundle Resources entry has no path. Re-add the file in Xcode.")?;
            let filename = path
                .file_name()
                .ok_or("Xcode bundle resource has no filename.")?;
            add_file(reference, path, directory.join(filename))?;
        }
        Ok(())
    }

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
        if let Some(Component::Normal(name)) = components.next()
            && components.next().is_none()
            && path.extension().is_some_and(|actual| actual == extension)
        {
            return Ok(PathBuf::from(name));
        }
        Err(format!(
            "Unsupported Xcode bundle resource destination {}.",
            path.display()
        )
        .into())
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

    fn build_settings(&self, target: &Object) -> Result<macros::BuildSettings<'_>> {
        let config = self.configuration(target, None)?;
        let project_config = self.configuration(
            self.object(&self.root_object)?,
            config.and_then(|config| config.name.as_deref()),
        )?;
        Ok(macros::BuildSettings {
            target: config.and_then(|config| config.build_settings.as_ref()),
            project: project_config.and_then(|config| config.build_settings.as_ref()),
        })
    }

    fn swift_module_settings(&self, target: &Object) -> Result<(String, SwiftLanguageMode)> {
        let name = target
            .name
            .as_deref()
            .ok_or("A local Xcode target has no name.")?;
        let settings = self.build_settings(target)?;
        let setting = |key: &str| settings.string(key);
        for key in ["SWIFT_OBJC_BRIDGING_HEADER", "MODULEMAP_FILE"] {
            if let Some(value) =
                setting(key).filter(|value| !value.is_empty() && *value != "$(inherited)")
            {
                return Err(format!("Target {name:?} has unsupported platform-specific Swift setting {key} ({value:?}).").into());
            }
        }
        let module = Self::swift_module_name(target, &settings)?;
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

    fn swift_module_name(target: &Object, settings: &macros::BuildSettings<'_>) -> Result<String> {
        let name = target
            .name
            .as_deref()
            .ok_or("A local Xcode target has no name.")?;
        let setting = |key: &str| settings.string(key);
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
        Ok(module)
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

    fn swift_paths(
        &self,
        files: &[&str],
        paths: &ProjectPaths<'_>,
        mut synchronized: Vec<PathBuf>,
    ) -> Result<Vec<PathBuf>> {
        for file in files {
            synchronized.extend(self.source_path(file, paths)?);
        }
        synchronized.sort();
        synchronized.dedup();
        Ok(synchronized)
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
    fn is_application(&self) -> bool {
        self.isa == "PBXNativeTarget"
            && self.product_type.as_deref() == Some("com.apple.product-type.application")
    }

    fn package_product_name(&self) -> Option<&str> {
        if self.isa != "XCSwiftPackageProductDependency" {
            return None;
        }
        self.product_name.as_deref()
    }

    fn framework_name(&self) -> Option<&str> {
        if !matches!(self.isa.as_str(), "PBXFileReference" | "PBXReferenceProxy")
            || matches!(
                self.source_tree.as_deref(),
                Some("SDKROOT" | "DEVELOPER_DIR")
            )
        {
            return None;
        }
        let path = self.path.as_deref()?;
        match path.extension()?.to_str()? {
            "framework" | "xcframework" => path.file_stem()?.to_str(),
            "a" => path.file_stem()?.to_str()?.strip_prefix("lib"),
            _ => None,
        }
    }

    fn can_bundle_files(&self, is_app: bool) -> bool {
        is_app
            || self.is_resource_bundle()
            || self.product_type.as_deref() == Some("com.apple.product-type.framework")
    }

    fn is_swift_library_product(&self) -> bool {
        self.isa == "PBXNativeTarget"
            && matches!(
                self.product_type.as_deref(),
                Some(
                    "com.apple.product-type.framework"
                        | "com.apple.product-type.library.static"
                        | "com.apple.product-type.library.dynamic"
                )
            )
    }

    fn is_resource_bundle(&self) -> bool {
        self.isa == "PBXNativeTarget"
            && self.product_type.as_deref() == Some("com.apple.product-type.bundle")
    }

    fn applies_to(&self, target_platform: &str) -> bool {
        self.platform_filter
            .as_deref()
            .is_none_or(|platform| platform == target_platform)
            && (self.platform_filters.is_empty()
                || self
                    .platform_filters
                    .iter()
                    .any(|platform| platform == target_platform))
    }

    fn native_sdk_link(&self) -> Option<(&str, &Path)> {
        let source_tree = self.source_tree.as_deref()?;
        let path = self.path.as_deref()?;
        if self.isa != "PBXFileReference" || !matches!(source_tree, "SDKROOT" | "DEVELOPER_DIR") {
            return None;
        }

        // Classify the declared path without resolving it against the installed Xcode.
        let mut components = Vec::new();
        for component in path.components() {
            match component {
                Component::Normal(part) => {
                    let part = part.to_str()?;
                    if part.contains('$') {
                        return None;
                    }
                    components.push(part);
                }
                Component::CurDir => {}
                Component::ParentDir => {
                    components.pop()?;
                }
                _ => return None,
            }
        }

        let sdk_path = match (source_tree, components.as_slice()) {
            ("SDKROOT", sdk_path) => sdk_path,
            (
                "DEVELOPER_DIR",
                [
                    "Platforms",
                    platform,
                    "Developer",
                    "SDKs",
                    sdk,
                    sdk_path @ ..,
                ],
            ) if is_iphone_sdk(platform, sdk) => sdk_path,
            _ => return None,
        };
        let is_sdk_product = match sdk_path {
            ["System", "Library", "Frameworks", framework] => Path::new(framework)
                .extension()
                .is_some_and(|ext| ext == "framework"),
            ["usr", "lib", directories @ .., library] => {
                matches!(
                    Path::new(library).extension().and_then(|ext| ext.to_str()),
                    Some("tbd" | "a" | "dylib")
                ) && !directories
                    .iter()
                    .any(|dir| dir.ends_with(".xcframework") || dir.ends_with(".framework"))
            }
            _ => false,
        };
        is_sdk_product.then_some((source_tree, path))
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

fn is_iphone_sdk(platform: &str, sdk: &str) -> bool {
    let platform_name = match platform {
        "iPhoneOS.platform" => "iPhoneOS",
        "iPhoneSimulator.platform" => "iPhoneSimulator",
        _ => return false,
    };
    sdk.strip_suffix(".sdk")
        .and_then(|name| name.strip_prefix(platform_name))
        .is_some_and(|version| {
            version.is_empty()
                || version
                    .split('.')
                    .all(|part| !part.is_empty() && part.bytes().all(|byte| byte.is_ascii_digit()))
        })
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

    fn sources(project: &Path, target: &str) -> Result<Sources> {
        super::sources(project, target, None, XcodePreviewOptions::default())
    }

    #[test]
    fn studio_selects_the_owning_project_when_app_target_names_match() {
        let scratch = super::super::Scratch::new().unwrap();
        let workspace = scratch.0.join("Preview.xcworkspace");
        fs::create_dir(&workspace).unwrap();
        fs::write(
            workspace.join("contents.xcworkspacedata"),
            r#"<Workspace><FileRef location="group:First/App.xcodeproj"/><FileRef location="group:Second/App.xcodeproj"/></Workspace>"#,
        ).unwrap();
        for directory in ["First", "Second"] {
            let project = scratch.0.join(directory).join("App.xcodeproj");
            fs::create_dir_all(&project).unwrap();
            fs::write(
                project.parent().unwrap().join("App.swift"),
                "import SwiftUI",
            )
            .unwrap();
            fs::write(project.join("project.pbxproj"), serde_json::json!({
                "rootObject": "Project",
                "objects": {
                    "Project": {"isa":"PBXProject","mainGroup":"Root","targets":["App","Library"]},
                    "Root": {"isa":"PBXGroup","sourceTree":"<group>"},
                    "App": {"isa":"PBXNativeTarget","name":"Preview","productType":"com.apple.product-type.application","buildPhases":["Compile"]},
                    "Library": {"isa":"PBXNativeTarget","name":"Model","productType":"com.apple.product-type.framework"},
                    "Compile": {"isa":"PBXSourcesBuildPhase","files":["SourceEntry"]},
                    "SourceEntry": {"isa":"PBXBuildFile","fileRef":"Source"},
                    "Source": {"isa":"PBXFileReference","path":"App.swift","sourceTree":"SOURCE_ROOT"}
                }
            }).to_string()).unwrap();
        }
        let targets = application_targets(&workspace).unwrap();
        assert_eq!(targets.as_array().unwrap().len(), 2);
        assert_eq!(targets[0]["name"], "Preview");
        assert_eq!(targets[1]["name"], "Preview");
        assert_ne!(targets[0]["project"], targets[1]["project"]);
        assert!(
            sources(&workspace, "Preview")
                .err()
                .unwrap()
                .to_string()
                .contains("ambiguous")
        );
        let second = Path::new(targets[1]["project"].as_str().unwrap());
        let selected = super::sources(
            &workspace,
            "Preview",
            Some(second),
            XcodePreviewOptions::default(),
        )
        .unwrap();
        assert_eq!(selected.app.paths, [PathBuf::from("Second/App.swift")]);
    }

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
            source.catalogs.unwrap()[Path::new("")],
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
    fn stages_dependency_catalogs_and_fonts_by_product_for_projects_and_workspaces() {
        use super::super::{stage_assets, stage_bundle_files, stage_fonts};

        let project = dependency_fixture();
        let workspace = project.with_extension("xcworkspace");
        for (input, target) in [
            (&project, "DependencyPreview"),
            (&workspace, "WorkspacePreview"),
        ] {
            let source = sources(input, target).unwrap();
            let scratch = Scratch::new().unwrap();
            let staged = stage_assets(&source, &scratch.0).unwrap();
            let app = serde_json::to_value(staged.index(Path::new(""))).unwrap();
            let widgets =
                serde_json::to_value(staged.index(Path::new("PreviewWidgets.framework"))).unwrap();
            let palette =
                serde_json::to_value(staged.index(Path::new("PreviewPalette.bundle"))).unwrap();
            assert_ne!(app["colors"]["Panel"], widgets["colors"]["Panel"]);
            assert_ne!(widgets["colors"]["Panel"], palette["colors"]["Panel"]);
            let app_variants = app["names"]["Tile"]["variants"].as_array().unwrap();
            let widget_variants = widgets["names"]["Tile"]["variants"].as_array().unwrap();
            assert_eq!(app_variants.len(), 2);
            assert_eq!(widget_variants.len(), 2);
            for (scale, (app, framework)) in [1, 3]
                .into_iter()
                .zip(app_variants.iter().zip(widget_variants))
            {
                assert_eq!(app["scale"].as_f64(), Some(f64::from(scale)));
                assert_eq!(app["scale"], framework["scale"]);
                assert_ne!(app["path"], framework["path"]);
            }
            let bundle = scratch.0.join("App.app");
            let font = PathBuf::from("PreviewWidgets.framework/AtkinsonHyperlegible-Regular.ttf");
            assert_eq!(
                stage_bundle_files(&source, &bundle).unwrap().as_slice(),
                std::slice::from_ref(&font)
            );
            assert!(bundle.join("PreviewPalette.bundle").is_dir());
            assert_eq!(
                fs::read(bundle.join(&font)).unwrap(),
                fs::read(source.root.join(&source.bundle_files[&font])).unwrap()
            );
            let fonts = stage_fonts(&source, &scratch.0).unwrap();
            assert_eq!(
                fonts.resources.names().collect::<Vec<_>>(),
                ["AtkinsonHyperlegible-Regular"]
            );
        }
    }

    #[test]
    fn imports_synchronized_resources_in_framework_and_bundle_targets() {
        use super::super::{copy_tree, stage_bundle_files};
        use serde_json::json;

        let fixture = dependency_fixture();
        let scratch = Scratch::new().unwrap();
        copy_tree(fixture.parent().unwrap(), &scratch.0).unwrap();
        let project = scratch.0.join(fixture.file_name().unwrap());
        let pbxproj = project.join("project.pbxproj");
        let converted = checked(
            Command::new("/usr/bin/plutil")
                .args(["-convert", "json", "-o", "-", "--"])
                .arg(&pbxproj)
                .output()
                .unwrap(),
            "Reading project.pbxproj",
        )
        .unwrap();
        let mut model: Value = serde_json::from_str(&converted).unwrap();
        let objects = model["objects"].as_object_mut().unwrap();
        for (target, resources, folder) in [
            (
                "D00000000000000000000003",
                "D00000000000000000000030",
                "Libraries/Widgets",
            ),
            (
                "D00000000000000000000032",
                "D00000000000000000000031",
                "Libraries/Palette",
            ),
        ] {
            objects.get_mut(resources).unwrap()["files"] = json!([]);
            objects.get_mut(target).unwrap()["fileSystemSynchronizedGroups"] = json!([folder]);
            objects.insert(folder.into(), json!({
                "isa": "PBXFileSystemSynchronizedRootGroup", "sourceTree": "SOURCE_ROOT", "path": folder
            }));
        }
        fs::write(&pbxproj, model.to_string()).unwrap();

        let source = sources(&project, "DependencyPreview").unwrap();
        let catalogs = source.catalogs.as_ref().unwrap();
        assert_eq!(
            catalogs[Path::new("PreviewWidgets.framework")],
            [PathBuf::from("Libraries/Widgets/WidgetAssets.xcassets")]
        );
        assert_eq!(
            catalogs[Path::new("PreviewPalette.bundle")],
            [PathBuf::from("Libraries/Palette/PaletteAssets.xcassets")]
        );
        assert_eq!(
            source.font_paths.as_ref().unwrap(),
            &[PathBuf::from(
                "Libraries/Widgets/AtkinsonHyperlegible-Regular.ttf"
            )]
        );
        let bundle = scratch.0.join("App.app");
        assert_eq!(
            stage_bundle_files(&source, &bundle).unwrap(),
            [PathBuf::from(
                "PreviewWidgets.framework/AtkinsonHyperlegible-Regular.ttf"
            )]
        );
        assert!(bundle.join("PreviewPalette.bundle").is_dir());

        fs::write(scratch.0.join("Libraries/Palette/NotAResource.swift"), "").unwrap();
        let error = sources(&project, "DependencyPreview")
            .err()
            .unwrap()
            .to_string();
        assert!(
            error.contains("Resource bundle \"PreviewPalette\" must contain only resources"),
            "{error}"
        );
    }

    #[test]
    fn validates_localized_bundle_destinations_and_source_scope() {
        let fixture =
            Path::new(env!("CARGO_MANIFEST_DIR")).join("../examples/xcode-bundle-resources");
        let root = Scratch::new().unwrap();
        super::super::copy_tree(&fixture, &root.0).unwrap();
        let project = root.0.join("BundleResourcesPreview.xcodeproj");
        let pbxproj = project.join("project.pbxproj");
        let original = fs::read_to_string(&pbxproj).unwrap();
        let target = "BundleResourcesPreview";
        let input = sources(&project, target).unwrap();
        assert_eq!(input.bundle_files.len(), 13);
        assert_eq!(
            input.bundle_files[Path::new("ResourceKit.framework/ja.lproj/Preview.strings")],
            Path::new("Framework/ja.lproj/Preview.strings")
        );

        let duplicate = root.0.join("App/Other/en.lproj/Preview.strings");
        fs::create_dir_all(duplicate.parent().unwrap()).unwrap();
        fs::write(duplicate, r#""greeting" = "Duplicate";"#).unwrap();
        fs::write(
            &pbxproj,
            original.replacen(
                "ko.lproj/Preview.strings",
                "Other/en.lproj/Preview.strings",
                1,
            ),
        )
        .unwrap();
        let error = sources(&project, target).err().unwrap().to_string();
        assert!(
            error.contains("More than one bundle resource would occupy en.lproj/Preview.strings"),
            "{error}"
        );

        fs::write(pbxproj, original).unwrap();
        let app_variant = root.0.join("App/en.lproj/Preview.strings");
        let outside = Scratch::new().unwrap();
        let external = outside.0.join("Preview.strings");
        fs::rename(&app_variant, &external).unwrap();
        std::os::unix::fs::symlink(external, app_variant).unwrap();
        let error = sources(&project, target).err().unwrap().to_string();
        assert!(
            error.contains("resolves outside the Xcode input directory"),
            "{error}"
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
    fn stages_app_framework_and_dependency_bundle_files() {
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
                "Resources": {"isa":"PBXResourcesBuildPhase","files":["CopyBundle","CopyManifest","CopyGIF"]},
                "CopyBundle": {"isa":"PBXBuildFile","fileRef":"PrivacyProduct"},
                "PrivacyProduct": {"isa":"PBXFileReference","path":"SDKPrivacy.bundle","sourceTree":"BUILT_PRODUCTS_DIR"},
                "CopyManifest": {"isa":"PBXBuildFile","fileRef":"Manifest"},
                "Manifest": {"isa":"PBXFileReference","path":PRIVACY_MANIFEST,"sourceTree":"SOURCE_ROOT"},
                "CopyGIF": {"isa":"PBXBuildFile","fileRef":"GIF"},
                "GIF": {"isa":"PBXFileReference","path":"App.GIF","sourceTree":"SOURCE_ROOT"}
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
                "FrameworkResources": {"isa":"PBXResourcesBuildPhase","files":["CopyFrameworkPrivacy","CopyGIF"]},
                "CopyGIF": {"isa":"PBXBuildFile","fileRef":"GIF"},
                "GIF": {"isa":"PBXFileReference","path":"Metadata/Animation.gif","sourceTree":"SOURCE_ROOT"},
                "CopyFrameworkPrivacy": {"isa":"PBXBuildFile","fileRef":"FrameworkManifest"},
                "FrameworkManifest": {"isa":"PBXFileReference","path":PRIVACY_MANIFEST,"sourceTree":"SOURCE_ROOT"},
                "PrivacyDependency": {"isa":"PBXTargetDependency","target":"Privacy"},
                "Privacy": {"isa":"PBXNativeTarget","name":"SDK Privacy","productReference":"PrivacyProduct",
                            "productType":"com.apple.product-type.bundle","buildPhases":["BundleResources"]},
                "PrivacyProduct": {"isa":"PBXFileReference","path":"SDKPrivacy.bundle","sourceTree":"BUILT_PRODUCTS_DIR"},
                "BundleResources": {"isa":"PBXResourcesBuildPhase","files":["CopyBundlePrivacy","CopyBundleData","CopyGIF"]},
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
        let gif = include_bytes!("../../../../examples/ios-gif/Resources/Sequence.gif");
        fs::write(root.0.join("App.GIF"), gif).unwrap();
        fs::write(root.0.join("SDK/Metadata/Animation.gif"), gif).unwrap();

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
        let gifs = [
            PathBuf::from("App.GIF"),
            PathBuf::from("SDK.framework/Animation.gif"),
            PathBuf::from("SDKPrivacy.bundle/Animation.gif"),
        ];
        let staged_files = stage_bundle_files(&input, &bundle).unwrap();
        assert_eq!(staged_files.len(), 4);
        for path in gifs {
            assert!(staged_files.contains(&path));
            assert_eq!(fs::read(bundle.join(path)).unwrap(), gif);
        }
        assert!(staged_files.contains(&data));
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
        let widgets_id = target_id.clone();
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
        let root = importer
            .application_target("WorkspacePreview", None)
            .unwrap();
        let graph = importer.dependency_graph(root).unwrap();
        let widgets = TargetRef {
            project: 1,
            id: &widgets_id,
        };
        assert!(graph.iter().any(|(target, _)| *target == widgets));
        let (_, app) = graph.iter().find(|(target, _)| *target == root).unwrap();
        let framework_dependencies = app
            .dependencies
            .iter()
            .filter(|dependency| {
                !projects[dependency.project]
                    .model
                    .object(dependency.id)
                    .unwrap()
                    .is_resource_bundle()
            })
            .copied()
            .collect::<Vec<_>>();
        assert!(framework_dependencies == [widgets]);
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
        let app = importer
            .application_target("WorkspacePreview", None)
            .unwrap();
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
        let fixture = dependency_fixture();
        super::super::copy_tree(fixture.parent().unwrap(), &scratch.0).unwrap();
        let workspace = scratch
            .0
            .join("DependencyPreview.xcodeproj/project.xcworkspace");
        fs::create_dir_all(&workspace).unwrap();
        fs::write(
            workspace.join("contents.xcworkspacedata"),
            r#"<Workspace version="1.0"><FileRef location="self:"/></Workspace>"#,
        )
        .unwrap();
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
        let target = project.object("Target").unwrap();
        assert_eq!(
            project.swift_module_settings(target).unwrap(),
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
                .swift_module_settings(project.object("Target").unwrap())
                .unwrap()
                .1,
            SwiftLanguageMode::V6
        );
    }

    #[test]
    fn recognizes_only_native_ios_sdk_link_paths() {
        for (root, path, native) in [
            (
                "SDKROOT",
                "System/Library/Frameworks/PDFKit.framework",
                true,
            ),
            ("SDKROOT", "./usr//lib/libz.tbd", true),
            (
                "SDKROOT",
                "usr/lib/../lib/updaters/libSavageUpdater_iOS_static.a",
                true,
            ),
            (
                "DEVELOPER_DIR",
                "Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk/System/Library/Frameworks/CFNetwork.framework",
                true,
            ),
            (
                "DEVELOPER_DIR",
                "./Platforms//iPhoneSimulator.platform/Developer/SDKs/iPhoneSimulator27.2.sdk/usr/lib/libz.dylib",
                true,
            ),
            ("SDKROOT", "Vendor/UIKit.framework", false),
            (
                "SDKROOT",
                "/System/Library/Frameworks/UIKit.framework",
                false,
            ),
            (
                "SDKROOT",
                "../System/Library/Frameworks/UIKit.framework",
                false,
            ),
            (
                "SDKROOT",
                "System/Library/Frameworks/../../../Vendor/UIKit.framework",
                false,
            ),
            (
                "SDKROOT",
                "System/Library/Frameworks/Vendor.xcframework",
                false,
            ),
            (
                "SDKROOT",
                "usr/lib/Vendor.xcframework/ios-arm64/libVendor.a",
                false,
            ),
            ("SDKROOT", "usr/lib/$(VENDOR).tbd", false),
            ("DEVELOPER_DIR", "Library/Frameworks/UIKit.framework", false),
            (
                "DEVELOPER_DIR",
                "Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/System/Library/Frameworks/UIKit.framework",
                false,
            ),
            (
                "DEVELOPER_DIR",
                "Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneSimulator.sdk/usr/lib/libz.tbd",
                false,
            ),
            (
                "DEVELOPER_DIR",
                "Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOSVendor.sdk/usr/lib/libz.tbd",
                false,
            ),
            (
                "<group>",
                "System/Library/Frameworks/UIKit.framework",
                false,
            ),
            ("SOURCE_ROOT", "usr/lib/libVendor.a", false),
        ] {
            let file: Object = serde_json::from_value(serde_json::json!({
                "isa": "PBXFileReference", "sourceTree": root, "path": path
            }))
            .unwrap();
            assert_eq!(file.native_sdk_link().is_some(), native, "{root}/{path}");
        }
    }

    #[test]
    fn stages_a_c_target_with_its_public_headers_and_preprocessor_definitions() {
        use serde_json::json;

        let sample = super::super::Scratch::new().unwrap();
        let bundle = sample.0.join("Preview.xcodeproj");
        fs::create_dir(&bundle).unwrap();
        fs::create_dir_all(sample.0.join(".build/Checkout/Include")).unwrap();
        for (path, text) in [
            ("App.swift", "import PortableC"),
            (".build/Checkout/Codec.c", "#include \"Codec.h\"\n"),
            (
                ".build/Checkout/Codec.h",
                "unsigned int encoded_width(void);\n",
            ),
            (
                ".build/Checkout/Include/Codec.h",
                "#include \"../Codec.h\"\n",
            ),
        ] {
            fs::write(sample.0.join(path), text).unwrap();
        }
        let project = json!({
            "rootObject":"Project",
            "objects":{
                "Project":{"isa":"PBXProject","mainGroup":"Root","targets":["App","Codec"]},
                "Root":{"isa":"PBXGroup","sourceTree":"<group>"},
                "App":{"isa":"PBXNativeTarget","name":"App","productType":"com.apple.product-type.application",
                       "buildPhases":["AppSources"],"dependencies":["CodecDependency"]},
                "AppSources":{"isa":"PBXSourcesBuildPhase","files":["CompileApp"]},
                "CompileApp":{"isa":"PBXBuildFile","fileRef":"Swift"},
                "Swift":{"isa":"PBXFileReference","path":"App.swift","sourceTree":"SOURCE_ROOT"},
                "CodecDependency":{"isa":"PBXTargetDependency","target":"Codec"},
                "Codec":{"isa":"PBXNativeTarget","name":"PortableC","productType":"com.apple.product-type.framework",
                         "buildPhases":["Headers","Sources"],"buildConfigurationList":"CodecConfigurations"},
                "CodecConfigurations":{"isa":"XCConfigurationList","buildConfigurations":["CodecConfig"]},
                "CodecConfig":{"isa":"XCBuildConfiguration","name":"Debug","buildSettings":{
                    "GCC_C_LANGUAGE_STANDARD":"gnu11",
                    "GCC_PREPROCESSOR_DEFINITIONS":["ENCODED_WIDTH=32"],
                    "SRCROOT":".build/Checkout",
                    "HEADER_SEARCH_PATHS":["$(SRCROOT)/Include"],
                    "OTHER_CFLAGS":["-fmodule-name=PortableC"]
                }},
                "Headers":{"isa":"PBXHeadersBuildPhase","files":["ExposeCodec"]},
                "ExposeCodec":{"isa":"PBXBuildFile","fileRef":"CodecHeader","settings":{"ATTRIBUTES":["Public"]}},
                "CodecHeader":{"isa":"PBXFileReference","path":".build/Checkout/Include/Codec.h","sourceTree":"SOURCE_ROOT"},
                "Sources":{"isa":"PBXSourcesBuildPhase","files":["CompileCodec"]},
                "CompileCodec":{"isa":"PBXBuildFile","fileRef":"CodecFile"},
                "CodecFile":{"isa":"PBXFileReference","path":".build/Checkout/Codec.c","sourceTree":"SOURCE_ROOT"}
            }
        });
        fs::write(bundle.join("project.pbxproj"), project.to_string()).unwrap();
        let input = sources(&bundle, "App").unwrap();
        assert!(input.libraries.is_empty());
        assert_eq!(input.app.dependencies, ["PortableC"]);
        let [library] = input.c_libraries.as_slice() else {
            panic!("Expected one C library");
        };
        let package = super::super::Scratch::new().unwrap();
        let declaration = stage_c_library(&input.root, &package.0, library).unwrap();
        assert!(declaration.contains(r#".define("ENCODED_WIDTH", to: "32")"#));
        assert!(declaration.contains(r#".headerSearchPath("SourceTree/Include")"#));
        assert!(declaration.contains(r#""-std=gnu11""#));
        let target = package.0.join("Modules/PortableC");
        assert!(target.join("SourceTree/Codec.h").is_file());
        assert!(target.join("SourceTree/Include/Codec.h").is_file());
        let public = fs::read_to_string(target.join("include/InlayPublic.h")).unwrap();
        assert!(public.contains("#define ENCODED_WIDTH 32"));
        assert!(public.contains(r#"#include "../SourceTree/Include/Codec.h""#));
    }

    #[test]
    fn attaches_browser_modules_to_the_importing_xcode_target_without_staging_native_code() {
        use serde_json::json;

        let root = super::super::Scratch::new().unwrap();
        let bundle = root.0.join("Preview.xcodeproj");
        fs::create_dir(&bundle).unwrap();
        fs::write(root.0.join("App.swift"), "import Images").unwrap();
        fs::write(root.0.join("Images.swift"), "import Kingfisher").unwrap();
        let mut project = json!({
            "rootObject": "Project",
            "objects": {
                "Project": {"isa":"PBXProject","mainGroup":"Root","targets":["App","Images","Kingfisher"]},
                "Root": {"isa":"PBXGroup","sourceTree":"<group>"},
                "App": {"isa":"PBXNativeTarget","name":"App","productType":"com.apple.product-type.application",
                        "buildPhases":["AppSources"],"dependencies":["ImagesDependency"]},
                "ImagesDependency": {"isa":"PBXTargetDependency","target":"Images"},
                "AppSources": {"isa":"PBXSourcesBuildPhase","files":["AppBuild"]},
                "AppBuild": {"isa":"PBXBuildFile","fileRef":"AppSource"},
                "AppSource": {"isa":"PBXFileReference","path":"App.swift","sourceTree":"SOURCE_ROOT"},
                "Images": {"isa":"PBXNativeTarget","name":"Images","productType":"com.apple.product-type.framework",
                           "buildPhases":["ImagesSources","Link","Embed"],"dependencies":["KingfisherDependency"]},
                "ImagesSources": {"isa":"PBXSourcesBuildPhase","files":["ImagesBuild"]},
                "ImagesBuild": {"isa":"PBXBuildFile","fileRef":"ImagesSource"},
                "ImagesSource": {"isa":"PBXFileReference","path":"Images.swift","sourceTree":"SOURCE_ROOT"},
                "KingfisherDependency": {"isa":"PBXTargetDependency","target":"Kingfisher"},
                "Kingfisher": {"isa":"PBXNativeTarget","name":"Kingfisher","productType":"com.apple.product-type.framework",
                               "productReference":"KingfisherProduct","buildPhases":["Headers"]},
                "Headers": {"isa":"PBXHeadersBuildPhase","files":["NativeHeader"]},
                "Link": {"isa":"PBXFrameworksBuildPhase","files":["LinkKingfisher"]},
                "Embed": {"isa":"PBXCopyFilesBuildPhase","files":["LinkKingfisher"]},
                "LinkKingfisher": {"isa":"PBXBuildFile","fileRef":"KingfisherProduct"},
                "KingfisherProduct": {"isa":"PBXFileReference","path":"Kingfisher.framework","sourceTree":"BUILT_PRODUCTS_DIR"}
            }
        });
        let pbxproj = bundle.join("project.pbxproj");
        fs::write(&pbxproj, project.to_string()).unwrap();
        let input = sources(&bundle, "App").unwrap();
        assert!(input.browser_modules.contains(&BrowserModule::Kingfisher));
        assert_eq!(input.app.dependencies, ["Images"]);
        assert_eq!(input.libraries.len(), 1);
        assert_eq!(input.libraries[0].dependencies, ["Kingfisher"]);

        project["objects"]["Kingfisher"]["name"] = json!("UIKitNavigationShim");
        project["objects"]["KingfisherProduct"]["path"] = json!("UIKitNavigationShim.framework");
        fs::write(root.0.join("Images.swift"), "import UIKitNavigationShim").unwrap();
        fs::write(&pbxproj, project.to_string()).unwrap();
        let input = sources(&bundle, "App").unwrap();
        assert!(
            input
                .browser_modules
                .contains(&BrowserModule::UIKitNavigationShim)
        );
        assert_eq!(input.libraries.len(), 1);
        assert_eq!(input.libraries[0].dependencies, ["UIKitNavigationShim"]);

        project["objects"]["Project"]["targets"] = json!(["App", "Images"]);
        project["objects"]["Images"]["dependencies"] = json!([]);
        project["objects"]["KingfisherProduct"]["path"] = json!("Vendor/Kingfisher.xcframework");
        project["objects"]["KingfisherProduct"]["sourceTree"] = json!("SOURCE_ROOT");
        fs::write(root.0.join("Images.swift"), "import Kingfisher").unwrap();
        fs::write(&pbxproj, project.to_string()).unwrap();
        let input = sources(&bundle, "App").unwrap();
        assert!(input.browser_modules.contains(&BrowserModule::Kingfisher));
        assert_eq!(input.libraries[0].dependencies, ["Kingfisher"]);
    }

    #[test]
    fn selects_each_firebase_telemetry_adapter_independently() {
        use serde_json::json;

        let root = super::super::Scratch::new().unwrap();
        let bundle = root.0.join("Preview.xcodeproj");
        fs::create_dir(&bundle).unwrap();
        fs::write(root.0.join("App.swift"), "import FirebaseAnalytics").unwrap();
        let mut project = json!({
            "rootObject": "Project",
            "objects": {
                "Project": {"isa":"PBXProject","mainGroup":"Root","targets":["App","FirebaseAnalyticsTarget"]},
                "Root": {"isa":"PBXGroup","sourceTree":"<group>"},
                "App": {"isa":"PBXNativeTarget","name":"App","productType":"com.apple.product-type.application",
                        "buildPhases":["Sources","Link","Embed"],"dependencies":["AnalyticsDependency"],
                        "packageProductDependencies":["AnalyticsProduct"]},
                "Sources": {"isa":"PBXSourcesBuildPhase","files":["AppBuild"]},
                "AppBuild": {"isa":"PBXBuildFile","fileRef":"AppSource"},
                "AppSource": {"isa":"PBXFileReference","path":"App.swift","sourceTree":"SOURCE_ROOT"},
                "AnalyticsDependency": {"isa":"PBXTargetDependency","target":"FirebaseAnalyticsTarget"},
                "FirebaseAnalyticsTarget": {"isa":"PBXNativeTarget","name":"FirebaseAnalyticsTarget",
                        "productType":"com.apple.product-type.framework","productReference":"AnalyticsFramework",
                        "buildPhases":["NativeHeaders"]},
                "NativeHeaders": {"isa":"PBXHeadersBuildPhase","files":["AnalyticsHeader"]},
                "AnalyticsFramework": {"isa":"PBXFileReference","path":"FirebaseAnalyticsTarget.framework","sourceTree":"BUILT_PRODUCTS_DIR"},
                "AnalyticsProduct": {"isa":"XCSwiftPackageProductDependency","productName":"FirebaseAnalytics"},
                "Link": {"isa":"PBXFrameworksBuildPhase","files":["LinkAnalytics","LinkMeasurement"]},
                "Embed": {"isa":"PBXCopyFilesBuildPhase","files":["LinkMeasurement"]},
                "LinkAnalytics": {"isa":"PBXBuildFile","productRef":"AnalyticsProduct"},
                "LinkMeasurement": {"isa":"PBXBuildFile","fileRef":"Measurement"},
                "Measurement": {"isa":"PBXFileReference","path":"GoogleAppMeasurement.xcframework","sourceTree":"SOURCE_ROOT"}
            }
        });
        let pbxproj = bundle.join("project.pbxproj");
        fs::write(&pbxproj, project.to_string()).unwrap();
        let default_error = sources(&bundle, "App").err().unwrap().to_string();
        assert!(default_error.contains("GoogleAppMeasurement.xcframework"));
        assert!(default_error.contains("unsupported Swift package product \"FirebaseAnalytics\""));

        let analytics_disabled = XcodePreviewOptions {
            without_firebase_analytics: true,
            ..Default::default()
        };
        let input = super::sources(&bundle, "App", None, analytics_disabled).unwrap();
        assert_eq!(input.app.dependencies, ["FirebaseAnalytics"]);
        assert!(input.libraries.is_empty());
        assert!(
            input
                .browser_modules
                .contains(&BrowserModule::DisabledFirebaseAnalytics)
        );

        project["objects"]["Measurement"]["path"] = json!("FirebaseCrashlytics.xcframework");
        let objects = project["objects"].as_object_mut().unwrap();
        for (build_file, product, path) in [
            ("LinkSessions", "Sessions", "FirebaseSessions.framework"),
            (
                "LinkCoreExtension",
                "CoreExtension",
                "FirebaseCoreExtension.framework",
            ),
        ] {
            objects["Link"]["files"]
                .as_array_mut()
                .unwrap()
                .push(json!(build_file));
            objects["Embed"]["files"]
                .as_array_mut()
                .unwrap()
                .push(json!(build_file));
            objects.insert(
                build_file.into(),
                json!({"isa":"PBXBuildFile","fileRef":product}),
            );
            objects.insert(
                product.into(),
                json!({
                    "isa":"PBXFileReference","path":path,"sourceTree":"BUILT_PRODUCTS_DIR"
                }),
            );
        }
        fs::write(&pbxproj, project.to_string()).unwrap();
        let error = super::sources(&bundle, "App", None, analytics_disabled)
            .err()
            .unwrap()
            .to_string();
        assert!(error.contains("FirebaseCrashlytics.xcframework"));
        assert!(error.contains("FirebaseSessions.framework"));

        let crashlytics_disabled = XcodePreviewOptions {
            without_firebase_crashlytics: true,
            ..Default::default()
        };
        let error = super::sources(&bundle, "App", None, crashlytics_disabled)
            .err()
            .unwrap()
            .to_string();
        assert!(error.contains("unsupported Swift package product \"FirebaseAnalytics\""));

        let telemetry_disabled = XcodePreviewOptions {
            without_firebase_analytics: true,
            without_firebase_crashlytics: true,
        };
        let input = super::sources(&bundle, "App", None, telemetry_disabled).unwrap();
        assert_eq!(
            input.app.dependencies,
            ["FirebaseAnalytics", "FirebaseCrashlytics"]
        );
        assert!(input.libraries.is_empty());

        project["objects"]["CoreExtension"]["path"] = json!("FirebaseCore.framework");
        fs::write(&pbxproj, project.to_string()).unwrap();
        let error = super::sources(&bundle, "App", None, telemetry_disabled)
            .err()
            .unwrap()
            .to_string();
        assert!(error.contains("FirebaseCore.framework"));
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
                "Copy",
                serde_json::json!({"isa": "PBXCopyFilesBuildPhase", "files": ["SDKBuild"]}),
            ),
            (
                "Resources",
                serde_json::json!({"isa": "PBXResourcesBuildPhase", "files": ["SDKBuild"]}),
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
        project.objects.get_mut(&app).unwrap().build_phases.extend([
            "Link".into(),
            "Copy".into(),
            "Resources".into(),
        ]);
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
        let target = importer
            .application_target("DependencyPreview", None)
            .unwrap();
        let error = importer.dependency_graph(target).err().unwrap().to_string();
        assert!(
            error.contains(r#"Target "Widgets" has unsupported build script "Generate Settings""#),
            "{error}"
        );
        assert!(
            error.contains(
                r#"unsupported copied native product "System/Library/Frameworks/PDFKit.framework""#
            ),
            "{error}"
        );
        assert!(
            error.contains(
                r#"unsupported bundle resource "System/Library/Frameworks/PDFKit.framework""#
            ),
            "{error}"
        );
        assert!(!error.contains("platform-specific link item"), "{error}");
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
        let target = importer
            .application_target("DependencyPreview", None)
            .unwrap();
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
            preview.catalogs.unwrap()[Path::new("")],
            [PathBuf::from("App/PreviewAssets.xcassets")]
        );
        assert_eq!(
            other.catalogs.unwrap()[Path::new("")],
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
