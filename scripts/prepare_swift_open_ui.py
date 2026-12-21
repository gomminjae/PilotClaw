"""Print the path to PilotClaw's patched SwiftOpenUI package."""

import hashlib
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


UPSTREAM = "https://github.com/codelynx/SwiftOpenUI.git"
REVISION = "be517e1c1b5a4e296ac1446ccfe319fe983b5ffe"
IOS = Path(__file__).resolve().parents[1] / "ios"
PATCHES = tuple(IOS / "patches" / name for name in (
    "swiftopenui-main-actor.patch",
    "swiftopenui-stack-spacing.patch",
    "swiftopenui-geometry.patch",
    "swiftopenui-safe-area.patch",
    "swiftopenui-image-accessibility.patch",
    "swiftopenui-image-rendering-mode.patch",
    "swiftopenui-button-role.patch",
    "swiftopenui-navigation-chrome.patch",
    "swiftopenui-focus-state.patch",
    "swiftopenui-material.patch",
))


def prepare_package():
    patches = tuple(path.read_bytes() for path in PATCHES)
    digest = hashlib.sha256(b"".join(patches)).hexdigest()
    directory = IOS / ".build" / "pilotclaw-swiftopenui" / f"{REVISION}-{digest}"
    package = directory / "SwiftOpenUI"
    if package.is_dir():
        return package

    directory.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=directory) as temp:
        source = Path(temp) / "SwiftOpenUI"
        subprocess.run(["git", "init", "--quiet", source], check=True)
        git = ["git", "-C", source]
        subprocess.run([*git, "fetch", "--quiet", "--depth=1", UPSTREAM, REVISION], check=True)
        subprocess.run([*git, "checkout", "--quiet", "--detach", REVISION], check=True)
        for patch in patches:
            subprocess.run([*git, "apply", "-"], input=patch, check=True)
        shutil.rmtree(source / ".git")
        try:
            # Builds can share a complete package. A concurrent preparer may
            # already have published the same revision and patch.
            source.rename(package)
        except OSError:
            if not package.is_dir():
                raise
    return package


if __name__ == "__main__":
    try:
        print(prepare_package())
    except (OSError, subprocess.CalledProcessError) as error:
        sys.exit(f"Could not prepare SwiftOpenUI at {REVISION}: {error}")
