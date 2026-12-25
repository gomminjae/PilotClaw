use super::*;

#[derive(Clone, Copy, Eq, Hash, PartialEq)]
pub(super) struct TargetRef<'a> {
    pub(super) project: usize,
    pub(super) id: &'a str,
}

pub(super) struct InputProject {
    pub(super) bundle: PathBuf,
    pub(super) root: PathBuf,
    pub(super) model: Project,
}

#[derive(serde::Serialize)]
pub(super) struct ApplicationTarget<'a> {
    name: &'a str,
    project: &'a Path,
}

pub(super) struct ProjectPaths<'a> {
    pub(super) root: &'a Path,
    pub(super) scope: &'a Path,
    pub(super) main_group: &'a str,
    pub(super) parents: HashMap<&'a str, Vec<&'a str>>,
}

pub(super) struct Importer<'a> {
    pub(super) projects: &'a [InputProject],
    pub(super) paths: Vec<ProjectPaths<'a>>,
    targets: HashSet<TargetRef<'a>>,
    products: HashMap<TargetRef<'a>, TargetRef<'a>>,
    product_paths: HashMap<&'a Path, Vec<TargetRef<'a>>>,
    pub(super) options: XcodePreviewOptions,
}

#[derive(Clone, Copy, Eq, PartialEq)]
enum BrowserLink {
    Native,
    Omit,
    Replace(BrowserModule),
}

impl BrowserLink {
    fn apply(self, modules: &mut BTreeSet<BrowserModule>) -> bool {
        match self {
            Self::Native => false,
            Self::Omit => true,
            Self::Replace(module) => {
                modules.insert(module);
                true
            }
        }
    }
}

const WORKSPACE_PROJECTS: &str = r#"
import json
import sys
from pathlib import Path
import xml.etree.ElementTree as ET

bundle = Path(sys.argv[1])
container = bundle.parent
workspace = ET.parse(bundle / "contents.xcworkspacedata").getroot()
if workspace.tag != "Workspace":
    raise ValueError("Expected a Workspace in contents.xcworkspacedata")

def resolve(location, group):
    style, separator, path = location.partition(":")
    if not separator:
        raise ValueError(f"Invalid workspace location: {location}")
    if style == "group":
        return group / path
    if style == "container":
        return container / path
    if style == "absolute" and Path(path).is_absolute():
        return Path(path)
    if style == "self" and container.suffix == ".xcodeproj":
        return container / path
    raise ValueError(f"Unsupported workspace location: {location}")

def projects(element, group):
    for child in element:
        if child.tag == "Group":
            yield from projects(child, resolve(child.get("location", "group:"), group))
        elif child.tag == "FileRef":
            file = resolve(child.get("location", ""), group)
            if file.suffix == ".xcodeproj":
                yield str(file)

json.dump(list(projects(workspace, container)), sys.stdout)
"#;

pub(super) fn workspace_projects(bundle: &Path, scope: &Path) -> Result<Vec<PathBuf>> {
    let output = Command::new("python3")
        .args(["-I", "-c", WORKSPACE_PROJECTS])
        .arg(bundle)
        .output()?;
    let mut paths: Vec<PathBuf> =
        serde_json::from_str(&checked(output, "Reading contents.xcworkspacedata")?)?;
    for path in &mut paths {
        let canonical = path.canonicalize().map_err(|error| {
            format!(
                "Could not locate workspace project {}: {error}",
                path.display()
            )
        })?;
        if !canonical.starts_with(scope) {
            return Err(format!(
                "Workspace project {} resolves outside its workspace directory.",
                path.display()
            )
            .into());
        }
        *path = canonical;
    }
    paths.sort();
    paths.dedup();
    Ok(paths)
}

impl<'a> Importer<'a> {
    pub(super) fn new(projects: &'a [InputProject], scope: &'a Path) -> Result<Self> {
        let mut importer = Self {
            projects,
            paths: Vec::new(),
            targets: HashSet::new(),
            products: HashMap::new(),
            product_paths: HashMap::new(),
            options: XcodePreviewOptions::default(),
        };
        for (index, input) in projects.iter().enumerate() {
            let project = &input.model;
            let settings = project.object(&project.root_object)?;
            let main_group = settings.main_group.as_deref().ok_or(
                "project.pbxproj is missing its main group. Save the project again in Xcode.",
            )?;
            let mut parents = HashMap::<&str, Vec<&str>>::new();
            for (id, object) in &project.objects {
                if matches!(object.isa.as_str(), "PBXGroup" | "PBXVariantGroup") {
                    for child in &object.children {
                        parents.entry(child).or_default().push(id);
                    }
                }
            }
            importer.paths.push(ProjectPaths {
                root: &input.root,
                scope,
                main_group,
                parents,
            });
            for id in &settings.targets {
                let target = TargetRef { project: index, id };
                importer.targets.insert(target);
                if let Some(product) = project.object(id)?.product_reference.as_deref() {
                    importer.products.insert(
                        TargetRef {
                            project: index,
                            id: product,
                        },
                        target,
                    );
                    let file = project.object(product)?;
                    if file.source_tree.as_deref() == Some("BUILT_PRODUCTS_DIR") {
                        if let Some(path) = file.path.as_deref() {
                            importer.product_paths.entry(path).or_default().push(target);
                        }
                    }
                }
            }
        }
        Ok(importer)
    }

    pub(super) fn application_targets(&self) -> Result<Vec<ApplicationTarget<'a>>> {
        let mut applications = Vec::new();
        for input in self.projects {
            let root = input.model.object(&input.model.root_object)?;
            for id in &root.targets {
                let target = input.model.object(id)?;
                if target.is_application()
                    && let Some(name) = target.name.as_deref()
                {
                    applications.push(ApplicationTarget {
                        name,
                        project: &input.bundle,
                    });
                }
            }
        }
        applications.sort_by(|a, b| a.name.cmp(b.name).then_with(|| a.project.cmp(b.project)));
        Ok(applications)
    }

    pub(super) fn application_target(
        &self,
        name: &str,
        target_project: Option<&Path>,
    ) -> Result<TargetRef<'a>> {
        if let Some(project) = target_project
            && !self.projects.iter().any(|input| input.bundle == project)
        {
            return Err("The selected target project is outside the Xcode input.".into());
        }
        let mut candidates = Vec::new();
        let mut names = Vec::new();
        let mut non_application_match = false;
        for (index, input) in self.projects.iter().enumerate() {
            if target_project.is_some_and(|project| input.bundle != project) {
                continue;
            }
            let project = &input.model;
            let settings = project.object(&project.root_object)?;
            for id in &settings.targets {
                let target = project.object(id)?;
                let Some(label) = target.name.as_deref() else {
                    continue;
                };
                let is_app = target.is_application();
                if label == name {
                    if is_app {
                        candidates.push(TargetRef { project: index, id });
                    } else {
                        non_application_match = true;
                    }
                }
                if self.projects.len() == 1 || is_app {
                    names.push(label);
                }
            }
        }
        match candidates.as_slice() {
            [only] => Ok(*only),
            [] if non_application_match => {
                Err("Choose a native application target with --target.".into())
            }
            [] if names.is_empty() => {
                Err("The Xcode input has no named application targets.".into())
            }
            [] => Err(format!("Unknown target. Available targets: {}.", names.join(", ")).into()),
            _ => {
                let paths = candidates
                    .iter()
                    .map(|t| self.projects[t.project].bundle.display().to_string())
                    .collect::<Vec<_>>()
                    .join(", ");
                Err(format!(
                    "Application target {name:?} is ambiguous across workspace projects: {paths}."
                )
                .into())
            }
        }
    }

    pub(super) fn object(&self, target: TargetRef<'a>) -> Result<&'a Object> {
        self.projects[target.project].model.object(target.id)
    }

    fn proxy_destination(&self, index: usize, proxy_id: &str) -> Result<Option<TargetRef<'a>>> {
        let project = &self.projects[index].model;
        let proxy = project.object(proxy_id)?;
        let (Some(portal), Some(remote_id)) = (
            proxy.container_portal.as_deref(),
            proxy.remote_global_id_string.as_deref(),
        ) else {
            return Ok(None);
        };
        if portal == project.root_object {
            return Ok(Some(TargetRef {
                project: index,
                id: remote_id,
            }));
        }
        if self.projects.len() == 1 {
            return Ok(None);
        }
        let Some(path) = project.object(portal)?.path.as_deref() else {
            return Ok(None);
        };
        let resolved = project.reference_path(portal, path, &self.paths[index])?;
        Ok(self
            .projects
            .iter()
            .position(|input| input.bundle == resolved)
            .map(|project| TargetRef {
                project,
                id: remote_id,
            }))
    }

    fn linked_target(
        &self,
        reference: TargetRef<'a>,
        file: &Object,
    ) -> Result<Option<TargetRef<'a>>> {
        if let Some(&target) = self.products.get(&reference) {
            return Ok(Some(target));
        }
        if file.isa == "PBXReferenceProxy" {
            if let Some(id) = file.remote_ref.as_deref() {
                let target = self.proxy_destination(reference.project, id)?;
                return Ok(target.and_then(|product| self.products.get(&product).copied()));
            }
            return Ok(None);
        }
        if file.source_tree.as_deref() != Some("BUILT_PRODUCTS_DIR") {
            return Ok(None);
        }
        let Some(matches) = file
            .path
            .as_deref()
            .and_then(|path| self.product_paths.get(path))
        else {
            return Ok(None);
        };
        if let [target] = matches.as_slice() {
            return Ok(Some(*target));
        }
        let projects = matches
            .iter()
            .map(|t| self.projects[t.project].bundle.display().to_string())
            .collect::<Vec<_>>()
            .join(", ");
        Err(format!("Ambiguous built product {:?} is declared by {projects}. Use an explicit Xcode product reference.", file.label(reference.id)).into())
    }

    fn browser_link(&self, name: &str) -> BrowserLink {
        if self.options.without_firebase_analytics {
            match name {
                "FirebaseAnalytics" | "FirebaseAnalyticsTarget" | "FirebaseAnalyticsWrapper" => {
                    return BrowserLink::Replace(BrowserModule::DisabledFirebaseAnalytics);
                }
                "GoogleAppMeasurement"
                | "GoogleAppMeasurementIdentitySupport"
                | "GoogleAppMeasurementTarget"
                | "GoogleAdsOnDeviceConversion"
                | "GoogleAdsOnDeviceConversionTarget" => return BrowserLink::Omit,
                _ => {}
            }
        }
        if self.options.without_firebase_crashlytics {
            match name {
                "FirebaseCrashlytics" => {
                    return BrowserLink::Replace(BrowserModule::DisabledFirebaseCrashlytics);
                }
                "FirebaseCrashlyticsSwift"
                | "FirebaseSessions"
                | "FirebaseSessionsObjC"
                | "FirebaseCoreExtension" => return BrowserLink::Omit,
                _ => {}
            }
        }
        BrowserModule::for_name(name)
            .map(BrowserLink::Replace)
            .unwrap_or(BrowserLink::Native)
    }

    fn browser_target(&self, dependency: TargetRef<'a>) -> Result<BrowserLink> {
        let project = &self.projects[dependency.project].model;
        let target = project.object(dependency.id)?;
        let Some(product) = target.product_reference.as_deref() else {
            return Ok(BrowserLink::Native);
        };
        let Some(name) = project.object(product)?.framework_name() else {
            return Ok(BrowserLink::Native);
        };
        let link = self.browser_link(name);
        if link == BrowserLink::Native || !target.is_swift_library_product() {
            return Ok(BrowserLink::Native);
        }
        let settings = project.build_settings(target)?;
        if Project::swift_module_name(target, &settings)
            .is_ok_and(|module| self.browser_link(&module) == link)
        {
            Ok(link)
        } else {
            Ok(BrowserLink::Native)
        }
    }

    pub(super) fn dependency_graph(
        &self,
        app: TargetRef<'a>,
    ) -> Result<Vec<(TargetRef<'a>, BuildInputs<'a>)>> {
        let mut pending = vec![(app, false)];
        let mut active = HashMap::new();
        let mut complete = HashSet::new();
        let mut graph = Vec::new();
        let mut issues = Vec::new();
        while let Some((id, finishing)) = pending.pop() {
            if finishing {
                let inputs = active
                    .remove(&id)
                    .ok_or("Incomplete Xcode dependency graph.")?;
                complete.insert(id);
                graph.push((id, inputs));
                continue;
            }
            if complete.contains(&id) {
                continue;
            }
            let target = self.object(id)?;
            let name = target.name.as_deref().unwrap_or(id.id);
            if active.contains_key(&id) {
                return Err(format!("Xcode dependency cycle includes target {name:?}.").into());
            }
            if id != app && !target.is_resource_bundle() && !target.is_swift_library_product() {
                issues.push(format!("Xcode dependency {name:?} must be a source-only Swift framework or library target, or a resource bundle."));
                complete.insert(id);
                continue;
            }

            let mut inputs = self.build_inputs(id, target, id == app, "ios")?;
            // A downstream Swift target can declare a plugin from a tool reached
            // through this target. Resolve those declarations after walking the graph.
            let mut dependencies = Vec::new();
            for dependency in inputs.dependencies.drain(..) {
                if !target.is_resource_bundle()
                    && self
                        .browser_target(dependency)?
                        .apply(&mut inputs.browser_modules)
                {
                    continue;
                } else if let Some(product) = self.host_tool_product(dependency)? {
                    inputs.host_tools.push((dependency, product));
                } else {
                    dependencies.push(dependency);
                }
            }
            inputs.dependencies = dependencies;
            issues.append(&mut inputs.issues);
            pending.push((id, true));
            pending.extend(
                inputs
                    .dependencies
                    .iter()
                    .rev()
                    .map(|dependency| (*dependency, false)),
            );
            active.insert(id, inputs);
        }
        self.resolve_macro_loads(&mut graph, &mut issues)?;
        if !issues.is_empty() {
            return Err(issues.join("\n").into());
        }
        Ok(graph)
    }

    pub(super) fn build_inputs(
        &self,
        owner: TargetRef<'a>,
        target: &'a Object,
        is_app: bool,
        platform: &str,
    ) -> Result<BuildInputs<'a>> {
        let project = &self.projects[owner.project].model;
        let name = target.name.as_deref().unwrap_or("<unnamed>");
        let is_bundle = target.is_resource_bundle();
        let can_bundle_files = target.can_bundle_files(is_app);
        let can_import_c = platform == "ios" && !is_app && target.is_swift_library_product();
        let mut header_phases = Vec::new();
        let mut inputs = BuildInputs::default();
        for id in &target.dependencies {
            let dependency = project.object(id)?;
            if !dependency.applies_to(platform) {
                continue;
            }
            let local = dependency.target.as_deref().map(|id| TargetRef {
                project: owner.project,
                id,
            });
            let target = if local.is_some_and(|id| self.targets.contains(&id)) {
                local
            } else if let Some(proxy) = dependency.target_proxy.as_deref() {
                self.proxy_destination(owner.project, proxy)?
                    .filter(|id| self.targets.contains(id))
            } else {
                None
            };
            if let Some(id) = target {
                inputs.dependencies.push(id);
            } else {
                let label = dependency
                    .name
                    .as_deref()
                    .or(dependency.target.as_deref())
                    .unwrap_or(id);
                inputs.issues.push(format!("Target {name:?} has an unresolved target dependency {label:?}. Include its project in the selected workspace."));
            }
        }
        for id in &target.package_product_dependencies {
            let product = project.object(id)?;
            if platform == "ios"
                && !is_bundle
                && let Some(product) = product.package_product_name()
                && self
                    .browser_link(product)
                    .apply(&mut inputs.browser_modules)
            {
                continue;
            }
            let label = product.product_name.as_deref().unwrap_or(id);
            inputs.issues.push(format!(
                "Target {name:?} has an unsupported Swift package product {label:?}."
            ));
        }
        if !target.build_rules.is_empty() {
            inputs.issues.push(format!(
                "Target {name:?} uses unsupported custom build rules."
            ));
        }

        for id in &target.build_phases {
            let phase = project.object(id)?;
            match phase.isa.as_str() {
                "PBXSourcesBuildPhase" => {
                    for id in &phase.files {
                        let entry = project.object(id)?;
                        if entry.applies_to(platform) {
                            inputs.sources.push(id);
                            if can_import_c
                                && let Some(reference) = entry.file_ref.as_deref()
                                && project
                                    .object(reference)?
                                    .path
                                    .as_deref()
                                    .and_then(Path::extension)
                                    .is_some_and(|extension| extension == "c")
                            {
                                inputs.is_c_library = true;
                            }
                        }
                    }
                }
                "PBXResourcesBuildPhase" => {
                    for id in &phase.files {
                        let entry = project.object(id)?;
                        if !entry.applies_to(platform) {
                            continue;
                        }
                        let Some(reference) = entry.file_ref.as_deref() else {
                            inputs.issues.push(format!("Target {name:?} has a Copy Bundle Resources entry without a file reference."));
                            continue;
                        };
                        let file = project.object(reference)?;
                        let resource_path = file.path.as_deref();
                        if can_bundle_files
                            && file.isa == "PBXVariantGroup"
                            && file
                                .name
                                .as_deref()
                                .map(Path::new)
                                .or(resource_path)
                                .and_then(Path::extension)
                                .is_some_and(|ext| ext == "strings")
                        {
                            inputs.bundle_files.push(id);
                        } else if file.isa == "PBXFileReference"
                            && resource_path
                                .and_then(Path::file_name)
                                .is_some_and(|part| part == PRIVACY_MANIFEST)
                            && can_bundle_files
                        {
                            inputs.privacy_manifests.push(id);
                        } else if can_bundle_files
                            && file.isa == "PBXFileReference"
                            && resource_path.is_some_and(|path| {
                                super::super::is_font(path)
                                    || path.extension().and_then(|ext| ext.to_str()).is_some_and(
                                        |ext| {
                                            matches!(
                                                ext,
                                                "css" | "js" | "json" | "plist" | "txt" | "xml"
                                            ) || ext.eq_ignore_ascii_case("gif")
                                        },
                                    )
                            })
                        {
                            inputs.bundle_files.push(id);
                        } else if can_bundle_files
                            && file.isa == "PBXFileReference"
                            && resource_path
                                .and_then(Path::extension)
                                .is_some_and(|ext| ext == "xcassets")
                        {
                            inputs.catalogs.push(id);
                        } else {
                            if resource_path
                                .and_then(Path::extension)
                                .is_some_and(|ext| ext == "bundle")
                            {
                                match self.linked_target(
                                    TargetRef {
                                        project: owner.project,
                                        id: reference,
                                    },
                                    file,
                                ) {
                                    Ok(Some(bundle))
                                        if self.object(bundle)?.is_resource_bundle() =>
                                    {
                                        inputs.dependencies.push(bundle);
                                        continue;
                                    }
                                    Ok(_) => {}
                                    Err(error) => {
                                        inputs.issues.push(format!("Target {name:?}: {error}"));
                                        continue;
                                    }
                                }
                            }
                            inputs.issues.push(format!(
                                "Target {name:?} has unsupported bundle resource {:?}.",
                                file.label(reference)
                            ));
                        }
                    }
                }
                "PBXFrameworksBuildPhase" | "PBXCopyFilesBuildPhase" => {
                    let linking = phase.isa == "PBXFrameworksBuildPhase";
                    for id in &phase.files {
                        let build_file = project.object(id)?;
                        if !build_file.applies_to(platform) {
                            continue;
                        }
                        if linking && is_bundle {
                            inputs.issues.push(format!("Resource bundle {name:?} links a product and must contain only resources."));
                            continue;
                        }
                        let Some(reference) = build_file
                            .file_ref
                            .as_deref()
                            .or(build_file.product_ref.as_deref())
                        else {
                            inputs.issues.push(format!("Target {name:?} has a link or copy entry without a product reference."));
                            continue;
                        };
                        let file = project.object(reference)?;
                        match self.linked_target(
                            TargetRef {
                                project: owner.project,
                                id: reference,
                            },
                            file,
                        ) {
                            Ok(Some(dependency)) => {
                                if linking && self.object(dependency)?.is_resource_bundle() {
                                    inputs.issues.push(format!("Target {name:?} links resource bundle {:?}. Add it to Copy Bundle Resources.", file.label(reference)));
                                } else {
                                    inputs.dependencies.push(dependency);
                                }
                                continue;
                            }
                            Ok(None) => {}
                            Err(error) => {
                                inputs.issues.push(format!("Target {name:?}: {error}"));
                                continue;
                            }
                        }
                        if platform == "ios"
                            && !is_bundle
                            && let Some(product) = file
                                .package_product_name()
                                .or_else(|| file.framework_name())
                            && self
                                .browser_link(product)
                                .apply(&mut inputs.browser_modules)
                        {
                            continue;
                        }
                        if linking && let Some((root, path)) = file.native_sdk_link() {
                            inputs.skipped_sdk_links.push(format!(
                                "Xcode target {name:?}: skipping native SDK link declaration {root}/{} for Wasm.",
                                path.display()
                            ));
                            continue;
                        }
                        let label = file.label(reference);
                        let kind = match file.source_tree.as_deref() {
                            Some("SDKROOT" | "DEVELOPER_DIR") if linking => {
                                "platform-specific link item"
                            }
                            _ if linking => "binary or external link dependency",
                            _ => "copied native product",
                        };
                        inputs
                            .issues
                            .push(format!("Target {name:?} has unsupported {kind} {label:?}."));
                    }
                }
                "PBXHeadersBuildPhase" if phase.files.is_empty() => {}
                "PBXHeadersBuildPhase" if can_import_c => {
                    header_phases.push(phase);
                }
                "PBXShellScriptBuildPhase" => {
                    inputs.scripts.push(phase);
                }
                kind => {
                    let label = phase.name.as_deref().unwrap_or(kind);
                    inputs.issues.push(format!(
                        "Target {name:?} has unsupported build phase {label:?}."
                    ));
                }
            }
        }
        for phase in header_phases {
            if inputs.is_c_library {
                for id in &phase.files {
                    if project.object(id)?.applies_to(platform) {
                        inputs.headers.push(id);
                    }
                }
            } else {
                let phase = phase.name.as_deref().unwrap_or(&phase.isa);
                inputs.issues.push(format!(
                    "Target {name:?} has unsupported build phase {phase:?}."
                ));
            }
        }
        if is_bundle
            && !(inputs.sources.is_empty()
                && inputs.dependencies.is_empty()
                && inputs.browser_modules.is_empty())
        {
            inputs.issues.push(format!(
                "Resource bundle {name:?} must contain only resources."
            ));
        }
        let mut seen = HashSet::new();
        inputs.dependencies.retain(|id| seen.insert(*id));
        Ok(inputs)
    }
}
