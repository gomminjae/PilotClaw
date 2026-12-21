#if os(WASI)
import Foundation
import PilotClawRuntime
import SwiftOpenUI

@MainActor
protocol PreviewSurface {
    var surfaceContent: any View { get }
    var surfaceShape: any Shape { get }
    var surfaceStyle: SurfaceStyle? { get }
    var surfaceEdges: Edge.Set { get }
}

private enum SurfaceEffect {
    case material(Material)
    case glass(Glass)
}

private struct SurfaceView<Content: View, Form: Shape>: View, PreviewSurface {
    let content: Content
    let shape: Form
    let edges: Edge.Set
    let effect: SurfaceEffect

    var body: Never { fatalError("SurfaceView is a primitive view.") }
    var surfaceContent: any View { content }
    var surfaceShape: any Shape { shape }
    var surfaceStyle: SurfaceStyle? {
        let dark = getCurrentEnvironment().colorScheme == .dark
        switch effect {
        case .material(let material): return material.previewStyle(dark: dark)
        case .glass(let glass): return glass.previewStyle(dark: dark)
        }
    }
    var surfaceEdges: Edge.Set { edges }
}

extension Material {
    fileprivate func previewStyle(dark: Bool) -> SurfaceStyle {
        let alpha: UInt8
        switch kind {
        case .ultraThin: alpha = 68
        case .thin: alpha = 105
        case .regular: alpha = 151
        case .thick: alpha = 190
        case .ultraThick: alpha = 224
        case .bar: alpha = 176
        }
        return .material(rgba: dark ? [28, 31, 38, alpha] : [248, 250, 255, alpha])
    }
}

extension View {
    public func background(_ material: Material, ignoresSafeAreaEdges edges: Edge.Set = .all) -> some View {
        SurfaceView(content: self, shape: Rectangle(), edges: edges, effect: .material(material))
    }

    public func background<S: Shape>(_ material: Material, in shape: S, fillStyle: FillStyle = FillStyle()) -> some View {
        SurfaceView(content: self, shape: shape, edges: [], effect: .material(material))
    }

    public func glassEffect(_ glass: Glass = .regular, in shape: some Shape = Capsule()) -> some View {
        SurfaceView(content: self, shape: shape, edges: [], effect: .glass(glass))
    }

    public func glassEffectID(_ id: (some Hashable & Sendable)?, in namespace: Namespace.ID) -> some View { self }

    public func glassEffectUnion(id: (some Hashable & Sendable)?, namespace: Namespace.ID) -> some View { self }

    public func glassEffectTransition(_ transition: GlassEffectTransition) -> some View { self }
}

public struct Glass: Equatable, Sendable {
    private enum Kind { case regular, clear, identity }
    private let kind: Kind
    private var tintRGBA: [UInt8]?
    private var isInteractive = false

    public static let regular = Glass(kind: .regular)
    public static let clear = Glass(kind: .clear)
    public static let identity = Glass(kind: .identity)

    public func tint(_ color: Color?) -> Glass {
        var glass = self
        glass.tintRGBA = color?.previewRGBA
        return glass
    }

    public func interactive(_ isEnabled: Bool = true) -> Glass {
        var glass = self
        glass.isInteractive = isEnabled
        return glass
    }

    fileprivate func previewStyle(dark: Bool) -> SurfaceStyle? {
        guard kind != .identity else { return nil }
        return .glass(dark: dark, clear: kind == .clear, tint: tintRGBA)
    }
}

public enum GlassEffectTransition: Sendable {
    case matchedGeometry, materialize, identity
}

public struct GlassEffectContainer<Content: View>: View {
    private let content: Content

    public init(spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: Content { content }
}

@propertyWrapper
public struct Namespace: AnyStateStorageProvider {
    public struct ID: Hashable, Sendable {
        fileprivate let value = UUID()
    }

    private let state = State(wrappedValue: ID())

    public init() {}
    public var wrappedValue: ID { state.wrappedValue }
    public var anyStorage: any AnyStateStorage { state.anyStorage }
}

extension Shape where Self == Capsule {
    public static var capsule: Self { Self() }
    public static func capsule(style: RoundedCornerStyle) -> Self { Self(style: style) }
}

extension Shape where Self == Circle {
    public static var circle: Self { Self() }
}

extension Shape where Self == Rectangle {
    public static var rect: Self { Self() }
}
#endif
