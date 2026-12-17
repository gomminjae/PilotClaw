import unittest
from pathlib import Path
import xml.etree.ElementTree as ET

from prepare_storyboard import prepare


FIXTURE = Path(__file__).resolve().parents[1] / "examples/uikit-storyboard/Main.storyboard"


class StoryboardTests(unittest.TestCase):
    def setUp(self):
        self.document = ET.parse(FIXTURE).getroot()

    def test_generates_nested_views_and_viewport_sized_scene(self):
        source = prepare(self.document)
        self.assertIn("UIWindow(windowScene: windowScene)", source)
        self.assertIn("view3.addSubview(view4)", source)
        self.assertIn("view3.addSubview(view5)", source)
        self.assertIn("view0.addSubview(view3)", source)
        self.assertIn("view3.heightAnchor.constraint(equalToConstant: 104.0)", source)
        self.assertIn("view2.leadingAnchor.constraint(equalTo: view0.safeAreaLayoutGuide.leadingAnchor", source)
        self.assertLess(source.index("view0.addSubview(view3)"), source.index("constraint.isActive = true"))

    def test_generates_system_label_font(self):
        source = prepare(self.document)
        self.assertIn("view4.font = .systemFont(ofSize: 26.0, weight: .semibold)", source)
        self.assertNotIn("view2.font =", source)

    def test_rejects_invalid_system_font_size(self):
        font = self.document.find(".//label[@id='pc5-LB-002']/fontDescription")
        font.set("pointSize", "0")
        with self.assertRaisesRegex(ValueError, "font size must be positive"):
            prepare(self.document)

    def test_reports_unsupported_connection_with_id_and_property(self):
        controller = self.document.find(".//viewController")
        connections = ET.SubElement(controller, "connections")
        ET.SubElement(connections, "outlet", id="outlet-1", property="heading", destination="pc5-LB-001")
        with self.assertRaisesRegex(ValueError, "<outlet id='outlet-1' property='heading'.*unsupported connection"):
            prepare(self.document)

    def test_reports_unsupported_subview_with_id(self):
        ET.SubElement(self.document.find(".//subviews"), "imageView", id="image-1")
        with self.assertRaisesRegex(ValueError, "<imageView id='image-1'>: unsupported element"):
            prepare(self.document)

    def test_reports_constraint_target_with_constraint_id(self):
        self.document.find(".//constraint[@id='pc5-CT-002']").set("secondItem", "missing-view")
        with self.assertRaisesRegex(ValueError, "pc5-CT-002.*unknown view or layout guide ID 'missing-view'"):
            prepare(self.document)

    def test_rejects_additional_scene(self):
        ET.SubElement(self.document.find("scenes"), "scene", id="scene-2")
        with self.assertRaisesRegex(ValueError, "<scene id='scene-2'>: only one <scene>"):
            prepare(self.document)

    def test_escapes_swift_quotes_interpolation_and_unicode(self):
        self.document.find(".//label").set("text", r'"회의" \(message)')
        self.assertIn(r'.text = "\"\u{D68C}\u{C758}\" \\(message)"', prepare(self.document))
