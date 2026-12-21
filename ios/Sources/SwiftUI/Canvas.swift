#if os(WASI)
import Foundation
import CoreGraphics
import PilotClawRuntime
import SwiftOpenUI

public struct FillStyle {
    let isEOFilled: Bool

    public init(eoFill: Bool = false, antialiased: Bool = true) {
        isEOFilled = eoFill
    }
}

public struct GraphicsContext {
    fileprivate final class Drawing {
        var commands: [CanvasCommand] = []
    }

    public struct Shading {
        fileprivate let fill: Color

        public static func color(_ color: Color) -> Self { Self(fill: color) }
    }

    fileprivate let drawing: Drawing
    public var environment: EnvironmentValues
    public var opacity: Double = 1
    public var transform: CGAffineTransform = .identity

    public mutating func concatenate(_ matrix: CGAffineTransform) {
        transform = matrix.concatenating(transform)
    }

    public mutating func translateBy(x: CGFloat, y: CGFloat) {
        concatenate(CGAffineTransform(translationX: x, y: y))
    }

    public mutating func scaleBy(x: CGFloat, y: CGFloat) {
        concatenate(CGAffineTransform(scaleX: x, y: y))
    }

    public mutating func rotate(by angle: Angle) {
        concatenate(CGAffineTransform(rotationAngle: angle.degrees * .pi / 180))
    }

    public func fill(_ path: Path, with shading: Shading, style: FillStyle = FillStyle()) {
        draw(path, with: shading, stroke: nil, evenOdd: style.isEOFilled)
    }

    public func stroke(_ path: Path, with shading: Shading, lineWidth: CGFloat = 1) {
        stroke(path, with: shading, style: StrokeStyle(lineWidth: lineWidth))
    }

    public func stroke(_ path: Path, with shading: Shading, style: StrokeStyle) {
        guard style.lineWidth.isFinite, style.lineWidth > 0 else { return }
        let dash = style.dash.allSatisfy { $0.isFinite && $0 >= 0 } && style.dash.contains { $0 > 0 }
            ? style.dash.map(Double.init) : []
        let stroke = StrokeSpec(width: Double(style.lineWidth), inset: false,
                                cap: String(describing: style.lineCap), join: String(describing: style.lineJoin),
                                dash: dash, phase: style.dashPhase.isFinite ? Double(style.dashPhase) : 0)
        draw(path, with: shading, stroke: stroke, evenOdd: false)
    }

    private func draw(_ path: Path, with shading: Shading, stroke: StrokeSpec?, evenOdd: Bool) {
        let matrix = [transform.a, transform.b, transform.c, transform.d, transform.tx, transform.ty].map(Double.init)
        guard !path.isEmpty, matrix.allSatisfy(\.isFinite), opacity.isFinite, opacity > 0 else { return }
        var rgba = shading.fill.previewRGBA
        rgba[3] = UInt8((Double(rgba[3]) * min(opacity, 1)).rounded())
        let elements = path.elements.map(\.canvasElement)
        drawing.commands.append(CanvasCommand(path: elements, rgba: rgba, transform: matrix,
                                              stroke: stroke, evenOdd: evenOdd))
    }
}

public struct Canvas<Symbols: View>: View {
    private let renderer: @MainActor (inout GraphicsContext, CGSize) -> Void

    public init(renderer: @escaping @MainActor (inout GraphicsContext, CGSize) -> Void) where Symbols == EmptyView {
        self.renderer = renderer
    }

    public var body: some View {
        GeometryReader { proxy in
            CanvasDrawing(size: proxy.size, renderer: renderer)
        }
    }
}

struct CanvasDrawing: View {
    let size: CGSize
    let renderer: @MainActor (inout GraphicsContext, CGSize) -> Void

    var body: Never { fatalError("CanvasDrawing is a primitive view") }

    @MainActor
    func commands() -> [CanvasCommand] {
        let drawing = GraphicsContext.Drawing()
        var context = GraphicsContext(drawing: drawing, environment: getCurrentEnvironment())
        renderer(&context, size)
        return drawing.commands
    }
}

private extension PathElement {
    var canvasElement: CanvasPathElement {
        switch self {
        case .moveTo(let point):
            .move(x: Double(point.x), y: Double(point.y))
        case .lineTo(let point):
            .line(x: Double(point.x), y: Double(point.y))
        case .curve(let end, let control1, let control2):
            .curve(x: Double(end.x), y: Double(end.y), cx1: Double(control1.x), cy1: Double(control1.y),
                   cx2: Double(control2.x), cy2: Double(control2.y))
        case .ellipse(let center, let radiusX, let radiusY):
            .ellipse(x: Double(center.x), y: Double(center.y), radiusX: Double(radiusX), radiusY: Double(radiusY))
        case .arc(let center, let radius, let start, let end, let clockwise):
            .arc(x: Double(center.x), y: Double(center.y), radius: Double(radius),
                 start: Double(start), end: Double(end), clockwise: clockwise)
        case .closeSubpath:
            .close
        }
    }
}
#endif
