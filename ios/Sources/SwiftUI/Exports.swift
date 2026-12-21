@_exported import SwiftOpenUI

#if os(WASI)
import Combine
@_exported import typealias Combine.Published
@_exported import struct CoreGraphics.CGAffineTransform
@_exported import func CoreGraphics.CGPointMake
@_exported import func CoreGraphics.CGRectMake
@_exported import func CoreGraphics.CGSizeMake
@_exported import Foundation
@_exported import UIKit

// Resolve the protocol exposed by SwiftUI to the same conformance used by StateObject.
public typealias ObservableObject = Combine.ObservableObject

extension PickerStyle {
    public static var menu: Self { .automatic }
}

@_exported import class Foundation.NotificationCenter
@_exported import struct Foundation.Notification

extension RoundedRectangle {
    nonisolated public init(cornerRadius: Double) {
        self.init(cornerRadius: cornerRadius, style: .continuous)
    }
}

extension Shape where Self == RoundedRectangle {
    public static func rect(cornerRadius: Double, style: RoundedCornerStyle = .continuous) -> Self {
        Self(cornerRadius: cornerRadius, style: style)
    }
}

extension View {
    public func background<S: Shape>(_ color: Color, in shape: S) -> BackgroundView<Self, FilledShape<S>> {
        background(shape.fill(color))
    }

    public func border(_ color: Color, width: Double) -> OverlayView<Self, StrokedShape<Rectangle>> {
        overlay(Rectangle().strokeBorder(color, lineWidth: width))
    }
}

extension View {
    public func offset(_ size: CGSize) -> OffsetView<Self> {
        offset(x: Double(size.width), y: Double(size.height))
    }
}
#endif

#if os(WASI)
import class Foundation.Bundle
import PilotClawRuntime

extension EnvironmentValues {
    public var displayScale: CGFloat { CGFloat(PreviewPreferences.displayScale) }
}

extension Color {
    public init(_ name: String, bundle: Bundle? = nil) {
        self.init(uiColor: UIColor(named: name, in: bundle, compatibleWith: nil) ?? .clear)
    }

    public init(uiColor: UIColor) {
        let rgba = uiColor.rgbaComponents
        self.init(red: Double(rgba.x) / 255, green: Double(rgba.y) / 255,
                  blue: Double(rgba.z) / 255, opacity: Double(rgba.w) / 255)
    }
}

extension Image {
    public init(_ name: String) {
        self.init(resource: name)
    }

    public init(_ name: String, bundle: Bundle?) {
        self.init(filePath: PreviewAssets.imageReference(named: name, in: bundle))
    }

    public init(_ name: String, bundle: Bundle? = nil, label: Text) {
        let path = PreviewAssets.imageReference(named: name, in: bundle)
        self.init(filePath: path, accessibility: .labeled(label))
    }

    public init(decorative name: String, bundle: Bundle? = nil) {
        let path = PreviewAssets.imageReference(named: name, in: bundle)
        self.init(filePath: path, accessibility: .decorative)
    }

    public init(uiImage: UIImage) {
        self.init(filePath: uiImage.previewPath)
    }
}
#endif

extension WindowGroup {
    public init(@ViewBuilder content: () -> Content) {
        self.init("", content: content)
    }
}

extension ForEach {
    public init<Items: RandomAccessCollection>(
        _ items: Items, id: KeyPath<Data, ID>, @ViewBuilder content: @escaping (Data) -> Content
    ) where Items.Element == Data {
        self.init(Array(items), id: id, content: content)
    }
}
