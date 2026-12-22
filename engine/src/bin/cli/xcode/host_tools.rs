use super::*;
use crate::cli::{diagnostic_lines, stage_swift_sources};
use macros::{Load, script_issue};

pub(in crate::cli) struct HostTool {
    modules: Vec<HostModule>,
}

struct HostModule {
    name: String,
    paths: Vec<PathBuf>,
    language_mode: SwiftLanguageMode,
    conditions: Vec<String>,
}

impl<'a> Importer<'a> {
    pub(super) fn host_tool(&self, id: TargetRef<'a>) -> Result<HostTool> {
        let mut modules = Vec::new();
        self.host_modules(
            id,
            id,
            &mut HashSet::new(),
            &mut HashSet::new(),
            &mut modules,
        )?;
        Ok(HostTool { modules })
    }

    fn host_modules(
        &self,
        id: TargetRef<'a>,
        tool: TargetRef<'a>,
        active: &mut HashSet<TargetRef<'a>>,
        complete: &mut HashSet<TargetRef<'a>>,
        modules: &mut Vec<HostModule>,
    ) -> Result<()> {
        if complete.contains(&id) {
            return Ok(());
        }
        let target = self.object(id)?;
        let label = target.name.as_deref().unwrap_or(id.id);
        if !active.insert(id) {
            return Err(format!("macOS dependency cycle includes target {label:?}.").into());
        }
        let project = &self.projects[id.project].model;
        let settings = project.build_settings(target)?;
        if id != tool
            && (!target.is_swift_library_product() || settings.string("SDKROOT") != Some("macosx"))
        {
            return Err(format!(
                "Macro dependency {label:?} must be a source-only macOS Swift library or framework."
            )
            .into());
        }
        let mut inputs = self.build_inputs(id, target, false, "macos")?;
        inputs.issues.extend(
            inputs
                .scripts
                .iter()
                .map(|phase| script_issue(label, phase)),
        );
        if !inputs.bundle_files.is_empty() || !inputs.privacy_manifests.is_empty() {
            inputs.issues.push(format!(
                "Macro dependency {label:?} has unsupported bundle resources."
            ));
        }
        if !Load::read(&settings)?.is_empty() {
            inputs.issues.push(format!(
                "macOS macro target {label:?} uses unsupported nested Swift macro executables."
            ));
        }
        if !inputs.issues.is_empty() {
            return Err(inputs.issues.join("\n").into());
        }
        let (name, language_mode) = project.swift_module_settings(target)?;
        let paths = &self.paths[id.project];
        let synchronized = project.synchronized_inputs(id.id, target, paths, false)?;
        let paths = project
            .swift_paths(&inputs.sources, paths, synchronized.sources)
            .map_err(|error| format!("macOS target {label:?}: {error}"))?;
        if paths.is_empty() {
            return Err(
                format!("macOS target {label:?} has no Swift files in Compile Sources.").into(),
            );
        }
        let conditions = settings.arguments("SWIFT_ACTIVE_COMPILATION_CONDITIONS")?;
        if conditions
            .iter()
            .any(|condition| condition.is_empty() || identifier(condition) != *condition)
        {
            return Err(format!(
                "macOS target {label:?} has unsupported Swift compilation conditions."
            )
            .into());
        }
        for dependency in inputs.dependencies {
            self.host_modules(dependency, tool, active, complete, modules)?;
        }
        if modules.iter().any(|module| module.name == name) {
            return Err(
                format!("More than one macOS target declares Swift module {name:?}.").into(),
            );
        }
        modules.push(HostModule {
            name,
            paths,
            language_mode,
            conditions,
        });
        active.remove(&id);
        complete.insert(id);
        Ok(())
    }
}

pub(in crate::cli) fn build_host_tools(
    root: &Path,
    package: &Path,
    tools: &[HostTool],
) -> Result<Vec<PathBuf>> {
    if tools.is_empty() {
        return Ok(Vec::new());
    }
    let sdk = checked(
        Command::new("/usr/bin/xcrun")
            .args(["--sdk", "macosx", "--show-sdk-path"])
            .output()?,
        "Locating the macOS SDK for Xcode macro tools",
    )?;
    let compiler: Value = serde_json::from_str(&checked(
        crate::cli::swift_command("swiftc")
            .arg("-print-target-info")
            .output()?,
        "Locating the selected Swift toolchain's host libraries",
    )?)?;
    let host_libraries = Path::new(
        compiler["paths"]["runtimeResourcePath"]
            .as_str()
            .ok_or("Could not locate the selected Swift toolchain's host libraries.")?,
    )
    .join("host");
    let mut executables = Vec::new();
    for (index, tool) in tools.iter().enumerate() {
        let directory = package.join("HostTools").join(index.to_string());
        let executable = directory.join("plugin");
        // Link the support modules' object files into the host executable.
        let mut objects = Vec::new();
        let mut staged = Vec::new();
        for (module_index, module) in tool.modules.iter().enumerate() {
            let files = stage_swift_sources(root, &directory.join(&module.name), &module.paths)?;
            let mut command = crate::cli::swift_command("swiftc");
            command
                .args(["-sdk", sdk.trim(), "-module-name"])
                .arg(&module.name)
                .args([
                    "-swift-version",
                    match module.language_mode {
                        SwiftLanguageMode::V4 => "4",
                        SwiftLanguageMode::V4_2 => "4.2",
                        SwiftLanguageMode::V5 => "5",
                        SwiftLanguageMode::V6 => "6",
                    },
                ])
                .arg("-module-cache-path")
                .arg(directory.join("ModuleCache"))
                .arg("-I")
                .arg(&directory)
                .arg("-I")
                .arg(&host_libraries)
                .env("TMPDIR", package);
            for condition in &module.conditions {
                command.arg("-D").arg(condition);
            }
            if module_index + 1 == tool.modules.len() {
                if !module
                    .paths
                    .iter()
                    .any(|path| path.file_name().is_some_and(|name| name == "main.swift"))
                {
                    command.arg("-parse-as-library");
                }
                command
                    .arg("-L")
                    .arg(&host_libraries)
                    .args(["-Xlinker", "-rpath", "-Xlinker"])
                    .arg(&host_libraries)
                    .args(&objects)
                    .arg("-o")
                    .arg(&executable);
            } else {
                let object = directory.join(&module.name).with_extension("o");
                command
                    .args([
                        "-parse-as-library",
                        "-whole-module-optimization",
                        "-emit-object",
                        "-emit-module",
                        "-emit-module-path",
                    ])
                    .arg(directory.join(&module.name).with_extension("swiftmodule"))
                    .arg("-o")
                    .arg(&object);
                objects.push(object);
            }
            command.args(files.iter().map(|(staged, _)| staged));
            staged.extend(files);
            let output = command.output()?;
            if !output.status.success() {
                return Err(format!(
                    "macOS Swift macro build failed for module {:?}.\n{}",
                    module.name,
                    diagnostic_lines(&output, &staged)
                )
                .into());
            }
        }
        executables.push(executable);
    }
    Ok(executables)
}
