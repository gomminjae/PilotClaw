"""Author a standalone preview using the local export command."""

import argparse
from dataclasses import dataclass
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import threading
from urllib.parse import quote, unquote, urlsplit, urlunsplit
import uuid
import webbrowser


HOST = "127.0.0.1"
MAX_SOURCE_BYTES = 256 * 1024
MAX_REQUEST_BYTES = MAX_SOURCE_BYTES * 6 + 64
STUDIO = Path(__file__).resolve().parents[1] / "web/studio"
STUDIO_FILES = {
    "/": "index.html",
    "/studio.css": "studio.css",
    "/studio.js": "studio.js",
}
EXPO_CLI = Path("node_modules/expo/bin/cli")
PAGES_DIRECTORY = "inlay-previews"
GITHUB_MAX_FILE_BYTES = 100 * 1024 * 1024
ENTRY_POINT = """import SwiftUI

@main
struct StudioPreview: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}
"""


class PreviewError(Exception):
    """An error that can be displayed beside the source."""

    def __init__(self, message, *, phase=None):
        super().__init__(message)
        self.phase = phase


def github_raw_url(link):
    try:
        url = urlsplit(link)
    except ValueError as error:
        raise PreviewError("Paste the URL of a public GitHub .swift file.") from error
    parts = [unquote(part) for part in url.path[1:].split("/")]
    if url.scheme != "https":
        raise PreviewError("Use an https:// URL for a public GitHub .swift file.")
    if url.netloc == "github.com" and len(parts) >= 5 and parts[2] == "blob":
        parts.pop(2)
    elif url.netloc != "raw.githubusercontent.com" or len(parts) < 4:
        raise PreviewError("Paste the URL of a public GitHub .swift file.")
    if not parts[-1].endswith(".swift") or any(
        part in ("", ".", "..") or "/" in part or "\\" in part for part in parts
    ):
        raise PreviewError("Choose a .swift file inside the GitHub repository.")
    return "https://raw.githubusercontent.com/" + "/".join(quote(part, safe="") for part in parts)


def github_repo_url(link):
    try:
        url = urlsplit(link)
    except ValueError:
        url = None
    if url and url.scheme == "https" and url.netloc.lower() == "github.com":
        match = re.fullmatch(r"/([a-zA-Z0-9-]+)/([a-zA-Z0-9_.-]+)/?", url.path)
        if match:
            owner, repo = match.groups()
            repo = repo.removesuffix(".git")
            if repo not in ("", ".", ".."):
                return f"https://github.com/{owner}/{repo}.git"
    raise PreviewError("Enter an HTTPS URL for a public GitHub repository, such as https://github.com/owner/repo.")


def swift_source(value):
    source = value.strip()
    if source.startswith(("https://", "http://")):
        url = github_raw_url(source)
        try:
            download = subprocess.run(
                [
                    "curl", "--disable", "--fail", "--silent", "--show-error",
                    "--proto", "=https", "--max-time", "15",
                    "--max-filesize", str(MAX_SOURCE_BYTES), "--", url,
                ],
                capture_output=True,
                timeout=20,
                check=False,
            )
        except FileNotFoundError:
            raise PreviewError("Install curl to load source from GitHub.") from None
        except (OSError, subprocess.TimeoutExpired):
            raise PreviewError("Could not reach GitHub. Try again.") from None
        if download.returncode == 63:
            raise PreviewError("Choose a Swift source file under 256 KB.")
        if download.returncode:
            raise PreviewError("Could not read that GitHub file. Check that the file and repository are public.")
        try:
            source = download.stdout.decode("utf-8-sig")
        except UnicodeDecodeError:
            raise PreviewError("The source file must contain UTF-8 Swift text.") from None
    if not source.strip():
        raise PreviewError("Paste Swift code or a public GitHub .swift link.")
    try:
        size = len(source.encode("utf-8"))
    except UnicodeEncodeError:
        raise PreviewError("The source file must contain UTF-8 Swift text.") from None
    if size > MAX_SOURCE_BYTES:
        raise PreviewError("Choose a Swift source file under 256 KB.")
    return source


def stage_source(source, directory):
    has_entry_point = re.search(r"(?m)^\s*@(?:main|UIApplicationMain)\b", source)
    if not has_entry_point:
        if not re.search(r"(?m)^\s*import\s+SwiftUI\b", source):
            source = 'import SwiftUI\n#sourceLocation(file: "Source.swift", line: 1)\n' + source
        (directory / "PreviewApp.swift").write_text(ENTRY_POINT, encoding="utf-8")
    (directory / "Source.swift").write_text(source, encoding="utf-8")


def run_inlay_json(command, *, timeout, description):
    try:
        result = subprocess.run(
            command, capture_output=True, text=True, errors="replace",
            timeout=timeout, check=False,
        )
    except subprocess.TimeoutExpired:
        raise PreviewError(f"{description} timed out. Try again.") from None
    except OSError as error:
        raise PreviewError(f"Could not start Inlay. {error}") from error
    try:
        report = json.loads(result.stdout)
    except ValueError:
        report = None
    if result.returncode:
        if isinstance(report, dict) and isinstance(report.get("diagnostics"), list):
            diagnostics = "\n".join(str(line) for line in report["diagnostics"])
            raise PreviewError(diagnostics[-10000:] or f"{description} failed.", phase=report.get("phase"))
        logs = (result.stderr + result.stdout).strip()
        raise PreviewError(logs[-10000:] or f"{description} failed.")
    if report is None:
        raise PreviewError(f"{description} returned an unreadable result.")
    return report


def export_ios(executable, project, destination, *, target=None, target_project=None):
    command = [executable, "export", project, destination, "--json"]
    if target is not None:
        command += ["--target", target]
    if target_project is not None:
        command += ["--target-project", target_project]
    run_inlay_json(command, timeout=300, description="The preview build")


def export_source(executable, source, destination):
    with tempfile.TemporaryDirectory(prefix="preview-source-") as scratch:
        stage_source(source, Path(scratch))
        export_ios(executable, scratch, destination)


def xcode_input(value, *, suffixes=(".xcodeproj", ".xcworkspace")):
    if sys.platform != "darwin":
        raise PreviewError("Open the studio on macOS to build Xcode projects.")
    try:
        if isinstance(value, str) and value.strip():
            project = Path(value.strip()).expanduser().resolve(strict=True)
            if project.suffix in suffixes and project.is_dir():
                return project
    except (OSError, ValueError, RuntimeError):
        pass
    raise PreviewError("Enter the path to an existing local " + " or ".join(suffixes) + ".")


def xcode_targets(executable, source):
    project = xcode_input(source)
    targets = run_inlay_json([executable, "targets", project], timeout=30, description="Reading app targets")
    if not targets:
        raise PreviewError("This Xcode input has no app targets. Choose a project or workspace that contains an app.")
    return targets


def expo_project(value):
    try:
        project = Path(value.strip()).expanduser().resolve(strict=True)
        if value.strip() and (project / "package.json").is_file():
            if not (project / EXPO_CLI).is_file():
                raise PreviewError("Install the Expo project's dependencies in that folder, then try again.")
            return project
    except (OSError, RuntimeError, ValueError):
        pass
    raise PreviewError("Enter the path to a local Expo project folder containing package.json.")


def run_project_command(command, project, timeout, description, env):
    try:
        result = subprocess.run(
            command,
            cwd=project,
            env={**os.environ, **env},
            capture_output=True,
            text=True,
            errors="replace",
            timeout=timeout,
            check=False,
        )
    except subprocess.TimeoutExpired:
        raise PreviewError(f"{description} timed out. Try building again.") from None
    except FileNotFoundError:
        program = command[0]
        requirement = {"node": "Node.js", "npm": "Node.js", "gh": "GitHub CLI"}.get(program, program)
        raise PreviewError(f"Install {requirement} and make sure {program} is on the studio's PATH.") from None
    if result.returncode:
        logs = (result.stdout + result.stderr).strip()
        raise PreviewError(f"{description} failed.\n{logs[-10000:]}".strip())
    return result.stdout


def run_expo(project, arguments, timeout):
    return run_project_command(
        ["node", str(EXPO_CLI), *arguments], project, timeout, "Expo",
        {"CI": "1", "NODE_ENV": "production"},
    )


def configure_expo(project, base_path):
    try:
        config = json.loads(run_expo(project, ["config", "--json"], timeout=30))
    except json.JSONDecodeError:
        raise PreviewError("Expo did not return a valid app configuration.") from None
    web = config.get("web") or {}
    if web.get("bundler") not in (None, "metro"):
        raise PreviewError("Set web.bundler to metro in the Expo app configuration.")
    config.pop("_internal", None)
    config["web"] = {**web, "bundler": "metro"}
    if web.get("output") == "server":
        config["web"]["output"] = "static"
    config["experiments"] = {**(config.get("experiments") or {}), "baseUrl": base_path}
    # Expo prefers dynamic configuration over app.config.json.
    for extension in ("ts", "mts", "cts", "js", "mjs", "cjs", "json"):
        (project / f"app.config.{extension}").unlink(missing_ok=True)
    (project / "app.config.json").write_text(json.dumps({"expo": config}), encoding="utf-8")


def publish_expo(staged_project, destination, base_path):
    try:
        with tempfile.TemporaryDirectory(prefix=".inlay-expo-", dir=destination.parent) as staging:
            staged_export = Path(staging).resolve() / "web"
            configure_expo(staged_project, base_path)
            run_expo(
                staged_project,
                ["export", "--platform", "web", "--output-dir", str(staged_export)],
                timeout=300,
            )
            server_manifest = staged_export / "server" / "_expo" / "routes.json"
            if not (staged_export / "index.html").is_file() or server_manifest.is_file():
                raise PreviewError("Expo must produce a static web export with an index.html at its root.")
            staged_export.rename(destination)
    except OSError as error:
        raise PreviewError(f"Could not stage the Expo preview. {error}") from error


def export_expo(project, destination, base_path):
    try:
        with tempfile.TemporaryDirectory(prefix="inlay-expo-project-") as scratch:
            scratch = Path(scratch).resolve()
            staged_project = scratch / project.name
            excluded = {scratch, destination.parent} - {project}

            def ignore(directory, names):
                return {".git", ".expo"}.intersection(names) | {
                    path.name for path in excluded if path.parent == Path(directory)
                }

            shutil.copytree(project, staged_project, symlinks=True, ignore=ignore)
            publish_expo(staged_project, destination, base_path)
    except OSError as error:
        raise PreviewError(f"Could not copy the Expo project. {error}") from error


def export_github_expo(link, destination, base_path):
    url = github_repo_url(link)
    with tempfile.TemporaryDirectory(prefix="inlay-expo-github-") as scratch:
        root = Path(scratch)
        project = root / "app"
        run_project_command(
            [
                "git", "-c", "credential.helper=", "-c", f"core.hooksPath={os.devnull}",
                "clone", "--depth", "1", "--no-tags", "--template=", "--", url, str(project),
            ],
            root,
            120,
            "GitHub checkout",
            {
                "GIT_CONFIG_GLOBAL": os.devnull,
                "GIT_CONFIG_NOSYSTEM": "1",
                "GIT_TERMINAL_PROMPT": "0",
                "GIT_ASKPASS": "",
                "SSH_ASKPASS": "",
            },
        )
        if not (project / "package.json").is_file() or not any(
            (project / lockfile).is_file() for lockfile in ("package-lock.json", "npm-shrinkwrap.json")
        ):
            raise PreviewError("Use an Expo repository with package.json and an npm lockfile at its root.")
        run_project_command(
            ["npm", "ci", "--include=dev", "--ignore-scripts", "--no-audit", "--no-fund"],
            project, 300, "Expo dependency installation", {"CI": "1"},
        )
        publish_expo(expo_project(str(project)), destination, base_path)


@dataclass(frozen=True)
class PagesSite:
    repository: str
    branch: str
    source_path: str
    base_url: str


def github_pages_site(repository):
    if not re.fullmatch(r"[a-zA-Z0-9-]+/[a-zA-Z0-9_.-]+", repository):
        raise PreviewError("Use --pages OWNER/REPO for a GitHub Pages repository.")
    remote = github_repo_url(f"https://github.com/{repository}")
    repository = urlsplit(remote).path[1:].removesuffix(".git")
    raw = run_project_command(
        ["gh", "api", "--hostname", "github.com", f"repos/{repository}/pages"],
        None, 30, "Reading GitHub Pages settings", {"GH_PROMPT_DISABLED": "1"},
    )
    try:
        config = json.loads(raw)
        source = config.get("source") or {}
        if (
            config.get("build_type") == "workflow" or not config.get("public")
            or source.get("path") not in ("/", "/docs")
            or not isinstance(source.get("branch"), str) or not source["branch"]
        ):
            raise PreviewError("Use a public GitHub Pages site configured to deploy from a branch.")
        site_url = https_base(config["html_url"])
    except (ValueError, TypeError, KeyError, AttributeError, argparse.ArgumentTypeError):
        raise PreviewError("GitHub Pages did not return a valid HTTPS site URL.") from None
    return PagesSite(repository, source["branch"], source["path"], f"{site_url}{PAGES_DIRECTORY}/")


def pages_git(directory, *arguments):
    return run_project_command(
        [
            "git", "-c", "credential.helper=", "-c", "credential.helper=!gh auth git-credential",
            "-c", f"core.hooksPath={os.devnull}", *arguments,
        ],
        directory, 120, "GitHub Pages Git command", {"GIT_TERMINAL_PROMPT": "0", "GH_PROMPT_DISABLED": "1"},
    )


def publish_to_pages(site, export):
    if github_pages_site(site.repository) != site:
        raise PreviewError("The GitHub Pages settings changed. Restart Studio and rebuild the preview.")
    if export.is_symlink() or not (export / "index.html").is_file():
        raise PreviewError("Build a preview before publishing to GitHub Pages.")
    try:
        for directory, dirs, files in os.walk(export):
            folder = Path(directory)
            if any(name.casefold() == ".git" or (folder / name).is_symlink() for name in dirs + files):
                raise PreviewError("A GitHub Pages export cannot contain symbolic links or Git metadata.")
            for name in files:
                asset = folder / name
                if asset.stat().st_size > GITHUB_MAX_FILE_BYTES:
                    raise PreviewError(f"{asset.relative_to(export)} exceeds GitHub's 100 MiB file limit.")
        with tempfile.TemporaryDirectory(prefix="inlay-pages-") as scratch:
            checkout = Path(scratch) / "site"
            pages_git(
                Path(scratch), "clone", "--depth", "1", "--no-tags", "--template=",
                "--branch", site.branch, "--", f"https://github.com/{site.repository}.git", str(checkout),
            )
            root = checkout / site.source_path.lstrip("/")
            marker = root / ".nojekyll"
            if root.is_symlink() or marker.is_symlink() or not marker.is_file():
                raise PreviewError("Add a .nojekyll file to the GitHub Pages publishing folder for static previews.")
            parent = root / PAGES_DIRECTORY
            destination = parent / export.name
            if parent.is_symlink() or destination.is_symlink():
                raise PreviewError("The GitHub Pages preview folder cannot be a symbolic link.")
            if (destination / "index.html").is_file():
                # A previous push may have succeeded before Studio received the response.
                return
            parent.mkdir(exist_ok=True)
            shutil.copytree(export, destination, symlinks=True)
            pages_git(checkout, "add", "--force", "--", destination.relative_to(checkout).as_posix())
            pages_git(checkout, "commit", "-m", f"Publish Inlay preview {export.name}")
            pages_git(checkout, "push", "origin", f"HEAD:refs/heads/{site.branch}")
    except OSError as error:
        raise PreviewError(f"Could not prepare the GitHub Pages export. {error}") from error


class PreviewFiles(SimpleHTTPRequestHandler):
    extensions_map = {**SimpleHTTPRequestHandler.extensions_map, ".wasm": "application/wasm"}

    def __init__(self, *args, mount_path, **kwargs):
        self.mount_path = unquote(mount_path)
        super().__init__(*args, **kwargs)

    def translate_path(self, path):
        decoded = unquote(urlsplit(path).path)
        if self.mount_path != "/" and decoded.startswith(self.mount_path):
            path = "/" + quote(decoded[len(self.mount_path):])
        return super().translate_path(path)

    def send_head(self):
        directory = Path(self.directory)
        file = Path(self.translate_path(self.path)).resolve()
        try:
            parts = file.relative_to(directory).parts
        except ValueError:
            parts = ()
        if not parts or not re.fullmatch(r"[a-f0-9]{32}", parts[0]):
            self.send_error(404)
            return None
        if len(parts) > 1 and not file.suffix and "text/html" in self.headers.get("Accept", ""):
            build = directory / parts[0]
            if (build / "_expo" / "static").is_dir():
                page = file.with_suffix(".html")
                if not page.is_file() and not file.exists():
                    page = build / "index.html"
                if page.is_file() and page.resolve().is_relative_to(build):
                    self.path = "/" + quote(page.relative_to(directory).as_posix())
        return super().send_head()

    def list_directory(self, path):
        self.send_error(404)
        return None


class StudioHandler(SimpleHTTPRequestHandler):
    def __init__(
        self, *args, executable, output, preview_origin, public_base, mount_path, build_lock, pages, pages_previews,
        **kwargs,
    ):
        self.executable = executable
        self.output = output
        self.preview_origin = preview_origin
        self.public_base = public_base
        self.mount_path = mount_path
        self.build_lock = build_lock
        self.pages = pages
        self.pages_previews = pages_previews
        super().__init__(*args, directory=STUDIO, **kwargs)

    def do_GET(self):
        self.serve_studio(super().do_GET)

    def do_HEAD(self):
        self.serve_studio(super().do_HEAD)

    def serve_studio(self, serve):
        requested = STUDIO_FILES.get(urlsplit(self.path).path)
        if requested is None:
            self.send_error(404)
            return
        self.path = "/" + requested
        serve()

    def do_POST(self):
        publish = re.fullmatch(r"/api/previews/([a-f0-9]{32})/publish", self.path)
        if self.path not in ("/api/previews", "/api/xcode/targets") and not publish:
            self.send_error(404)
            return
        local_host = f"{HOST}:{self.server.server_port}"
        if self.headers.get("Host") != local_host or self.headers.get("Origin") != f"http://{local_host}":
            self.reply(403, error="Open the studio from its local address.")
            return
        if self.headers.get_content_type() != "application/json":
            self.reply(415, error="The studio accepts JSON requests.")
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if not 0 < length <= MAX_REQUEST_BYTES:
                raise ValueError()
            payload = json.loads(self.rfile.read(length))
            if not isinstance(payload, dict):
                raise ValueError()
        except ValueError:
            self.reply(400, error="Send a valid JSON request.")
            return
        if publish:
            self.publish_preview(publish.group(1))
            return
        if self.path == "/api/xcode/targets":
            try:
                self.reply(200, targets=xcode_targets(self.executable, payload.get("source")))
            except PreviewError as error:
                self.reply(422, error=str(error))
            return
        self.build_preview(payload)

    def build_preview(self, payload):
        try:
            kind = payload.get("kind", "swift")
            value = payload.get("source")
            if kind not in ("swift", "expo", "xcode") or not isinstance(value, str):
                raise ValueError()
        except ValueError:
            self.reply(400, error="Enter Swift source, an Xcode project, or an Expo project.")
            return
        if not self.build_lock.acquire(blocking=False):
            self.reply(409, error="Wait for the current build or publication to finish.")
            return
        try:
            preview_id = uuid.uuid4().hex
            destination = self.output / preview_id
            if kind == "expo":
                path = f"{preview_id}/"
                base_path = self.mount_path + preview_id
                preview_url = self.preview_origin + base_path[1:] + "/"
                value = value.strip()
                if value.startswith(("http://", "https://")):
                    export_github_expo(value, destination, base_path)
                else:
                    export_expo(expo_project(value), destination, base_path)
            else:
                path = f"{preview_id}/index.html"
                preview_url = self.preview_origin + path
                if kind == "xcode":
                    target = payload.get("target")
                    if not isinstance(target, str) or not target.strip():
                        raise PreviewError("Choose an Xcode app target.")
                    project = xcode_input(value)
                    target_project = (
                        xcode_input(payload["targetProject"], suffixes=(".xcodeproj",))
                        if "targetProject" in payload else None
                    )
                    export_ios(self.executable, project, destination, target=target, target_project=target_project)
                else:
                    export_source(self.executable, swift_source(value), destination)
            pages = {}
            if self.pages:
                self.pages_previews[preview_id] = path
                pages = {
                    "pages_repository": self.pages.repository,
                    "pages_branch": self.pages.branch,
                    "publish_url": f"/api/previews/{preview_id}/publish",
                }
        except PreviewError as error:
            self.reply(422, error=str(error), phase=error.phase)
            return
        finally:
            self.build_lock.release()
        self.reply(
            201,
            preview_url=preview_url,
            embed_url=self.public_base + path if self.public_base else preview_url,
            local_only=not self.public_base,
            folder=str(destination),
            **pages,
        )

    def publish_preview(self, preview_id):
        path = self.pages_previews.get(preview_id)
        if not self.pages or path is None:
            self.reply(404, error="Build this preview in the current Studio session before publishing it.")
            return
        if not self.build_lock.acquire(blocking=False):
            self.reply(409, error="Wait for the current build or publication to finish.")
            return
        try:
            publish_to_pages(self.pages, self.output / preview_id)
        except PreviewError as error:
            self.reply(422, error=str(error))
            return
        finally:
            self.build_lock.release()
        self.reply(200, embed_url=self.pages.base_url + path)

    def reply(self, status, **data):
        body = json.dumps(data).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)


def https_base(value):
    try:
        url = urlsplit(value)
        url.port
    except ValueError:
        raise argparse.ArgumentTypeError("Use a valid HTTPS base URL.") from None
    if (
        url.scheme != "https" or not url.hostname or url.username or url.password
        or url.query or url.fragment or any(character.isspace() for character in value)
    ):
        raise argparse.ArgumentTypeError("Use an HTTPS base URL without credentials, a query, or a fragment.")
    return urlunsplit(("https", url.netloc, url.path.rstrip("/") + "/", "", ""))


def main():
    parser = argparse.ArgumentParser(prog="inlay studio", description=__doc__)
    parser.add_argument("executable", help=argparse.SUPPRESS)
    parser.add_argument("--port", type=int, default=8787, help="Authoring port (default: 8787).")
    parser.add_argument("--output", type=Path, default=Path("dist/previews"), help="Directory for exported previews.")
    hosting = parser.add_mutually_exclusive_group()
    hosting.add_argument("--base-url", type=https_base, help="HTTPS URL where the output directory will be hosted.")
    hosting.add_argument("--pages", metavar="OWNER/REPO", help="Publish previews to an existing GitHub Pages site.")
    parser.add_argument("--no-open", action="store_true", help="Print the authoring URL without opening a browser.")
    args = parser.parse_args()
    if not 0 < args.port <= 65535:
        parser.error("--port must be between 1 and 65535.")
    try:
        pages = github_pages_site(args.pages) if args.pages else None
    except PreviewError as error:
        parser.error(str(error))
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    hosting_base = pages.base_url if pages else args.base_url
    mount_path = urlsplit(hosting_base).path if hosting_base else "/"
    preview_handler = partial(PreviewFiles, directory=output, mount_path=mount_path)
    with ThreadingHTTPServer((HOST, 0), preview_handler) as previews:
        handler = partial(
            StudioHandler,
            executable=args.executable,
            output=output,
            preview_origin=f"http://{HOST}:{previews.server_port}/",
            public_base=args.base_url,
            mount_path=mount_path,
            build_lock=threading.Lock(),
            pages=pages,
            pages_previews={},
        )
        with ThreadingHTTPServer((HOST, args.port), handler) as studio:
            threading.Thread(target=previews.serve_forever, daemon=True).start()
            url = f"http://{HOST}:{studio.server_port}/"
            print(f"Preview studio: {url}\nExports: {output}", flush=True)
            if not args.no_open:
                threading.Thread(target=webbrowser.open, args=(url,), daemon=True).start()
            try:
                studio.serve_forever()
            except KeyboardInterrupt:
                pass
            finally:
                previews.shutdown()


if __name__ == "__main__":
    main()
