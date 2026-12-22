from argparse import ArgumentTypeError
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from scripts.preview_studio import PreviewError, github_raw_url, https_base, stage_source


class PreviewSourceTests(unittest.TestCase):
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


if __name__ == "__main__":
    unittest.main()
