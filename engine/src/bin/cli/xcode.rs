use super::{Result, Sources, checked};
use serde::Deserialize;
use serde_json::Value;
use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::process::Command;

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
    main_group: Option<String>,
    project_dir_path: Option<PathBuf>,
    product_type: Option<String>,
    file_ref: Option<String>,
    settings: Option<Value>,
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
    files: Vec<String>,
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

fn read_sources(bundle: &Path, name: &str) -> Result<Sources> {
    let output = Command::new("/usr/bin/plutil")
        .args(["-convert", "json", "-o", "-", "--"])
        .arg(bundle.join("project.pbxproj"))
        .output()?;
    let project: Project = serde_json::from_str(&checked(output, "Reading project.pbxproj")?)?;
    let settings = project.object(&project.root_object)?;
    let main_group = settings
        .main_group
        .as_deref()
        .ok_or("project.pbxproj is missing its main group. Save the project again in Xcode.")?;
    let target = project.target(settings, name)?;
    let root = bundle
        .parent()
        .ok_or("The .xcodeproj needs a parent directory.")?
        .join(
            settings
                .project_dir_path
                .as_deref()
                .unwrap_or(Path::new("")),
        )
        .canonicalize()?;

    let mut parents = HashMap::<&str, Vec<&str>>::new();
    for (id, object) in &project.objects {
        if object.isa == "PBXGroup" {
            for child in &object.children {
                parents.entry(child).or_default().push(id);
            }
        }
    }

    let mut paths = Vec::new();
    for file in project.source_entries(target)? {
        paths.push(project.source_path(file, &root, main_group, &parents)?);
    }
    paths.sort();
    paths.dedup();
    if paths.is_empty() {
        return Err(
            "Add a Swift source file to the target's Compile Sources phase in Xcode.".into(),
        );
    }
    Ok(Sources { root, paths })
}

impl Project {
    fn object(&self, id: &str) -> Result<&Object> {
        self.objects.get(id).ok_or_else(|| {
            format!(
                "project.pbxproj references missing object {id}. Repair the reference in Xcode."
            )
            .into()
        })
    }

    fn target(&self, settings: &Object, name: &str) -> Result<&Object> {
        let targets = settings
            .targets
            .iter()
            .map(|id| self.object(id))
            .collect::<Result<Vec<_>>>()?;
        if let Some(target) = targets
            .iter()
            .find(|target| target.name.as_deref() == Some(name))
        {
            if target.isa == "PBXNativeTarget"
                && target.product_type.as_deref() == Some("com.apple.product-type.application")
            {
                return Ok(target);
            }
            return Err("Choose a native application target with --target.".into());
        }
        let names = targets
            .iter()
            .filter_map(|target| target.name.as_deref())
            .collect::<Vec<_>>();
        if names.is_empty() {
            return Err(
                "The project has no named targets. Add an application target in Xcode.".into(),
            );
        }
        Err(format!(
            "Unknown target. Pass one of the project's target names to --target: {}.",
            names.join(", ")
        )
        .into())
    }

    fn source_entries(&self, target: &Object) -> Result<Vec<&str>> {
        if !target.dependencies.is_empty() || !target.package_product_dependencies.is_empty() {
            return Err("The target has dependencies. Select a self-contained app target or remove its target and package product dependencies in Xcode.".into());
        }
        if !target.file_system_synchronized_groups.is_empty() {
            return Err("The target uses file system synchronized folders. In Xcode, convert them to groups with explicit Compile Sources entries.".into());
        }
        if !target.build_rules.is_empty() {
            return Err("The target uses custom build rules. Select a target that compiles Swift without custom build rules.".into());
        }
        let mut files = Vec::new();
        for id in &target.build_phases {
            let phase = self.object(id)?;
            match phase.isa.as_str() {
                "PBXSourcesBuildPhase" => files.extend(phase.files.iter().map(String::as_str)),
                "PBXResourcesBuildPhase" if phase.files.is_empty() => {}
                "PBXResourcesBuildPhase" => {
                    return Err("The target includes resources. Remove the entries in Copy Bundle Resources and use a programmatic first screen.".into());
                }
                "PBXFrameworksBuildPhase" if phase.files.is_empty() => {}
                "PBXFrameworksBuildPhase" => {
                    return Err("The target has explicit link items. Remove the entries in Link Binary With Libraries or select a self-contained app target.".into());
                }
                kind => {
                    let label = phase.name.as_deref().unwrap_or(kind);
                    return Err(format!(
                        "Unsupported build phase {label:?}. Remove it or select a target that compiles Swift without extra build steps."
                    )
                    .into());
                }
            }
        }
        Ok(files)
    }

    fn source_path(
        &self,
        entry: &str,
        root: &Path,
        main_group: &str,
        parents: &HashMap<&str, Vec<&str>>,
    ) -> Result<PathBuf> {
        let build_file = self.object(entry)?;
        let id = build_file
            .file_ref
            .as_deref()
            .ok_or("Use Swift file references in the target's Compile Sources phase.")?;
        let file = self.object(id)?;
        let path = file
            .path
            .as_deref()
            .ok_or("A Compile Sources entry has no path. Re-add the Swift file in Xcode.")?;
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
        if build_file.platform_filter.is_some()
            || !build_file.platform_filters.is_empty()
            || build_file
                .settings
                .as_ref()
                .is_some_and(|settings| settings.get("COMPILER_FLAGS").is_some())
        {
            return Err(format!("Compile Sources entry {} uses platform filters or compiler flags. Remove those settings or select a self-contained app target.", path.display()).into());
        }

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
                Some("<group>") if current == main_group => break,
                Some("<group>") => {
                    let Some([parent]) = parents.get(current).map(Vec::as_slice) else {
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
            .fold(root.to_owned(), |base, component| base.join(component));
        let resolved = file.canonicalize().map_err(|error| {
            format!(
                "Could not locate {}. Check its path in Xcode. {error}",
                file.display()
            )
        })?;
        if !resolved.starts_with(root)
            || !resolved.is_file()
            || resolved.extension() != path.extension()
        {
            return Err(format!(
                "Use a Swift file inside the Xcode project source directory for {}.",
                file.display()
            )
            .into());
        }
        Ok(resolved.strip_prefix(root)?.to_owned())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stages_only_the_named_targets_swift_files() {
        let bundle = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../examples/xcode-preview/TargetPreview.xcodeproj")
            .canonicalize()
            .unwrap();
        let preview = sources(&bundle, "TargetPreview").unwrap();
        assert_eq!(
            preview.paths,
            [
                PathBuf::from("App/PreviewApp.swift"),
                PathBuf::from("App/PreviewTitle.swift")
            ]
        );
        let other = sources(&bundle, "OtherPreview").unwrap();
        assert_eq!(other.paths, [PathBuf::from("App/OtherApp.swift")]);
        let error = sources(&bundle, "Missing").err().unwrap().to_string();
        assert!(error.contains("Unknown target"));
        assert!(error.contains("TargetPreview, OtherPreview"));
    }
}
