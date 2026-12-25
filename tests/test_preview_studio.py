from argparse import ArgumentTypeError
import json
from pathlib import Path
from subprocess import CompletedProcess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from scripts.preview_studio import (
    GITHUB_MAX_FILE_BYTES,
    PreviewError,
    PagesSite,
    expo_project,
    export_ios,
    export_expo,
    export_github_expo,
    github_raw_url,
    github_repo_url,
    github_pages_site,
    https_base,
    publish_to_pages,
    stage_source,
    xcode_targets,
)


class PreviewSourceTests(unittest.TestCase):
    def test_lists_targets_through_the_local_xcode_bundle(self):
        with TemporaryDirectory() as directory:
            project = Path(directory).resolve() / "Two app targets.xcworkspace"
            project.mkdir()
            targets = [{"name": "Preview", "project": str(project.parent / "App.xcodeproj")}]
            with patch("scripts.preview_studio.sys.platform", "darwin"):
                with patch("scripts.preview_studio.subprocess.run", return_value=CompletedProcess([], 0, json.dumps(targets), "")) as run:
                    self.assertEqual(xcode_targets("inlay", str(project)), targets)
                self.assertEqual(run.call_args.args[0], ["inlay", "targets", project])

    def test_ios_export_reports_the_failed_stage_without_a_second_build(self):
        report = {"passed": False, "phase": "swift-build", "diagnostics": ["Unsupported API"]}
        with patch("scripts.preview_studio.subprocess.run", return_value=CompletedProcess([], 1, json.dumps(report), "")) as run:
            with self.assertRaisesRegex(PreviewError, "Unsupported API") as error:
                export_ios("inlay", "Demo.xcworkspace", "preview", target="App", target_project="App.xcodeproj")
        run.assert_called_once()
        self.assertEqual(error.exception.phase, "swift-build")
        self.assertEqual(run.call_args.args[0], [
            "inlay", "export", "Demo.xcworkspace", "preview", "--json",
            "--target", "App", "--target-project", "App.xcodeproj",
        ])

    def test_github_file_links_use_the_raw_host(self):
        link = "https://github.com/example/project/blob/deadbeef/Examples/My%20App.swift?plain=1#L5"
        raw = "https://raw.githubusercontent.com/example/project/deadbeef/Examples/My%20App.swift"
        self.assertEqual(github_raw_url(link), raw)
        self.assertEqual(github_raw_url(raw), raw)

    def test_import_rejects_other_hosts_and_non_source_paths(self):
        for link in (
            "https://github.com.example.org/example/project/blob/main/App.swift",
            "https://github.com@example.org/example/project/blob/main/App.swift",
            "https://github.com/example/project",
            "http://github.com/example/project/blob/main/App.swift",
            "https://github.com/example/project/blob/main/%2e%2e/App.swift",
            "https://github.com/example/project/blob/main/README.md",
        ):
            with self.subTest(link=link), self.assertRaises(PreviewError):
                github_raw_url(link)

    def test_expo_github_import_accepts_only_repository_links(self):
        self.assertEqual(github_repo_url("https://github.com/example/mobile/"), "https://github.com/example/mobile.git")
        for value in (
            "http://github.com/example/mobile",
            "https://github.com.example.org/example/mobile",
            "https://user@github.com/example/mobile",
            "https://github.com/example/mobile/tree/main",
            "https://github.com/example/%2Emobile",
            "https://github.com/example/..",
        ):
            with self.subTest(value=value), self.assertRaises(PreviewError):
                github_repo_url(value)

    def test_expo_github_import_stops_before_install_without_a_lockfile(self):
        def clone_repo(command, cwd, timeout, description, env):
            self.assertEqual(command[0], "git")
            self.assertEqual(command[-2], "https://github.com/example/mobile.git")
            project = Path(command[-1])
            project.mkdir()
            (project / "package.json").write_text("{}")

        with TemporaryDirectory() as directory:
            with patch("scripts.preview_studio.run_project_command", side_effect=clone_repo) as run:
                with self.assertRaisesRegex(PreviewError, "npm lockfile"):
                    export_github_expo(
                        "https://github.com/example/mobile", Path(directory) / "preview", "/preview",
                    )
                run.assert_called_once()

    def test_existing_app_entry_point_is_preserved(self):
        source = "import SwiftUI\n\n@main\nstruct MyApp: App {}"
        with TemporaryDirectory() as directory:
            folder = Path(directory)
            stage_source(source, folder)
            self.assertEqual((folder / "Source.swift").read_text(), source)
            self.assertFalse((folder / "PreviewApp.swift").exists())

    def test_content_view_gets_an_entry_point_and_import(self):
        source = "struct ContentView: View { var body: some View { Text(\"Hello\") } }"
        with TemporaryDirectory() as directory:
            folder = Path(directory)
            stage_source(source, folder)
            self.assertIn("WindowGroup { ContentView() }", (folder / "PreviewApp.swift").read_text())
            self.assertIn(source, (folder / "Source.swift").read_text())
            self.assertTrue((folder / "Source.swift").read_text().startswith("import SwiftUI\n"))

    def test_public_base_links_keep_the_hosted_directory(self):
        self.assertEqual(https_base("https://example.org/apps"), "https://example.org/apps/")
        for value in ("http://example.org/", "https://example.org/?q=1", "https://user@example.org/"):
            with self.subTest(value=value), self.assertRaises(ArgumentTypeError):
                https_base(value)

    def test_pages_base_preserves_the_site_subpath(self):
        site = {
            "build_type": "legacy",
            "public": True,
            "html_url": "https://example.github.io/project/",
            "source": {"branch": "gh-pages", "path": "/docs"},
        }
        with patch("scripts.preview_studio.run_project_command", return_value=json.dumps(site)):
            self.assertEqual(
                github_pages_site("example/project"),
                PagesSite("example/project", "gh-pages", "/docs", "https://example.github.io/project/inlay-previews/"),
            )
        for overrides in ({"build_type": "workflow"}, {"public": False}):
            with patch("scripts.preview_studio.run_project_command", return_value=json.dumps(site | overrides)):
                with self.assertRaisesRegex(PreviewError, "public GitHub Pages site"):
                    github_pages_site("example/project")

    def test_pages_publish_refuses_symlinks_in_export(self):
        site = PagesSite("example/project", "gh-pages", "/", "https://example.github.io/project/inlay-previews/")
        with TemporaryDirectory() as directory:
            root = Path(directory)
            export = root / ("a" * 32)
            export.mkdir()
            (export / "index.html").write_text("<p>Preview</p>")
            (export / "external.txt").symlink_to(root / "external.txt")
            with patch("scripts.preview_studio.github_pages_site", return_value=site):
                with patch("scripts.preview_studio.pages_git") as git:
                    with self.assertRaisesRegex(PreviewError, "symbolic links"):
                        publish_to_pages(site, export)
                    git.assert_not_called()

    def test_pages_publish_checks_github_file_limit_before_cloning(self):
        site = PagesSite("example/project", "gh-pages", "/", "https://example.github.io/project/inlay-previews/")
        with TemporaryDirectory() as directory:
            export = Path(directory)
            (export / "index.html").write_text("<p>Preview</p>")
            with (export / "App.wasm").open("wb") as asset:
                asset.truncate(GITHUB_MAX_FILE_BYTES + 1)
            with patch("scripts.preview_studio.github_pages_site", return_value=site):
                with patch("scripts.preview_studio.pages_git") as git:
                    with self.assertRaisesRegex(PreviewError, r"App\.wasm exceeds GitHub's 100 MiB file limit"):
                        publish_to_pages(site, export)
                    git.assert_not_called()

    def test_expo_project_reports_missing_dependencies(self):
        with TemporaryDirectory() as directory:
            project = Path(directory) / "My app"
            project.mkdir()
            (project / "package.json").write_text("{}")
            with self.assertRaisesRegex(PreviewError, "dependencies"):
                expo_project(str(project))

    def test_expo_export_applies_static_host_settings_to_a_copy(self):
        with TemporaryDirectory() as directory:
            project = Path(directory).resolve() / "My app"
            project.mkdir()
            original_config = project / "app.config.js"
            original_config.write_text("module.exports = { name: 'My app' };")
            output = project / "previews"
            output.mkdir()
            destination = output / ("a" * 32)
            base_path = f"/apps/{destination.name}"

            def fake_expo(staged_project, arguments, timeout):
                self.assertNotEqual(staged_project, project)
                self.assertFalse((staged_project / output.name).exists())
                if arguments[0] == "config":
                    self.assertTrue((staged_project / original_config.name).is_file())
                    return '{"name":"My app","web":{"output":"server"},"experiments":{"typedRoutes":true}}'

                config = json.loads((staged_project / "app.config.json").read_text())["expo"]
                self.assertFalse((staged_project / original_config.name).exists())
                self.assertEqual(config["web"], {"output": "static", "bundler": "metro"})
                self.assertEqual(config["experiments"], {"typedRoutes": True, "baseUrl": base_path})
                staged_export = Path(arguments[-1])
                staged_export.mkdir()
                (staged_export / "index.html").write_text("<p>My app</p>")

            with patch("scripts.preview_studio.run_expo", side_effect=fake_expo):
                export_expo(project, destination, base_path)

            self.assertEqual(original_config.read_text(), "module.exports = { name: 'My app' };")
            self.assertFalse((project / "app.config.json").exists())
            self.assertEqual((destination / "index.html").read_text(), "<p>My app</p>")
            self.assertEqual(list(output.iterdir()), [destination])


if __name__ == "__main__":
    unittest.main()
