#if os(WASI)
import PilotClawRuntime
import SwiftOpenUI

extension EnvironmentValues {
    public var accessibilityReduceMotion: Bool { PreviewPreferences.reduceMotion }
}

public struct AccessibilityTraits: OptionSet, Sendable {
    public let rawValue: UInt16

    public init(rawValue: UInt16) { self.rawValue = rawValue }

    // Keep these bits in sync with AccessibilityTraits in the layout engine.
    public static let isButton = Self(rawValue: 1 << 0)
    public static let isHeader = Self(rawValue: 1 << 1)
    public static let isSelected = Self(rawValue: 1 << 2)
    public static let isLink = Self(rawValue: 1 << 3)
    public static let isSearchField = Self(rawValue: 1 << 4)
    public static let isImage = Self(rawValue: 1 << 5)
    public static let isStaticText = Self(rawValue: 1 << 6)
    public static let updatesFrequently = Self(rawValue: 1 << 7)
    public static let isToggle = Self(rawValue: 1 << 8)
}

public struct AccessibilityChildBehavior: Hashable, Sendable {
    fileprivate let behavior: AccessibilityGrouping

    public static let combine = Self(behavior: .combine)
    public static let contain = Self(behavior: .contain)
    public static let ignore = Self(behavior: .ignore)
}

extension View {
    public func accessibilityHidden(_ hidden: Bool) -> some View {
        AccessibilityHiddenView(content: self, hidden: hidden)
    }

    @available(*, deprecated, renamed: "accessibilityHidden(_:)")
    public func accessibility(hidden: Bool) -> some View {
        accessibilityHidden(hidden)
    }

    nonisolated public func accessibilityAddTraits(_ traits: AccessibilityTraits) -> some View {
        AccessibilityModifiedView(content: self, modifier: .traits(adding: traits.rawValue, removing: 0))
    }

    nonisolated public func accessibilityRemoveTraits(_ traits: AccessibilityTraits) -> some View {
        AccessibilityModifiedView(content: self, modifier: .traits(adding: 0, removing: traits.rawValue))
    }

    nonisolated public func accessibilityElement(children: AccessibilityChildBehavior = .ignore) -> some View {
        AccessibilityModifiedView(content: self, modifier: .children(behavior: children.behavior))
    }
}

@MainActor
protocol PreviewAccessibilityModifier {
    var accessibilityContent: any View { get }
    var accessibilityModifier: AccessibilityModifier { get }
}

extension AccessibilityLabelView: PreviewAccessibilityModifier {
    var accessibilityContent: any View { content }
    var accessibilityModifier: AccessibilityModifier { .label(value: label) }
}

extension AccessibilityIdentifierView: PreviewAccessibilityModifier {
    var accessibilityContent: any View { content }
    var accessibilityModifier: AccessibilityModifier { .identifier(value: identifier) }
}

private nonisolated struct AccessibilityModifiedView<Content: View>: View, PreviewAccessibilityModifier {
    let content: Content
    let modifier: AccessibilityModifier

    var accessibilityContent: any View { content }
    var accessibilityModifier: AccessibilityModifier { modifier }
    var body: Never { fatalError("AccessibilityModifiedView is a primitive view") }
}

@MainActor
protocol PreviewAccessibilityHidden {
    var accessibilityContent: any View { get }
    var accessibilityIsHidden: Bool { get }
}

private struct AccessibilityHiddenView<Content: View>: View, PreviewAccessibilityHidden {
    let content: Content
    let hidden: Bool

    var accessibilityContent: any View { content }
    var accessibilityIsHidden: Bool { hidden }
    var body: Never { fatalError("AccessibilityHiddenView is a primitive view") }
}
#endif
