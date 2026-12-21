#if os(WASI)
package enum CanvasPathElement: Encodable {
    case move(x: Double, y: Double)
    case line(x: Double, y: Double)
    case curve(x: Double, y: Double, cx1: Double, cy1: Double, cx2: Double, cy2: Double)
    case ellipse(x: Double, y: Double, radiusX: Double, radiusY: Double)
    case arc(x: Double, y: Double, radius: Double, start: Double, end: Double, clockwise: Bool)
    case close
}

package struct CanvasCommand: Encodable {
    let path: [CanvasPathElement]
    let rgba: [UInt8]
    let transform: [Double]
    let stroke: StrokeSpec?
    let evenOdd: Bool

    package init(path: [CanvasPathElement], rgba: [UInt8], transform: [Double], stroke: StrokeSpec?, evenOdd: Bool) {
        self.path = path
        self.rgba = rgba
        self.transform = transform
        self.stroke = stroke
        self.evenOdd = evenOdd
    }
}
#endif
