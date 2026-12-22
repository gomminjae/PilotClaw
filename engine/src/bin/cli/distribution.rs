use super::{
    Result, SDK, Scratch, build_browser_renderer, build_browser_wasi, build_guest_layout, checked,
    copy_tree, export_destination, swift_open_ui,
};
use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

const SWIFT_VERSION: &str = "6.4.3";
const WASM_SDK_URL: &str = "https://download.swift.org/swift-6.4.3-release/wasm-sdk/swift-6.4.3-RELEASE/swift-6.4.3-RELEASE_wasm.artifactbundle.tar.gz";
const WASM_SDK_CHECKSUM: &str = "5f24408dc9737ce4cb23b7e3ed4306cabfa02cc02f22ab260b14579b955d4b12";

pub(super) fn workspace() -> Result<PathBuf> {
    if let Some(installed) = installed_workspace() {
        return Ok(installed);
    }
    let source = Path::new(env!("CARGO_MANIFEST_DIR")).join("..");
    if source.join("ios/Package.swift").is_file() {
        return Ok(source.canonicalize()?);
    }
    Err("Inlay's runtime files are missing. Reinstall Inlay with Homebrew.".into())
}

fn installed_workspace() -> Option<PathBuf> {
    let executable = env::current_exe().ok()?.canonicalize().ok()?;
    let candidate = executable.parent()?.parent()?.join("share/inlay");
    candidate.join("prebuilt").is_dir().then_some(candidate)
}

pub(super) fn swift_command(tool: &str) -> Command {
    if let Some(bin) = env::var_os("INLAY_SWIFT_BIN") {
        return Command::new(Path::new(&bin).join(tool));
    }
    if installed_workspace().is_some()
        && let Some(bin) = macos_swift_bin()
    {
        return Command::new(bin.join(tool));
    }
    Command::new(tool)
}

fn macos_swift_bin() -> Option<PathBuf> {
    if !cfg!(target_os = "macos") {
        return None;
    }
    let user = env::var_os("HOME").map(|home| PathBuf::from(home).join("Library"));
    user.into_iter()
        .chain([PathBuf::from("/Library")])
        .map(|library| {
            library.join(format!(
                "Developer/Toolchains/swift-{SWIFT_VERSION}-RELEASE.xctoolchain/usr/bin"
            ))
        })
        .find(|bin| bin.join("swift").is_file())
}

pub(super) fn setup() -> Result<()> {
    let mut swift = swift_command("swift");
    if env::var_os("INLAY_SWIFT_BIN").is_none()
        && let Some(bin) = macos_swift_bin()
    {
        swift = Command::new(bin.join("swift"));
    }
    let command = || Command::new(swift.get_program());
    let required = format!(
        "Install Swift.org {SWIFT_VERSION} (https://www.swift.org/install/macos/) and run inlay setup again."
    );
    let output = command().arg("--version").output();
    let version = match output {
        Ok(output) if output.status.success() => String::from_utf8(output.stdout)?,
        _ => return Err(required.into()),
    };
    if !version.contains(&format!("Swift version {SWIFT_VERSION} ")) {
        return Err(format!(
            "{}\n{required}",
            version.lines().next().unwrap_or("Unknown Swift version")
        )
        .into());
    }
    let sdks = checked(
        command().args(["sdk", "list"]).output()?,
        "Checking Swift SDKs",
    )?;
    if !sdks.lines().any(|line| line.trim() == SDK) {
        let status = command()
            .args([
                "sdk",
                "install",
                WASM_SDK_URL,
                "--checksum",
                WASM_SDK_CHECKSUM,
            ])
            .status()?;
        if !status.success() {
            return Err(format!("Swift WebAssembly SDK installation failed with {status}.").into());
        }
    }
    println!("Swift supports Inlay previews. Start with inlay studio.");
    Ok(())
}

pub(super) fn package(output: &Path) -> Result<()> {
    let source = workspace()?;
    if !source.join("engine/Cargo.toml").is_file() {
        return Err("Build a distribution from an Inlay source checkout.".into());
    }
    let output = export_destination(output)?;
    let parent = output
        .parent()
        .ok_or("The package directory needs a parent")?;
    fs::create_dir_all(parent)?;
    let scratch = Scratch::in_directory(parent)?;
    let staging = scratch.0.join("inlay-package");
    let runtime = staging.join("share/inlay");
    let prebuilt = runtime.join("prebuilt");
    fs::create_dir_all(&prebuilt)?;
    let bin = staging.join("bin");
    fs::create_dir_all(&bin)?;
    fs::copy(env::current_exe()?, bin.join("inlay"))?;

    for directory in ["engine/assets", "ios/Sources", "ios/Tools", "ios/Network"] {
        copy_tree(&source.join(directory), &runtime.join(directory))?;
    }
    let web = runtime.join("web");
    fs::create_dir(&web)?;
    for entry in fs::read_dir(source.join("web"))? {
        let entry = entry?;
        if entry.file_type()?.is_file() {
            fs::copy(entry.path(), web.join(entry.file_name()))?;
        }
    }
    copy_tree(&source.join("web/studio"), &web.join("studio"))?;
    fs::create_dir(runtime.join("scripts"))?;
    for file in ["ios/Package.swift", "scripts/preview_studio.py"] {
        fs::copy(source.join(file), runtime.join(file))?;
    }

    println!("Packaging the guest layout engine.");
    build_guest_layout(&source, &prebuilt.join("libpilotclaw_engine.a"))?;
    println!("Packaging the browser renderer and WASI adapter.");
    let browser = prebuilt.join("browser");
    fs::create_dir(&browser)?;
    build_browser_renderer(&source, &browser)?;
    build_browser_wasi(&source, &scratch.0, &prebuilt.join("wasi"))?;
    println!("Packaging patched SwiftOpenUI.");
    let upstream = swift_open_ui(&source)?;
    let swift_open_ui = prebuilt.join("SwiftOpenUI");
    fs::create_dir(&swift_open_ui)?;
    for file in ["Package.swift", "LICENSE"] {
        fs::copy(upstream.join(file), swift_open_ui.join(file))?;
    }
    for directory in ["Sources", "Tests", "Examples", "Plugins", "LICENSES"] {
        copy_tree(&upstream.join(directory), &swift_open_ui.join(directory))?;
    }
    fs::rename(&staging, &output)?;
    println!("Packaged Inlay in {}.", output.display());
    Ok(())
}
