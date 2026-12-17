#!/usr/bin/env python3
"""Generate a Swift UIKit preview from a static Interface Builder storyboard."""

import argparse
import math
from pathlib import Path
from tempfile import NamedTemporaryFile
import xml.etree.ElementTree as ET


ANCHOR_AXES = {
    "leading": "x", "trailing": "x", "left": "x", "right": "x", "centerX": "x",
    "top": "y", "bottom": "y", "centerY": "y",
    "width": "size", "height": "size",
}
RELATIONS = {
    "equal": "equalTo", "greaterThanOrEqual": "greaterThanOrEqualTo",
    "lessThanOrEqual": "lessThanOrEqualTo",
}


def describe(element):
    detail = " ".join(
        f"{key}={element.attrib[key]!r}"
        for key in ("id", "property", "selector", "identifier", "destination")
        if key in element.attrib
    )
    return f"<{element.tag}{' ' + detail if detail else ''}>"


def fail(element, message):
    raise ValueError(f"{describe(element)}: {message}")


def expect(element, attributes="", children=""):
    allowed_attributes = {"id", "userLabel", *attributes.split()}
    allowed_children = set(children.split())
    for name in element.attrib:
        if name not in allowed_attributes:
            fail(element, f"unsupported attribute {name!r}")
    for child in element:
        if child.tag not in allowed_children:
            if child.tag == "connections" and len(child):
                fail(child[0], f"unsupported connection on {describe(element)}")
            fail(child, f"unsupported element in {describe(element)}")


def single(element, tag, *, required=False):
    matches = element.findall(tag)
    if len(matches) > 1:
        fail(matches[1], f"only one <{tag}> is supported in {describe(element)}")
    if required and not matches:
        fail(element, f"missing <{tag}>")
    return next(iter(matches), None)


def number(element, attribute, default=None):
    value = element.get(attribute, default)
    try:
        result = float(value)
        if math.isfinite(result):
            return result
    except (TypeError, ValueError):
        pass
    fail(element, f"expected a finite number for {attribute!r}, got {value!r}")


def swift_string(value):
    escaped = {'"': '\\"', "\\": "\\\\"}
    return '"' + "".join(
        escaped.get(char, char) if " " <= char <= "~" else f"\\u{{{ord(char):X}}}"
        for char in value
    ) + '"'


def initial_controller(document):
    if document.tag != "document" or document.get("type") != "com.apple.InterfaceBuilder3.CocoaTouch.Storyboard.XIB":
        fail(document, "expected an iOS storyboard document")
    expect(document, "type version toolsVersion targetRuntime propertyAccessControl useAutolayout "
           "useTraitCollections useSafeAreas colorMatched initialViewController", "device dependencies scenes")
    scenes = single(document, "scenes", required=True)
    expect(scenes, children="scene")
    scene = single(scenes, "scene", required=True)
    expect(scene, "sceneID", "objects")
    objects = single(scene, "objects", required=True)
    expect(objects, children="viewController placeholder")
    placeholder = single(objects, "placeholder")
    if placeholder is not None:
        expect(placeholder, "placeholderIdentifier sceneMemberID")
        if placeholder.get("placeholderIdentifier") != "IBFirstResponder":
            fail(placeholder, "only the First Responder placeholder is supported")
    controller = single(objects, "viewController", required=True)
    expect(controller, "sceneMemberID title", "view")
    if not controller.get("id") or controller.get("id") != document.get("initialViewController"):
        fail(controller, "expected the view controller selected by initialViewController")
    return controller


class SwiftScene:
    def __init__(self):
        self.items = {}
        self.lines = []
        self.constraints = []

    def add_item(self, element, expression):
        identifier = element.get("id")
        if not identifier or identifier in self.items:
            fail(element, "expected a unique view or layout guide ID")
        self.items[identifier] = expression

    def view(self, element, parent=None):
        label = element.tag == "label"
        expect(element, "key contentMode opaque translatesAutoresizingMaskIntoConstraints"
               + (" text textAlignment lineBreakMode baselineAdjustment adjustsFontSizeToFit" if label else ""),
               "rect color constraints " + ("fontDescription nil" if label else "subviews viewLayoutGuide"))
        if parent is None and element.get("key") != "view":
            fail(element, "expected the controller's root view (key='view')")
        allowed_modes = ("scaleToFill", "left") if label else ("scaleToFill",)
        if element.get("contentMode", "scaleToFill") not in allowed_modes:
            fail(element, f"unsupported contentMode {element.get('contentMode')!r}")

        name = f"view{len(self.items)}"
        self.add_item(element, name)
        kind = "UILabel" if label else "UIView"
        rect = single(element, "rect")
        frame = ".zero"
        if rect is not None:
            expect(rect, "key x y width height")
            if rect.get("key") != "frame":
                fail(rect, "expected key='frame'")
            x, y, width, height = (number(rect, key) for key in ("x", "y", "width", "height"))
            if width < 0 or height < 0:
                fail(rect, "frame dimensions must be nonnegative")
            frame = f"CGRect(x: {x}, y: {y}, width: {width}, height: {height})"
        self.lines.append(f"let {name} = {kind}(frame: {frame})")
        translates = element.get("translatesAutoresizingMaskIntoConstraints", "YES")
        if translates not in ("YES", "NO"):
            fail(element, "translatesAutoresizingMaskIntoConstraints must be YES or NO")
        if translates == "NO" and parent is not None:
            self.lines.append(f"{name}.translatesAutoresizingMaskIntoConstraints = false")
        if label:
            self.label(element, name)
        self.colors(element, name, label)

        guide = single(element, "viewLayoutGuide")
        if guide is not None:
            expect(guide, "key")
            if guide.get("key") != "safeArea":
                fail(guide, "only the safe-area layout guide is supported")
            self.add_item(guide, f"{name}.safeAreaLayoutGuide")
        subviews = single(element, "subviews")
        if subviews is not None:
            expect(subviews, children="view label")
            for subview in subviews:
                self.view(subview, parent=name)
        constraints = single(element, "constraints")
        if constraints is not None:
            expect(constraints, children="constraint")
            self.constraints.extend((constraint, element.get("id")) for constraint in constraints)
        if parent is not None:
            self.lines.append(f"{parent}.addSubview({name})")
        return name

    def label(self, element, name):
        for key, default in (("textAlignment", "natural"), ("lineBreakMode", "tailTruncation"),
                             ("baselineAdjustment", "alignBaselines"), ("adjustsFontSizeToFit", "NO")):
            if element.get(key, default) != default:
                fail(element, f"only the default {key} ({default}) is supported")
        font = single(element, "fontDescription")
        if font is not None:
            expect(font, "key type pointSize weight")
            kind = font.get("type")
            if font.get("key") != "fontDescription" or kind not in ("system", "boldSystem"):
                fail(font, "expected a system font description")
            weight = font.get("weight", "bold" if kind == "boldSystem" else "regular")
            weights = ("ultraLight", "thin", "light", "regular", "medium", "semibold", "bold", "heavy", "black")
            if weight not in weights or (kind == "boldSystem" and weight != "bold"):
                fail(font, f"unsupported system font weight {weight!r}")
            size = number(font, "pointSize")
            if size <= 0:
                fail(font, "font size must be positive")
            if size != 17 or weight != "regular":
                self.lines.append(f"{name}.font = .systemFont(ofSize: {size}, weight: .{weight})")
        nil = single(element, "nil")
        if nil is not None:
            expect(nil, "key")
            if nil.get("key") != "highlightedColor":
                fail(nil, "expected key='highlightedColor'")
        text = element.get("text")
        if text is not None:
            if any(char in text for char in "\r\n\u0085\u2028\u2029"):
                fail(element, "only single-line label text is supported")
            self.lines.append(f"{name}.text = {swift_string(text)}")

    def colors(self, element, name, label):
        seen = set()
        for color in element.findall("color"):
            expect(color, "key red green blue alpha colorSpace customColorSpace")
            key = color.get("key")
            if key in seen or (key != "backgroundColor" and not (label and key == "textColor")):
                fail(color, f"unsupported or repeated color {key!r} on {describe(element)}")
            if color.get("colorSpace") != "custom" or color.get("customColorSpace") != "sRGB":
                fail(color, "expected an explicit sRGB color")
            rgba = [number(color, component) for component in ("red", "green", "blue", "alpha")]
            if any(not 0 <= value <= 1 for value in rgba) or (key == "textColor" and rgba[3] != 1):
                fail(color, "expected sRGB components from 0 to 1 and opaque text colors")
            red, green, blue, alpha = rgba
            self.lines.append(f"{name}.{key} = UIColor(red: {red}, green: {green}, blue: {blue}, alpha: {alpha})")
            seen.add(key)

    def anchor(self, element, item, attribute):
        if item not in self.items:
            fail(element, f"unknown view or layout guide ID {item!r}")
        if attribute not in ANCHOR_AXES:
            fail(element, f"unsupported layout attribute {attribute!r}")
        return f"{self.items[item]}.{attribute}Anchor", ANCHOR_AXES[attribute]

    def constraint(self, element, owner):
        expect(element, "firstItem firstAttribute secondItem secondAttribute relation constant multiplier priority identifier")
        first, axis = self.anchor(element, element.get("firstItem", owner), element.get("firstAttribute"))
        relation = RELATIONS.get(element.get("relation", "equal"))
        if relation is None:
            fail(element, f"unsupported relation {element.get('relation')!r}")
        constant = number(element, "constant", 0)
        multiplier = number(element, "multiplier", 1)
        priority = number(element, "priority", 1000)
        if not 1 <= priority <= 1000:
            fail(element, "priority must be between 1 and 1000")

        if "secondItem" in element.attrib:
            second, second_axis = self.anchor(element, element.get("secondItem"), element.get("secondAttribute"))
            if axis != second_axis or multiplier <= 0 or (axis != "size" and multiplier != 1):
                fail(element, "expected matching anchor axes and a positive dimension multiplier")
            scale = f", multiplier: {multiplier}" if axis == "size" and multiplier != 1 else ""
            arguments = f"{relation}: {second}{scale}, constant: {constant}"
        else:
            if axis != "size" or "secondAttribute" in element.attrib or multiplier != 1:
                fail(element, "constant-only constraints require a width or height anchor")
            arguments = f"{relation}Constant: {constant}"

        self.lines.append("do {")
        self.lines.append(f"    let constraint = {first}.constraint({arguments})")
        identifier = element.get("identifier") or element.get("id") or describe(element)
        self.lines.append(f"    constraint.identifier = {swift_string(identifier)}")
        if priority != 1000:
            self.lines.append(f"    constraint.priority = UILayoutPriority({priority})")
        self.lines.extend(("    constraint.isActive = true", "}"))


def prepare(document):
    controller = initial_controller(document)
    scene = SwiftScene()
    root = scene.view(single(controller, "view", required=True))
    for constraint, owner in scene.constraints:
        scene.constraint(constraint, owner)
    scene.lines.extend(("let controller = UIViewController()", f"controller.view = {root}"))
    if "title" in controller.attrib:
        scene.lines.append(f"controller.title = {swift_string(controller.get('title'))}")
    construction = "\n".join(f"        {line}" for line in scene.lines)
    return f"""// Generated by prepare_storyboard.py.
import UIKit

@main
final class StoryboardApp: UIResponder, UIApplicationDelegate {{
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {{
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = StoryboardScene.self
        return configuration
    }}
}}

final class StoryboardScene: UIResponder, UIWindowSceneDelegate {{
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {{
        guard let windowScene = scene as? UIWindowScene else {{ return }}
{construction}
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = controller
        self.window = window
        window.makeKeyAndVisible()
    }}
}}
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("storyboard", type=Path)
    parser.add_argument("output", type=Path, help="path for the generated .swift file")
    args = parser.parse_args()
    try:
        if args.output.suffix != ".swift" or args.output.resolve() == args.storyboard.resolve():
            parser.exit(1, "Choose a separate .swift output path.\n")
        source = prepare(ET.parse(args.storyboard).getroot())
        args.output.parent.mkdir(parents=True, exist_ok=True)
    except (OSError, ET.ParseError, ValueError) as error:
        parser.exit(1, f"{args.storyboard}: {error}\n")
    try:
        with NamedTemporaryFile(mode="w", encoding="utf-8", dir=args.output.parent, delete=False) as draft:
            try:
                draft.write(source)
                draft.close()
                Path(draft.name).replace(args.output)
            finally:
                Path(draft.name).unlink(missing_ok=True)
    except OSError as error:
        parser.exit(1, f"{args.output}: {error}\n")


if __name__ == "__main__":
    main()
