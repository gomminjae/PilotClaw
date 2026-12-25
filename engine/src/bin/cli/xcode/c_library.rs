use super::*;
use std::fs;

pub(in crate::cli) struct CLibrary {
    name: String,
    sources: Vec<PathBuf>,
    headers: BTreeSet<PathBuf>,
    public_headers: Vec<PathBuf>,
    include_directories: Vec<PathBuf>,
    definitions: BTreeMap<String, Option<String>>,
    standard: Option<String>,
    dependencies: Vec<String>,
}

impl Project {
    pub(super) fn c_library(
        &self,
        name: String,
        target: &Object,
        paths: &ProjectPaths<'_>,
        sources: &[&str],
        headers: &[&str],
        dependencies: Vec<String>,
    ) -> Result<CLibrary> {
        if !c_identifier(&name) {
            return Err("The C library needs an ASCII module name.".into());
        }

        let settings = self.build_settings(target)?;
        for key in ["MODULEMAP_FILE", "GCC_PREFIX_HEADER"] {
            if settings.string(key).is_some_and(|value| !value.is_empty()) {
                return Err(format!("The C library uses unsupported {key}.").into());
            }
        }
        if settings
            .arguments("OTHER_CFLAGS")?
            .iter()
            .any(|flag| flag.strip_prefix("-fmodule-name=") != Some(&name))
        {
            return Err("The C library uses unsupported OTHER_CFLAGS.".into());
        }

        let mut c_sources = Vec::new();
        let mut sibling_directories = BTreeSet::new();
        for source in sources {
            let (entry, id, path) = self.build_reference(source, "Compile Sources")?;
            if self.object(id)?.isa != "PBXFileReference"
                || path.extension().is_none_or(|ext| ext != "c")
            {
                return Err(format!(
                    "Compile Sources includes {}. Use a separate target for C files.",
                    path.display()
                )
                .into());
            }
            if entry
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
            let source = self.reference_path(id, path, paths)?;
            if !source.is_file() {
                return Err(format!("{} must be a C source file.", source.display()).into());
            }
            sibling_directories.insert(
                source
                    .parent()
                    .ok_or("Missing C source directory.")?
                    .to_owned(),
            );
            c_sources.push(source.strip_prefix(paths.scope)?.to_owned());
        }
        c_sources.sort();
        c_sources.dedup();

        let mut c_headers = BTreeSet::new();
        let mut public_headers = Vec::new();
        for header in headers {
            let (entry, id, path) = self.build_reference(header, "Headers")?;
            if self.object(id)?.isa != "PBXFileReference" || !is_header(path) {
                return Err(
                    format!("Headers includes unsupported file {}.", path.display()).into(),
                );
            }
            let header = self.reference_path(id, path, paths)?;
            if !header.is_file() {
                return Err(format!("{} must be a C header file.", header.display()).into());
            }
            sibling_directories.insert(
                header
                    .parent()
                    .ok_or("Missing C header directory.")?
                    .to_owned(),
            );
            let relative = header.strip_prefix(paths.scope)?.to_owned();
            if entry
                .settings
                .as_ref()
                .and_then(|settings| settings.get("ATTRIBUTES")?.as_array())
                .is_some_and(|attributes| {
                    attributes
                        .iter()
                        .any(|item| item.as_str() == Some("Public"))
                })
            {
                public_headers.push(relative.clone());
            }
            c_headers.insert(relative);
        }

        for directory in sibling_directories {
            collect_headers(&directory, paths.scope, false, &mut c_headers)?;
        }
        let source_root = paths
            .root
            .join(settings.string("SRCROOT").unwrap_or_default());
        let mut include_directories = Vec::new();
        for key in ["HEADER_SEARCH_PATHS", "USER_HEADER_SEARCH_PATHS"] {
            for include in settings.arguments(key)? {
                let include = include
                    .replace("$(SRCROOT)", &source_root.to_string_lossy())
                    .replace("${SRCROOT}", &source_root.to_string_lossy())
                    .replace("$(PROJECT_DIR)", &paths.root.to_string_lossy())
                    .replace("${PROJECT_DIR}", &paths.root.to_string_lossy());
                if include.contains(['$', '*']) {
                    return Err(format!(
                        "The C library uses an unsupported {key} entry {include:?}."
                    )
                    .into());
                }
                let include = source_root.join(&include).canonicalize().map_err(|error| {
                    format!("Could not resolve C header search path {include:?}. {error}")
                })?;
                if !include.starts_with(paths.scope) {
                    return Err(
                        "C header search paths must stay inside the selected Xcode input.".into(),
                    );
                }
                collect_headers(&include, paths.scope, true, &mut c_headers)?;
                let directory = include.strip_prefix(paths.scope)?.to_owned();
                if !include_directories.contains(&directory) {
                    include_directories.push(directory);
                }
            }
        }

        let definitions = settings
            .arguments("GCC_PREPROCESSOR_DEFINITIONS")?
            .into_iter()
            .map(|definition| {
                let (name, value) = match definition.split_once('=') {
                    Some((name, value)) => (name, Some(value)),
                    None => (definition.as_str(), None),
                };
                if !c_identifier(name)
                    || value.is_some_and(|value| {
                        !value
                            .bytes()
                            .all(|part| part.is_ascii_alphanumeric() || b"_.+-".contains(&part))
                    })
                {
                    return Err(format!("Unsupported C preprocessor definition {name:?}.").into());
                }
                Ok((name.to_owned(), value.map(str::to_owned)))
            })
            .collect::<Result<BTreeMap<_, _>>>()?;

        let standard = settings
            .string("GCC_C_LANGUAGE_STANDARD")
            .filter(|standard| !matches!(*standard, "" | "compiler-default" | "$(inherited)"))
            .map(|standard| -> Result<String> {
                let version = standard
                    .strip_prefix("gnu")
                    .or_else(|| standard.strip_prefix('c'));
                if !matches!(
                    version,
                    Some("89" | "90" | "99" | "11" | "17" | "18" | "2x" | "23")
                ) {
                    return Err(format!("Unsupported C language standard {standard:?}.").into());
                }
                Ok(standard.to_owned())
            })
            .transpose()?;
        public_headers.sort();
        public_headers.dedup();

        Ok(CLibrary {
            name,
            sources: c_sources,
            headers: c_headers,
            public_headers,
            include_directories,
            definitions,
            standard,
            dependencies,
        })
    }
}

fn c_identifier(name: &str) -> bool {
    let mut bytes = name.bytes();
    bytes
        .next()
        .is_some_and(|first| first == b'_' || first.is_ascii_alphabetic())
        && bytes.all(|part| part == b'_' || part.is_ascii_alphanumeric())
}

fn is_header(path: &Path) -> bool {
    matches!(
        path.extension().and_then(|extension| extension.to_str()),
        Some("h" | "inc")
    )
}

fn collect_headers(
    directory: &Path,
    scope: &Path,
    recursive: bool,
    headers: &mut BTreeSet<PathBuf>,
) -> Result<()> {
    for entry in fs::read_dir(directory)? {
        let entry = entry?;
        let path = entry.path();
        let kind = entry.file_type()?;
        if recursive && kind.is_dir() {
            collect_headers(&path, scope, true, headers)?;
        } else if is_header(&path) {
            let file = path.canonicalize()?;
            if !file.starts_with(scope) || !file.is_file() {
                return Err(format!(
                    "C header {} must resolve inside the selected Xcode input.",
                    path.display()
                )
                .into());
            }
            headers.insert(path.strip_prefix(scope)?.to_owned());
        }
    }
    Ok(())
}

pub(in crate::cli) fn stage_c_library(
    root: &Path,
    package: &Path,
    library: &CLibrary,
) -> Result<String> {
    let module = Path::new("Modules").join(&library.name);
    let directory = package.join(&module);
    let source_tree = Path::new("SourceTree");
    // Strip the checkout's outer directories, which can include a hidden
    // SwiftPM build directory, without changing relative C include paths.
    let source_directory = library
        .sources
        .first()
        .and_then(|source| source.parent())
        .and_then(|parent| {
            parent.ancestors().find(|directory| {
                library
                    .sources
                    .iter()
                    .chain(&library.headers)
                    .chain(&library.include_directories)
                    .all(|path| path.starts_with(directory))
            })
        })
        .ok_or("Missing a common directory for the C library.")?;
    let staged_path = |relative: &Path| -> Result<PathBuf> {
        Ok(source_tree.join(relative.strip_prefix(source_directory)?))
    };
    for relative in library.sources.iter().chain(&library.headers) {
        let source = root.join(relative).canonicalize()?;
        if !source.starts_with(root) || !source.is_file() {
            return Err(format!(
                "C input {} must resolve inside the selected Xcode input.",
                relative.display()
            )
            .into());
        }
        let staged = directory.join(staged_path(relative)?);
        fs::create_dir_all(staged.parent().ok_or("Missing C file destination.")?)?;
        fs::copy(source, staged)?;
    }

    let include = directory.join("include");
    fs::create_dir_all(&include)?;
    fs::write(
        include.join("module.modulemap"),
        format!(
            "module {} {{\n    umbrella header \"InlayPublic.h\"\n    export *\n}}\n",
            library.name
        ),
    )?;
    let mut umbrella = String::new();
    let mut c_settings = Vec::new();
    for (name, value) in &library.definitions {
        let name_argument = serde_json::to_string(name)?;
        if let Some(value) = value {
            c_settings.push(format!(
                ".define({name_argument}, to: {})",
                serde_json::to_string(value)?
            ));
        } else {
            c_settings.push(format!(".define({name_argument})"));
        }
        // Clang also needs these definitions when Swift imports the public types.
        umbrella.push_str(&format!(
            "#define {name} {}\n",
            value.as_deref().unwrap_or("1")
        ));
    }
    for header in &library.public_headers {
        let path = Path::new("..").join(staged_path(header)?);
        umbrella.push_str(&format!("#include {}\n", serde_json::to_string(&path)?));
    }
    fs::write(include.join("InlayPublic.h"), umbrella)?;
    for relative in &library.include_directories {
        let path = staged_path(relative)?;
        c_settings.push(format!(
            ".headerSearchPath({})",
            serde_json::to_string(&path)?
        ));
    }
    if let Some(standard) = &library.standard {
        c_settings.push(format!(
            ".unsafeFlags([{}])",
            serde_json::to_string(&format!("-std={standard}"))?,
        ));
    }

    let sources = library.sources.iter().map(|path| {
        let staged = staged_path(path)?;
        if staged.components().any(|component| component.as_os_str().to_string_lossy().starts_with('.')) {
            return Err(format!("SwiftPM cannot compile the C source {} inside a hidden directory within its target. Use a visible C source path.", path.display()).into());
        }
        Ok(staged)
    }).collect::<Result<Vec<_>>>()?;
    let dependencies = library
        .dependencies
        .iter()
        .map(|name| serde_json::to_string(name).map(|name| format!(".target(name: {name})")))
        .collect::<std::result::Result<Vec<_>, _>>()?;
    Ok(format!(
        ".target(name: {}, dependencies: [{}], path: {}, sources: {}, publicHeadersPath: \"include\", cSettings: [{}])",
        serde_json::to_string(&library.name)?,
        dependencies.join(", "),
        serde_json::to_string(&module)?,
        serde_json::to_string(&sources)?,
        c_settings.join(", "),
    ))
}
