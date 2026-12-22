"""Author a standalone preview using the local export command."""

import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import re
import subprocess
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


def export_source(executable, source, destination):
    with tempfile.TemporaryDirectory(prefix="preview-source-") as scratch:
        stage_source(source, Path(scratch))
        try:
            result = subprocess.run(
                [executable, "export", scratch, destination],
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                errors="replace",
                timeout=300,
                check=False,
            )
        except subprocess.TimeoutExpired:
            raise PreviewError("The build timed out. Try building again.") from None
        except OSError as error:
            raise PreviewError(f"Could not start the preview exporter. {error}") from error
    if result.returncode:
        raise PreviewError(result.stdout.strip()[-10000:] or "The preview exporter closed without producing a build.")


class PreviewFiles(SimpleHTTPRequestHandler):
    extensions_map = {**SimpleHTTPRequestHandler.extensions_map, ".wasm": "application/wasm"}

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
        return super().send_head()

    def list_directory(self, path):
        self.send_error(404)
        return None


class StudioHandler(SimpleHTTPRequestHandler):
    def __init__(self, *args, executable, output, preview_origin, public_base, build_lock, **kwargs):
        self.executable = executable
        self.output = output
        self.preview_origin = preview_origin
        self.public_base = public_base
        self.build_lock = build_lock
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
        if self.path != "/api/previews":
            self.send_error(404)
            return
        local_host = f"{HOST}:{self.server.server_port}"
        if self.headers.get("Host") != local_host or self.headers.get("Origin") != f"http://{local_host}":
            self.reply(403, error="Open the studio from its local address.")
            return
        if self.headers.get_content_type() != "application/json":
            self.reply(415, error="The studio accepts JSON build requests.")
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if not 0 < length <= MAX_REQUEST_BYTES:
                raise ValueError()
            payload = json.loads(self.rfile.read(length))
            value = payload.get("source") if isinstance(payload, dict) else None
            if not isinstance(value, str):
                raise ValueError()
        except ValueError:
            self.reply(400, error="Paste a Swift file under 256 KB or a public GitHub .swift link.")
            return
        if not self.build_lock.acquire(blocking=False):
            self.reply(409, error="A preview is building. Try again when it finishes.")
            return
        try:
            preview_id = uuid.uuid4().hex
            source = swift_source(value)
            export_source(self.executable, source, self.output / preview_id)
        except PreviewError as error:
            self.reply(422, error=str(error))
            return
        finally:
            self.build_lock.release()
        path = f"{preview_id}/index.html"
        self.reply(
            201,
            preview_url=self.preview_origin + path,
            embed_url=(self.public_base or self.preview_origin) + path,
            local_only=not self.public_base,
            folder=str(self.output / preview_id),
        )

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
    parser.add_argument("--base-url", type=https_base, help="HTTPS URL where the output directory will be hosted.")
    parser.add_argument("--no-open", action="store_true", help="Print the authoring URL without opening a browser.")
    args = parser.parse_args()
    if not 0 < args.port <= 65535:
        parser.error("--port must be between 1 and 65535.")
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    with ThreadingHTTPServer((HOST, 0), partial(PreviewFiles, directory=output)) as previews:
        handler = partial(
            StudioHandler,
            executable=args.executable,
            output=output,
            preview_origin=f"http://{HOST}:{previews.server_port}/",
            public_base=args.base_url,
            build_lock=threading.Lock(),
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
