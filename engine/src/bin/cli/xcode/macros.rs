use super::*;
use std::fs;
use std::io::Read;
use std::os::unix::fs::PermissionsExt;

pub(in crate::cli) struct MacroPlugin {
    executable: Executable<usize>,
    modules: String,
}

pub(super) struct DeclaredPlugin<'a> {
    executable: Executable<TargetRef<'a>>,
    modules: String,
}

#[derive(Clone, PartialEq)]
enum Executable<T> {
    Source(T),
    Prebuilt(PathBuf),
}

pub(super) struct BuildSettings<'a> {
    pub(super) target: Option<&'a Value>,
    pub(super) project: Option<&'a Value>,
}

impl<'a> BuildSettings<'a> {
    pub(super) fn string(&self, key: &str) -> Option<&'a str> {
        self.target
            .and_then(|settings| settings.get(key)?.as_str())
            .filter(|value| !value.is_empty() && !is_inherited(value))
            .or_else(|| {
                self.project
                    .and_then(|settings| settings.get(key)?.as_str())
            })
    }

    pub(super) fn arguments(&self, key: &str) -> Result<Vec<String>> {
        let arguments = |settings: Option<&Value>| -> Result<Option<Vec<String>>> {
            match settings.and_then(|settings| settings.get(key)) {
                Some(Value::String(value)) => Ok(Some(split_arguments(value)?)),
                Some(Value::Array(values)) => Ok(Some(
                    values
                        .iter()
                        .filter_map(Value::as_str)
                        .map(str::to_owned)
                        .collect(),
                )),
                _ => Ok(None),
            }
        };
        let inherited = || -> Result<Vec<String>> {
            let mut project = arguments(self.project)?.unwrap_or_default();
            project.retain(|word| !is_inherited(word));
            Ok(project)
        };
        let Some(target) = arguments(self.target)? else {
            return inherited();
        };
        if !target.iter().any(|argument| is_inherited(argument)) {
            return Ok(target);
        }
        let project = inherited()?;
        let mut result = Vec::new();
        for argument in target {
            if is_inherited(&argument) {
                result.extend(project.iter().cloned());
            } else {
                result.push(argument);
            }
        }
        Ok(result)
    }
}

fn is_inherited(argument: &str) -> bool {
    matches!(argument, "$(inherited)" | "${inherited}")
}

// Xcode also writes OTHER_SWIFT_FLAGS as a single quoted, whitespace-delimited string.
// Read argument boundaries without expanding variables or invoking a shell.
fn split_arguments(value: &str) -> Result<Vec<String>> {
    let mut arguments = Vec::new();
    let mut word = String::new();
    let mut quote = None;
    let mut input = value.chars();
    while let Some(character) = input.next() {
        match (quote, character) {
            (Some(open), close) if open == close => quote = None,
            (None, '\'' | '"') => quote = Some(character),
            (None | Some('"'), '\\') => word.push(
                input
                    .next()
                    .ok_or("Incomplete escape in Xcode build setting.")?,
            ),
            (None, space) if space.is_whitespace() => {
                if !word.is_empty() {
                    arguments.push(std::mem::take(&mut word));
                }
            }
            _ => word.push(character),
        }
    }
    if quote.is_some() {
        return Err("Unclosed quote in Xcode build setting.".into());
    }
    if !word.is_empty() {
        arguments.push(word);
    }
    Ok(arguments)
}

pub(super) struct Load {
    path: String,
    modules: String,
}

impl Load {
    pub(super) fn read(settings: &BuildSettings<'_>) -> Result<Vec<Self>> {
        let flags = "OTHER_SWIFT_FLAGS";
        // Leave unrelated compiler settings to the existing WASI importer policy.
        if ![settings.project, settings.target]
            .into_iter()
            .flatten()
            .any(|settings| {
                settings.get(flags).is_some_and(|flags| match flags {
                    Value::String(value) => value.contains("-load-plugin-executable"),
                    Value::Array(values) => values.iter().any(|value| {
                        value
                            .as_str()
                            .is_some_and(|value| value.contains("-load-plugin-executable"))
                    }),
                    _ => false,
                })
            })
        {
            return Ok(Vec::new());
        }
        let mut arguments = settings.arguments(flags)?.into_iter();
        let mut loads = Vec::new();
        while let Some(flag) = arguments.next() {
            let spec = if flag == "-load-plugin-executable" {
                let next = arguments.next();
                if next.as_deref() == Some("-Xfrontend") {
                    arguments.next()
                } else {
                    next
                }
            } else if let Some(spec) = flag.strip_prefix("-load-plugin-executable=") {
                Some(spec.to_owned())
            } else {
                continue;
            };
            let Some((path, modules)) = spec.as_deref().and_then(|spec| spec.split_once('#'))
            else {
                return Err("Use -load-plugin-executable with a path and #ModuleName.".into());
            };
            if path.is_empty()
                || modules
                    .split(',')
                    .any(|module| module.is_empty() || identifier(module) != module)
            {
                return Err(
                    format!("Invalid Swift macro executable or module names in {spec:?}.").into(),
                );
            }
            loads.push(Self {
                path: path.to_owned(),
                modules: modules.to_owned(),
            });
        }
        Ok(loads)
    }
}

fn built_product(path: &str) -> Option<&str> {
    let (directory, product) = path.rsplit_once('/')?;
    let directory = [
        "BUILT_PRODUCTS_DIR",
        "CONFIGURATION_BUILD_DIR",
        "TARGET_BUILD_DIR",
        "BUILD_DIR",
        "CONFIGURATION",
        "EFFECTIVE_PLATFORM_NAME",
    ]
    .iter()
    .fold(directory.to_owned(), |directory, variable| {
        directory
            .replace(&format!("$({variable})"), &format!("${variable}"))
            .replace(&format!("${{{variable}}}"), &format!("${variable}"))
    });
    if !matches!(
        directory.as_str(),
        "$BUILT_PRODUCTS_DIR"
            | "$CONFIGURATION_BUILD_DIR"
            | "$TARGET_BUILD_DIR"
            | "$BUILD_DIR/$CONFIGURATION"
            | "$BUILD_DIR/$CONFIGURATION$EFFECTIVE_PLATFORM_NAME"
            | "$BUILD_DIR/Debug$EFFECTIVE_PLATFORM_NAME"
            | "$BUILD_DIR/Debug-$EFFECTIVE_PLATFORM_NAME"
    ) {
        return None;
    }
    Some(product)
}

fn is_tuist_macro_copy(phase: &Object, product: &str) -> bool {
    if phase.name.as_deref() != Some("Copy Swift Macro executable into $BUILT_PRODUCT_DIR")
        || phase.shell_path.as_deref() != Some("/bin/sh")
        || !phase.files.is_empty()
        || !phase.input_file_list_paths.is_empty()
        || !phase.output_file_list_paths.is_empty()
        || product.contains(|character: char| {
            !(character.is_ascii_alphanumeric() || "_-.".contains(character))
        })
    {
        return false;
    }
    let input = format!("$BUILD_DIR/$CONFIGURATION/{product}");
    let destination = "$BUILD_DIR/Debug$EFFECTIVE_PLATFORM_NAME";
    let output = format!("{destination}/{product}");
    let legacy_output = format!("$BUILD_DIR/Debug-$EFFECTIVE_PLATFORM_NAME/{product}");
    if phase.input_paths != [input.as_str()]
        || (phase.output_paths != [output.as_str()]
            && phase.output_paths != [output.as_str(), legacy_output.as_str()])
    {
        return false;
    }
    let expected = [
        format!(r#"if [[ -f "{input}" && ! -f "{output}" ]]; then"#),
        format!(r#"mkdir -p "{destination}/""#),
        format!(r#"cp "{input}" "{output}""#),
        "fi".to_owned(),
    ];
    phase.shell_script.as_deref().is_some_and(|script| {
        script
            .lines()
            .map(str::trim)
            .filter(|line| !line.is_empty() && !line.starts_with('#'))
            .eq(expected.iter().map(String::as_str))
    })
}

pub(super) fn script_issue(name: &str, phase: &Object) -> String {
    let label = phase.name.as_deref().unwrap_or("Run Script");
    format!("Target {name:?} has unsupported build script {label:?}.")
}

fn prebuilt_path(path: &str, paths: &ProjectPaths<'_>) -> Result<PathBuf> {
    let relative = ["SRCROOT", "PROJECT_DIR"].into_iter().find_map(|variable| {
        [
            format!("$({variable})/"),
            format!("${{{variable}}}/"),
            format!("${variable}/"),
        ]
        .into_iter()
        .find_map(|prefix| path.strip_prefix(&prefix))
    });
    let candidate = match relative {
        Some(path) if !path.contains('$') => paths.root.join(path),
        None if !path.contains('$') && Path::new(path).is_absolute() => PathBuf::from(path),
        _ => return Err(format!("Unsupported Swift macro path {path:?}. Use a declared Xcode build product or an explicit prebuilt executable.").into()),
    };
    let resolved = candidate.canonicalize().map_err(|error| {
        format!(
            "Could not locate prebuilt Swift macro {}: {error}",
            candidate.display()
        )
    })?;
    if !resolved.starts_with(paths.scope) {
        return Err(format!(
            "Prebuilt Swift macro {} resolves outside the Xcode input directory.",
            candidate.display()
        )
        .into());
    }
    let metadata = resolved.metadata()?;
    let mut magic = [0; 4];
    if !metadata.is_file()
        || metadata.permissions().mode() & 0o111 == 0
        || fs::File::open(&resolved)?.read_exact(&mut magic).is_err()
        || !matches!(
            u32::from_be_bytes(magic),
            0xfeedfacf | 0xcffaedfe | 0xcafebabe | 0xbebafeca | 0xcafebabf | 0xbfbafeca
        )
    {
        return Err(format!(
            "Prebuilt Swift macro {} must be an executable macOS Mach-O file.",
            resolved.display()
        )
        .into());
    }
    Ok(resolved)
}

impl<'a> Importer<'a> {
    pub(super) fn host_tool_product(&self, id: TargetRef<'a>) -> Result<Option<&'a str>> {
        let project = &self.projects[id.project].model;
        let target = self.object(id)?;
        if target.isa != "PBXNativeTarget"
            || target.product_type.as_deref() != Some("com.apple.product-type.tool")
            || project.build_settings(target)?.string("SDKROOT") != Some("macosx")
        {
            return Ok(None);
        }
        let Some(reference) = target.product_reference.as_deref() else {
            return Ok(None);
        };
        let file = project.object(reference)?;
        Ok(file.path.as_deref().filter(|path| {
            file.source_tree.as_deref() == Some("BUILT_PRODUCTS_DIR")
                && matches!(path.components().next(), Some(Component::Normal(part)) if part == path.as_os_str())
        }).and_then(Path::to_str))
    }

    pub(super) fn resolve_macro_loads(
        &self,
        graph: &mut [(TargetRef<'a>, BuildInputs<'a>)],
        issues: &mut Vec<String>,
    ) -> Result<()> {
        let mut available = HashMap::<TargetRef<'a>, HashSet<(TargetRef<'a>, &str)>>::new();
        let mut used = HashSet::new();
        for (id, inputs) in graph.iter_mut() {
            let target = self.object(*id)?;
            let name = target.name.as_deref().unwrap_or(id.id);
            let project = &self.projects[id.project].model;
            let mut tools = inputs.host_tools.iter().copied().collect::<HashSet<_>>();
            for dependency in &inputs.dependencies {
                tools.extend(available.get(dependency).into_iter().flatten().copied());
            }

            let loads = match Load::read(&project.build_settings(target)?) {
                Ok(loads) => loads,
                Err(error) => {
                    issues.push(format!("Target {name:?}: {error}"));
                    Vec::new()
                }
            };
            let mut copy_products = Vec::new();
            let mut bindings = HashMap::new();
            for load in loads {
                let built = built_product(&load.path);
                let product = Path::new(&load.path)
                    .file_name()
                    .and_then(|name| name.to_str())
                    .unwrap_or(&load.path);
                let mut matching = tools.iter().filter(|(_, name)| *name == product);
                let declared = match (matching.next(), matching.next()) {
                    (Some(tool), None) => Some(tool),
                    (None, _) if built.is_some() => {
                        issues.push(format!("Target {name:?} loads Swift macro {product:?} without a declared macOS tool dependency in the selected Xcode input."));
                        continue;
                    }
                    (_, Some(_)) => {
                        issues.push(format!("Target {name:?} has ambiguous macOS tool dependencies for Swift macro {product:?}."));
                        continue;
                    }
                    _ => None,
                };
                let executable = if let (Some(_), Some((tool, _))) = (built, declared) {
                    Executable::Source(*tool)
                } else {
                    match prebuilt_path(&load.path, &self.paths[id.project]) {
                        Ok(path) => Executable::Prebuilt(path),
                        Err(error) => {
                            issues.push(format!("Target {name:?}: {error}"));
                            continue;
                        }
                    }
                };
                if let Some(&(tool, product)) = declared {
                    used.insert(tool);
                    if inputs.host_tools.contains(&(tool, product)) {
                        copy_products.push(product);
                    }
                }
                for module in load.modules.split(',') {
                    if let Some(previous) = bindings.insert(module.to_owned(), executable.clone())
                        && previous != executable
                    {
                        issues.push(format!("Target {name:?} loads Swift macro module {module:?} from multiple executables."));
                    }
                }
                inputs.plugins.push(DeclaredPlugin {
                    executable,
                    modules: load.modules,
                });
            }
            for phase in &inputs.scripts {
                if !copy_products
                    .iter()
                    .any(|product| is_tuist_macro_copy(phase, product))
                {
                    issues.push(script_issue(name, phase));
                }
            }
            available.insert(*id, tools);
        }
        let mut reported = HashSet::new();
        for (_, inputs) in graph {
            for (tool, _) in &inputs.host_tools {
                if !used.contains(tool) && reported.insert(*tool) {
                    let target = self.object(*tool)?;
                    let name = target.name.as_deref().unwrap_or(tool.id);
                    issues.push(format!("Xcode dependency {name:?} must be a source-only Swift framework or library target, or a resource bundle."));
                }
            }
        }
        Ok(())
    }

    pub(super) fn stage_macro_plugins(
        &self,
        plugins: Vec<DeclaredPlugin<'a>>,
        indices: &mut HashMap<TargetRef<'a>, usize>,
        tools: &mut Vec<HostTool>,
    ) -> Result<Vec<MacroPlugin>> {
        plugins
            .into_iter()
            .map(|plugin| {
                let executable = match plugin.executable {
                    Executable::Source(id) => {
                        let index = if let Some(index) = indices.get(&id) {
                            *index
                        } else {
                            let index = tools.len();
                            let target = self.object(id)?;
                            let name = target.name.as_deref().unwrap_or(id.id);
                            let tool = self.host_tool(id).map_err(|error| {
                                format!("Could not stage macOS Swift macro tool {name:?}. {error}")
                            })?;
                            tools.push(tool);
                            indices.insert(id, index);
                            index
                        };
                        Executable::Source(index)
                    }
                    Executable::Prebuilt(path) => Executable::Prebuilt(path),
                };
                Ok(MacroPlugin {
                    executable,
                    modules: plugin.modules,
                })
            })
            .collect()
    }
}

pub(in crate::cli) fn plugin_setting(
    plugins: &[MacroPlugin],
    executables: &[PathBuf],
) -> Result<String> {
    let mut flags = Vec::new();
    let mut seen = HashSet::new();
    for plugin in plugins {
        let executable = match &plugin.executable {
            Executable::Source(index) => &executables[*index],
            Executable::Prebuilt(path) => path,
        };
        let executable = executable
            .to_str()
            .ok_or("Use a UTF-8 path for the Swift macro executable.")?;
        if executable.contains(|character: char| character == '#' || character.is_control()) {
            return Err(
                "The Swift macro executable path contains # or a control character.".into(),
            );
        }
        let argument = format!("{executable}#{}", plugin.modules);
        if seen.insert(argument.clone()) {
            flags.push("-load-plugin-executable".to_owned());
            flags.push(argument);
        }
    }
    if flags.is_empty() {
        Ok(String::new())
    } else {
        Ok(format!(
            ", .unsafeFlags({})",
            serde_json::to_string(&flags)?
        ))
    }
}

#[cfg(test)]
mod tests {
    use super::super::{read_project, sources};
    use super::*;
    use crate::cli::Scratch;
    use serde_json::json;
    use std::os::unix::fs::symlink;

    fn fixture() -> PathBuf {
        Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../examples/xcode-host-macros/MacroPreview.xcodeproj")
            .canonicalize()
            .unwrap()
    }

    #[test]
    fn imports_a_shared_host_tool_and_keeps_flags_on_their_consumers() {
        let sources = sources(
            &fixture(),
            "MacroPreview",
            None,
            XcodePreviewOptions::default(),
        )
        .unwrap();
        assert_eq!(sources.app.dependencies, ["PreviewCaption"]);
        assert_eq!(sources.libraries.len(), 1);
        assert!(sources.libraries[0].dependencies.is_empty());
        assert_eq!(sources.host_tools.len(), 1);
        for module in [&sources.app, &sources.libraries[0]] {
            assert_eq!(module.macro_plugins.len(), 1);
            assert!(matches!(
                module.macro_plugins[0].executable,
                Executable::Source(0)
            ));
            assert_eq!(module.macro_plugins[0].modules, "PreviewMacros");
        }
    }

    #[test]
    fn rejects_an_unrelated_tool_and_a_script_masquerading_as_the_copy_phase() {
        let bundle = fixture();
        let root = bundle.parent().unwrap().to_owned();
        let mut model = read_project(&bundle).unwrap();
        model
            .objects
            .get_mut("CopyMacro")
            .unwrap()
            .shell_script
            .as_mut()
            .unwrap()
            .push_str("\nprintf unsafe");
        let tool = serde_json::from_value(json!({
            "isa": "PBXNativeTarget", "name": "Generator",
            "productType": "com.apple.product-type.tool", "productReference": "GeneratorProduct",
            "buildConfigurationList": "ToolConfigs"
        }))
        .unwrap();
        model.objects.insert("Generator".into(), tool);
        model.objects.insert(
            "GeneratorDependency".into(),
            serde_json::from_value(json!({
                "isa": "PBXTargetDependency", "target": "Generator"
            }))
            .unwrap(),
        );
        model.objects.insert(
            "GeneratorProduct".into(),
            serde_json::from_value(json!({
                "isa": "PBXFileReference", "path": "Generator", "sourceTree": "BUILT_PRODUCTS_DIR"
            }))
            .unwrap(),
        );
        model
            .objects
            .get_mut("Project")
            .unwrap()
            .targets
            .push("Generator".into());
        model
            .objects
            .get_mut("App")
            .unwrap()
            .dependencies
            .push("GeneratorDependency".into());

        let projects = [InputProject {
            bundle,
            root: root.clone(),
            model,
        }];
        let importer = Importer::new(&projects, &root).unwrap();
        let app = importer.application_target("MacroPreview", None).unwrap();
        let error = importer.dependency_graph(app).err().unwrap().to_string();
        assert!(
            error.contains("unsupported build script \"Copy Swift Macro"),
            "{error}"
        );
        assert!(
            error.contains("Xcode dependency \"Generator\" must be a source-only"),
            "{error}"
        );
    }

    #[test]
    fn macro_paths_must_be_declared_dependencies_or_explicit_prebuilt_executables() {
        let bundle = fixture();
        let root = bundle.parent().unwrap().to_owned();
        let mut model = read_project(&bundle).unwrap();
        model
            .objects
            .get_mut("Captions")
            .unwrap()
            .dependencies
            .clear();
        let projects = [InputProject {
            bundle,
            root: root.clone(),
            model,
        }];
        let importer = Importer::new(&projects, &root).unwrap();
        let app = importer.application_target("MacroPreview", None).unwrap();
        let error = importer.dependency_graph(app).err().unwrap().to_string();
        assert!(
            error.contains("without a declared macOS tool dependency"),
            "{error}"
        );

        let scratch = Scratch::new().unwrap();
        let binary = scratch.0.join("Macro Tool");
        fs::copy("/usr/bin/true", &binary).unwrap();
        symlink("/usr/bin/true", scratch.0.join("Outside")).unwrap();
        fs::write(scratch.0.join("Script"), "#!/bin/sh\nexit 0\n").unwrap();
        fs::set_permissions(scratch.0.join("Script"), fs::Permissions::from_mode(0o755)).unwrap();
        let paths = ProjectPaths {
            scope: &scratch.0,
            root: &scratch.0,
            main_group: "",
            parents: HashMap::new(),
        };
        assert_eq!(
            prebuilt_path("$(SRCROOT)/Macro Tool", &paths).unwrap(),
            binary
        );
        assert!(prebuilt_path("$(SRCROOT)/Outside", &paths).is_err());
        assert!(prebuilt_path("$(SRCROOT)/Script", &paths).is_err());
    }
}
