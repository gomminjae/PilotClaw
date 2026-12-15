#[cfg(target_arch = "wasm32")]
fn main() {}

#[cfg(not(target_arch = "wasm32"))]
fn main() -> std::process::ExitCode {
    match cli::run() {
        Ok(code) => code,
        Err(error) => {
            eprintln!("{error}");
            std::process::ExitCode::FAILURE
        }
    }
}

#[cfg(not(target_arch = "wasm32"))]
mod cli {
    #[cfg(target_os = "macos")]
    mod xcode;

    use pilotclaw_engine::Scene;
    use serde::Deserialize;
    use serde_json::{Value, json};
    use std::env;
    use std::error::Error;
    use std::fs;
    use std::path::{Path, PathBuf};
    use std::process::{self, Command, ExitCode, Output};
    use std::time::{SystemTime, UNIX_EPOCH};

    type Result<T> = std::result::Result<T, Box<dyn Error>>;

    const SDK: &str = "swift-6.4.3-RELEASE_wasm";
    const CARGO: &str = env!("CARGO");
    const USAGE: &str = "Usage: pilotclaw <run|build> <source> [port] [--target <name>]\n       pilotclaw compat <source> [--json] [--target <name>]\n       pilotclaw export <source> <output directory> [--target <name>]\n\nSource can be a Swift file, app directory, SwiftPM package, or .xcodeproj (macOS, requires --target).";
    const PROBE: &str = r#"
const { readFileSync } = require('node:fs');
const { WASI } = require('node:wasi');
const wasi = new WASI({ version: 'preview1' });
const app = new WebAssembly.Instance(new WebAssembly.Module(readFileSync(process.argv[1])), wasi.getImportObject());
wasi.initialize(app);
app.exports.__main_argc_argv(0, 0);
if (app.exports.pilotclaw_app_mount(320, 420) !== 0) process.exitCode = 1;
"#;

    #[derive(Deserialize)]
    struct Manifest {
        targets: Vec<Target>,
    }

    #[derive(Deserialize)]
    struct Target {
        name: String,
        #[serde(rename = "type")]
        kind: String,
        path: Option<PathBuf>,
        sources: Option<Vec<PathBuf>>,
        #[serde(default)]
        exclude: Vec<PathBuf>,
        #[serde(default)]
        dependencies: Vec<Value>,
        #[serde(default)]
        resources: Vec<Value>,
    }

    struct Sources {
        root: PathBuf,
        paths: Vec<PathBuf>,
    }

    enum Operation {
        Run(u16),
        Build(u16),
        Compat { json: bool },
        Export(PathBuf),
    }

    struct Scratch(PathBuf);

    impl Scratch {
        fn new() -> Result<Self> {
            Self::in_directory(&env::temp_dir().canonicalize()?)
        }

        fn in_directory(directory: &Path) -> Result<Self> {
            let stamp = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos();
            let path = directory.join(format!("pilotclaw-{}-{stamp}", process::id()));
            fs::create_dir(&path)?;
            Ok(Self(path))
        }
    }

    impl Drop for Scratch {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    pub fn run() -> Result<ExitCode> {
        let mut arguments = env::args_os().skip(1);
        let operation = arguments.next().ok_or(USAGE)?;
        if operation == "--help" || operation == "-h" {
            println!("{USAGE}");
            return Ok(ExitCode::SUCCESS);
        }
        let source = PathBuf::from(arguments.next().ok_or(USAGE)?);
        let mut option = if operation == "export" {
            Some(arguments.next().ok_or(USAGE)?)
        } else {
            None
        };
        let mut target = None;
        while let Some(argument) = arguments.next() {
            if argument == "--target" {
                if target.is_some() {
                    return Err("Pass only one --target per invocation.".into());
                }
                target = Some(
                    arguments
                        .next()
                        .and_then(|name| name.into_string().ok())
                        .filter(|name| !name.is_empty() && name != "--json" && name != "--target")
                        .ok_or("Pass the Xcode target name after --target.")?,
                );
            } else if option.replace(argument).is_some() {
                return Err(USAGE.into());
            }
        }
        let parse_port = || -> Result<u16> {
            let port = match option.as_deref() {
                Some(value) => value.to_str().ok_or("Port must be a number")?.parse()?,
                None => 8000,
            };
            if port == 0 {
                return Err(USAGE.into());
            }
            Ok(port)
        };
        let operation = if operation == "run" {
            Operation::Run(parse_port()?)
        } else if operation == "build" {
            Operation::Build(parse_port()?)
        } else if operation == "compat" {
            match option.as_deref() {
                None => Operation::Compat { json: false },
                Some(value) if value == "--json" => Operation::Compat { json: true },
                Some(_) => return Err(USAGE.into()),
            }
        } else if operation == "export" {
            Operation::Export(export_destination(Path::new(&option.ok_or(USAGE)?))?)
        } else {
            return Err(USAGE.into());
        };

        let mut phase = "source";
        let check = (|| -> Result<_> {
            let sources = sources(&source.canonicalize()?, target.as_deref())?;
            phase = "swift-build";
            let workspace = Path::new(env!("CARGO_MANIFEST_DIR"))
                .join("..")
                .canonicalize()?;
            let scratch = Scratch::new()?;
            let app = build_guest(&workspace, &scratch.0, &sources)?;
            phase = "first-screen";
            let nodes = probe_guest(&app)?;
            Ok((workspace, scratch, app, sources.paths.len(), nodes))
        })();
        if matches!(operation, Operation::Compat { json: true }) {
            let report = match &check {
                Ok((_, _, _, files, nodes)) => json!({
                    "source": source.to_string_lossy(),
                    "passed": true,
                    "phase": phase,
                    "swiftFiles": files,
                    "initialRenderNodes": nodes
                }),
                Err(error) => json!({
                    "source": source.to_string_lossy(),
                    "passed": false,
                    "phase": phase,
                    "diagnostics": error.to_string().lines().collect::<Vec<_>>()
                }),
            };
            println!("{report}");
            return Ok(if check.is_ok() {
                ExitCode::SUCCESS
            } else {
                ExitCode::FAILURE
            });
        }
        let (workspace, scratch, app, files, nodes) = check?;
        println!(
            "{files} Swift file(s): Wasm build and initial iOS render passed ({nodes} nodes)."
        );

        let web = workspace.join("web");
        let (preview, port, serve) = match operation {
            Operation::Compat { .. } => return Ok(ExitCode::SUCCESS),
            Operation::Export(output) => {
                let size = export_preview(&workspace, &app, &scratch.0, &output)?;
                println!(
                    "Exported preview to {} ({size} bytes of app Wasm).",
                    output.display()
                );
                return Ok(ExitCode::SUCCESS);
            }
            Operation::Run(port) => {
                let isolated = scratch.0.join("preview");
                fs::create_dir(&isolated)?;
                for entry in fs::read_dir(&web)? {
                    let entry = entry?;
                    if entry.file_type()?.is_file() {
                        fs::copy(entry.path(), isolated.join(entry.file_name()))?;
                    }
                }
                (isolated, port, true)
            }
            Operation::Build(port) => (web, port, false),
        };
        let staged_artifact = build_browser_assets(&workspace, &preview, &app, &scratch.0)?;
        println!("Preview: http://127.0.0.1:{port}/?app=ios ({staged_artifact} bytes of app Wasm)");
        if serve {
            let status = Command::new("python3")
                .args([
                    "-u",
                    "-m",
                    "http.server",
                    "--bind",
                    "127.0.0.1",
                    "--directory",
                ])
                .arg(preview)
                .arg(port.to_string())
                .status()?;
            if !status.success() {
                return Err(format!("Preview server exited with {status}").into());
            }
        }
        Ok(ExitCode::SUCCESS)
    }

    fn export_destination(path: &Path) -> Result<PathBuf> {
        let destination = env::current_dir()?.join(path);
        match fs::symlink_metadata(&destination) {
            Ok(info) if info.is_dir() && fs::read_dir(&destination)?.next().is_none() => {}
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => {}
            Err(error) => return Err(error.into()),
            _ => {
                return Err(format!(
                    "Choose a new or empty export directory. {} already contains files or is not a directory.",
                    destination.display()
                )
                .into());
            }
        }
        Ok(destination)
    }

    fn export_preview(workspace: &Path, app: &Path, scratch: &Path, output: &Path) -> Result<u64> {
        let parent = output
            .parent()
            .ok_or("The export directory needs a parent")?;
        fs::create_dir_all(parent)?;
        let staging = Scratch::in_directory(parent)?;
        let preview = staging.0.join("preview");
        fs::create_dir(&preview)?;
        let web = workspace.join("web");
        fs::copy(web.join("embed.html"), preview.join("index.html"))?;
        for file in [
            "embed.js",
            "preview.js",
            "preview.css",
            "ios-app.js",
            "guest.js",
        ] {
            fs::copy(web.join(file), preview.join(file))?;
        }
        let size = build_browser_assets(workspace, &preview, app, scratch)?;
        fs::rename(&preview, output)
            .map_err(|error| format!("Could not export to {}. {error}", output.display()))?;
        Ok(size)
    }

    fn sources(input: &Path, target: Option<&str>) -> Result<Sources> {
        if input
            .extension()
            .is_some_and(|extension| extension == "xcodeproj")
        {
            let target = target.ok_or(
                "Pass --target <name> to select an application target in the Xcode project.",
            )?;
            #[cfg(target_os = "macos")]
            return xcode::sources(input, target);
            #[cfg(not(target_os = "macos"))]
            return Err(
                format!("Open the Xcode project on macOS to preview target {target:?}.").into(),
            );
        }
        if target.is_some() {
            return Err(
                "--target requires an .xcodeproj input. Pass the Xcode project path.".into(),
            );
        }
        if input.is_file() {
            if !is_swift(input) {
                return Err("Choose a Swift source file or the directory of an app target.".into());
            }
            let root = input
                .parent()
                .ok_or("Swift file has no parent directory")?
                .to_owned();
            let path = PathBuf::from(input.file_name().ok_or("Swift file has no name")?);
            return Ok(Sources {
                root,
                paths: vec![path],
            });
        }

        let (root, entries, exclude) = if input.join("Package.swift").is_file() {
            let output = Command::new("swift")
                .args(["package", "--package-path"])
                .arg(input)
                .arg("dump-package")
                .output()?;
            let manifest: Manifest =
                serde_json::from_str(&checked(output, "Reading Swift package")?)?;
            let mut executable = manifest
                .targets
                .into_iter()
                .filter(|target| target.kind == "executable");
            let target = executable
                .next()
                .ok_or("Choose a package with one executable iOS target.")?;
            if executable.next().is_some()
                || !target.dependencies.is_empty()
                || !target.resources.is_empty()
            {
                return Err("Choose one self-contained iOS executable target with no package target dependencies or resources.".into());
            }
            let root = input
                .join(
                    target
                        .path
                        .unwrap_or_else(|| Path::new("Sources").join(target.name)),
                )
                .canonicalize()?;
            if !root.starts_with(input) {
                return Err(
                    "The Swift target's source directory falls outside its package.".into(),
                );
            }
            (
                root,
                target.sources.unwrap_or_else(|| vec![PathBuf::from(".")]),
                target.exclude,
            )
        } else {
            (input.to_owned(), vec![PathBuf::from(".")], Vec::new())
        };

        let mut paths = Vec::new();
        for entry in entries {
            let candidate = root.join(entry).canonicalize()?;
            if !candidate.starts_with(&root) {
                return Err("Swift source falls outside the selected app directory.".into());
            }
            collect_swift(&root, &candidate, &exclude, &mut paths)?;
        }
        paths.sort();
        paths.dedup();
        if paths.is_empty() {
            return Err("No Swift sources found. Select the SwiftUI executable package or the app's source folder.".into());
        }
        Ok(Sources { root, paths })
    }

    fn is_swift(path: &Path) -> bool {
        path.extension()
            .is_some_and(|extension| extension == "swift")
            && path.file_name().is_some_and(|name| name != "Package.swift")
    }

    fn collect_swift(
        root: &Path,
        path: &Path,
        exclude: &[PathBuf],
        sources: &mut Vec<PathBuf>,
    ) -> Result<()> {
        let relative = path.strip_prefix(root)?;
        if exclude.iter().any(|entry| relative.starts_with(entry)) {
            return Ok(());
        }
        if path.is_file() {
            if is_swift(path) {
                sources.push(relative.to_owned());
            }
        } else {
            for entry in fs::read_dir(path)? {
                let entry = entry?;
                let kind = entry.file_type()?;
                if entry.file_name().to_string_lossy().starts_with('.') {
                    continue;
                }
                if kind.is_symlink() && is_swift(&entry.path()) {
                    return Err(format!(
                        "Select the Swift source directly instead of using the link {}.",
                        entry.path().display()
                    )
                    .into());
                }
                if kind.is_file() || kind.is_dir() {
                    collect_swift(root, &entry.path(), exclude, sources)?;
                }
            }
        }
        Ok(())
    }

    fn build_guest(workspace: &Path, package: &Path, sources: &Sources) -> Result<PathBuf> {
        let engine = workspace.join("engine");
        let target = engine.join("target");
        checked(
            cargo_command()
                .args(["build", "--locked", "--manifest-path"])
                .arg(engine.join("Cargo.toml"))
                .arg("--target-dir")
                .arg(&target)
                .args([
                    "-p",
                    "pilotclaw-layout",
                    "--target",
                    "wasm32-wasip1",
                    "--release",
                ])
                .output()?,
            "Building the UIKit layout solver",
        )?;
        let layout = target.join("wasm32-wasip1/release/libpilotclaw_layout.a");
        let staged = package.join("App");
        fs::create_dir(&staged)?;
        for path in &sources.paths {
            let output = staged.join(path);
            fs::create_dir_all(output.parent().ok_or("Missing staged source directory")?)?;
            fs::copy(sources.root.join(path), output)?;
        }
        let sdk_path = workspace.join("ios");
        let sdk_path = sdk_path
            .to_str()
            .ok_or("The PilotClaw directory must be valid UTF-8")?;
        if sdk_path.chars().any(char::is_control) {
            return Err("The PilotClaw directory contains a control character.".into());
        }
        let sdk_path = serde_json::to_string(sdk_path)?;
        fs::write(
            package.join("Package.swift"),
            format!(
                r#"// swift-tools-version: 6.4
import PackageDescription
let package = Package(
    name: "PilotClawApp",
    dependencies: [.package(path: {sdk_path})],
    targets: [.executableTarget(name: "PilotClawApp", dependencies: [
        .product(name: "SwiftUI", package: "ios"),
        .product(name: "UIKit", package: "ios")
    ], path: "App")]
)
"#
            ),
        )?;

        let swift_build = || {
            let mut command = Command::new("swift");
            command
                .args(["build", "--package-path"])
                .arg(package)
                .args([
                    "--swift-sdk",
                    SDK,
                    "--configuration",
                    "release",
                    "--no-color-diagnostics",
                ]);
            command
        };
        let output = swift_build()
            .args([
                "-Xswiftc",
                "-Osize",
                "-Xswiftc",
                "-Xclang-linker",
                "-Xswiftc",
                "-mexec-model=reactor",
                "-Xlinker",
                "--export=__main_argc_argv",
                "-Xlinker",
                "--export=pilotclaw_app_mount",
                "-Xlinker",
                "--export=pilotclaw_app_tap",
                "-Xlinker",
                "--export=pilotclaw_app_edit",
                "-Xlinker",
                "--strip-all",
            ])
            .arg("-Xlinker")
            .arg(layout)
            .output()?;
        if !output.status.success() {
            let lines = diagnostic_lines(&output, &staged, &sources.root);
            return Err(format!("iOS Wasm build failed.\n{lines}").into());
        }
        let directory = checked(
            swift_build().arg("--show-bin-path").output()?,
            "Locating the Wasm build",
        )?;
        Ok(Path::new(directory.trim()).join("PilotClawApp.wasm"))
    }

    fn diagnostic_lines(output: &Output, staged: &Path, original: &Path) -> String {
        let mut errors = Vec::new();
        for stream in [&output.stdout, &output.stderr] {
            for line in String::from_utf8_lossy(stream)
                .lines()
                .filter(|line| line.contains("error:"))
            {
                let line = line.replace(&*staged.to_string_lossy(), &original.to_string_lossy());
                if !errors.contains(&line) {
                    errors.push(line);
                }
            }
        }
        if errors.is_empty() {
            String::from_utf8_lossy(&output.stderr).into_owned()
        } else {
            errors.join("\n")
        }
    }

    fn probe_guest(app: &Path) -> Result<usize> {
        let output = Command::new("node")
            .args(["--no-warnings", "-e", PROBE])
            .arg(app)
            .output()?;
        let stdout = String::from_utf8_lossy(&output.stdout);
        let frames: Vec<Value> = stdout
            .lines()
            .filter_map(|line| line.strip_prefix("PILOTCLAW_FRAME "))
            .filter_map(|line| serde_json::from_str(line).ok())
            .collect();
        if output.status.success()
            && let Some(root) = frames.last().and_then(|frame| frame.get("root"))
        {
            let scene = Scene::from_tree(&root.to_string(), 320, 420)
                .map_err(|error| format!("Could not lay out the first screen. {error}"))?;
            return Ok(scene.nodes().len());
        }
        let failure = frames
            .iter()
            .find_map(|frame| frame.get("error").and_then(Value::as_str));
        Err(format!(
            "iOS app could not render its first screen. {}",
            failure.unwrap_or(&String::from_utf8_lossy(&output.stderr))
        )
        .into())
    }

    fn build_browser_assets(
        workspace: &Path,
        preview: &Path,
        app: &Path,
        scratch: &Path,
    ) -> Result<u64> {
        let engine = workspace.join("engine");
        let target = engine.join("target");
        let assets = preview.join("pkg");
        let ios = assets.join("ios");
        fs::create_dir_all(&ios)?;
        for notice in ["OFL-AtkinsonHyperlegible.txt", "OFL-NotoSansKR.txt"] {
            fs::copy(engine.join("assets").join(notice), assets.join(notice))?;
        }
        checked(
            cargo_command()
                .args(["build", "--lib", "--locked", "--manifest-path"])
                .arg(engine.join("Cargo.toml"))
                .arg("--target-dir")
                .arg(&target)
                .args(["--target", "wasm32-unknown-unknown", "--release"])
                .output()?,
            "Building the Rust renderer",
        )?;
        checked(
            Command::new("wasm-bindgen")
                .args(["--target", "web", "--out-dir"])
                .arg(&assets)
                .arg(target.join("wasm32-unknown-unknown/release/pilotclaw_engine.wasm"))
                .output()?,
            "Generating browser bindings",
        )?;

        let wasi_package = scratch.join("wasi");
        fs::create_dir(&wasi_package)?;
        for file in ["package.json", "package-lock.json"] {
            fs::copy(
                workspace.join("examples/swift-counter").join(file),
                wasi_package.join(file),
            )?;
        }
        checked(
            Command::new("npm")
                .args(["ci", "--ignore-scripts", "--no-audit", "--no-fund"])
                .current_dir(&wasi_package)
                .output()?,
            "Installing the browser WASI adapter",
        )?;
        copy_tree(
            &wasi_package.join("node_modules/@bjorn3/browser_wasi_shim/dist"),
            &ios.join("wasi"),
        )?;
        let draft = ios.join(format!(
            ".{}.wasm",
            scratch
                .file_name()
                .ok_or("Missing build ID")?
                .to_string_lossy()
        ));
        let size = fs::copy(app, &draft)?;
        fs::rename(&draft, ios.join("App.wasm"))?;
        Ok(size)
    }

    fn copy_tree(source: &Path, destination: &Path) -> Result<()> {
        fs::create_dir_all(destination)?;
        for entry in fs::read_dir(source)? {
            let entry = entry?;
            let target = destination.join(entry.file_name());
            if entry.file_type()?.is_dir() {
                copy_tree(&entry.path(), &target)?;
            } else {
                fs::copy(entry.path(), target)?;
            }
        }
        Ok(())
    }

    fn cargo_command() -> Command {
        let mut command = Command::new(CARGO);
        let rustc = Path::new(CARGO).with_file_name(format!("rustc{}", env::consts::EXE_SUFFIX));
        if env::var_os("RUSTC").is_none() && rustc.is_file() {
            command.env("RUSTC", rustc);
        }
        command
    }

    fn checked(output: Output, operation: &str) -> Result<String> {
        if output.status.success() {
            Ok(String::from_utf8(output.stdout)?)
        } else {
            Err(format!(
                "{operation} failed:\n{}{}",
                String::from_utf8_lossy(&output.stdout),
                String::from_utf8_lossy(&output.stderr)
            )
            .into())
        }
    }
}
