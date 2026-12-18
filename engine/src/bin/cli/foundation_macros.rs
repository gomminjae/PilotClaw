use std::fs;
use std::io;
use std::os::unix::fs::symlink;
use std::path::{Path, PathBuf};
use std::process::Command;

const FOUNDATION_MACROS: &str = "libFoundationMacros.dylib";

pub(super) fn external_plugin_path(scratch: &Path) -> io::Result<Option<String>> {
    let Some(platform) = xcrun_path(&["--show-sdk-platform-path"]) else {
        return Ok(None);
    };
    let library = platform
        .join("Developer/usr/lib/swift/host/plugins")
        .join(FOUNDATION_MACROS);
    if !library.is_file() {
        return Ok(None);
    }

    // Use the server from the same Xcode as the library, even when a standalone
    // Swift toolchain is selected for the guest build.
    let Some(developer) = platform.parent().and_then(Path::parent) else {
        return Ok(None);
    };
    let Some(server) = xcrun_path(&[
        "--toolchain",
        "XcodeDefault",
        "--find",
        "swift-plugin-server",
    ])
    .filter(|path| path.starts_with(developer.join("Toolchains")) && path.is_file()) else {
        return Ok(None);
    };

    let plugins = scratch.join("foundation-macros");
    let Some((directory, executable)) = plugins.to_str().zip(server.to_str()) else {
        return Ok(None);
    };
    if directory.contains('#') || executable.contains('#') {
        return Ok(None);
    }

    // Keep other macro modules on the standalone toolchain's search paths.
    fs::create_dir(&plugins)?;
    symlink(library, plugins.join(FOUNDATION_MACROS))?;
    Ok(Some(format!("{directory}#{executable}")))
}

fn xcrun_path(arguments: &[&str]) -> Option<PathBuf> {
    let output = Command::new("/usr/bin/xcrun")
        .args(["--sdk", "macosx"])
        .args(arguments)
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    let path = Path::new(std::str::from_utf8(&output.stdout).ok()?.trim_end());
    if !path.is_absolute() {
        return None;
    }
    path.canonicalize().ok()
}
