use std::fs;
use std::io;
use std::os::unix::fs::symlink;
use std::path::{Path, PathBuf};
use std::process::Command;

const PLUGINS: [&str; 3] = [
    "libFoundationMacros.dylib",
    "libSwiftDataMacros.dylib",
    "libPreviewsMacros.dylib",
];

pub(super) fn external_plugin_path(scratch: &Path) -> io::Result<Option<String>> {
    let Some(platform) = xcrun_path(&["--show-sdk-platform-path"]) else {
        return Ok(None);
    };
    let host_plugins = platform.join("Developer/usr/lib/swift/host/plugins");
    let libraries: Vec<_> = PLUGINS
        .iter()
        .map(|name| (name, host_plugins.join(name)))
        .filter(|(_, path)| path.is_file())
        .collect();
    if libraries.is_empty() {
        return Ok(None);
    }

    // Use the server from the same Xcode as the libraries, even when a standalone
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

    let plugins = scratch.join("apple-host-macros");
    let Some((directory, executable)) = plugins.to_str().zip(server.to_str()) else {
        return Ok(None);
    };
    if directory.contains('#') || executable.contains('#') {
        return Ok(None);
    }

    // Keep other macro modules on the standalone toolchain's search paths.
    fs::create_dir(&plugins)?;
    for (name, library) in libraries {
        symlink(library, plugins.join(name))?;
    }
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
