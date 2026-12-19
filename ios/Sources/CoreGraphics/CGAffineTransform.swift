#if os(WASI)
import Foundation
@_exported import struct Foundation.CGFloat
@_exported import struct Foundation.CGPoint
@_exported import struct Foundation.CGRect
@_exported import struct Foundation.CGSize

public struct CGAffineTransform: Hashable, Sendable {
    public var a: CGFloat
    public var b: CGFloat
    public var c: CGFloat
    public var d: CGFloat
    public var tx: CGFloat
    public var ty: CGFloat

    public init(a: CGFloat, b: CGFloat, c: CGFloat, d: CGFloat, tx: CGFloat, ty: CGFloat) {
        self.a = a
        self.b = b
        self.c = c
        self.d = d
        self.tx = tx
        self.ty = ty
    }

    public init(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat, _ tx: CGFloat, _ ty: CGFloat) {
        self.init(a: a, b: b, c: c, d: d, tx: tx, ty: ty)
    }

    public init() {
        self.init(a: 0, b: 0, c: 0, d: 0, tx: 0, ty: 0)
    }

    public init(translationX tx: CGFloat, y ty: CGFloat) {
        self.init(a: 1, b: 0, c: 0, d: 1, tx: tx, ty: ty)
    }

    public init(scaleX sx: CGFloat, y sy: CGFloat) {
        self.init(a: sx, b: 0, c: 0, d: sy, tx: 0, ty: 0)
    }

    public init(rotationAngle angle: CGFloat) {
        let cosine = CGFloat(cos(Double(angle)))
        let sine = CGFloat(sin(Double(angle)))
        self.init(a: cosine, b: sine, c: -sine, d: cosine, tx: 0, ty: 0)
    }

    public static let identity = Self(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0)

    public var isIdentity: Bool { self == .identity }

    // Applying the concatenation applies self first and other second.
    public func concatenating(_ other: Self) -> Self {
        let first = other.applyingLinear(x: Double(a), y: Double(b))
        let second = other.applyingLinear(x: Double(c), y: Double(d))
        let offset = CGPoint(x: tx, y: ty).applying(other)
        return Self(
            a: CGFloat(first.x), b: CGFloat(first.y), c: CGFloat(second.x), d: CGFloat(second.y),
            tx: offset.x, ty: offset.y
        )
    }

    // The convenience methods apply their new operation before self.
    public func translatedBy(x tx: CGFloat, y ty: CGFloat) -> Self {
        let offset = CGPoint(x: tx, y: ty).applying(self)
        return Self(a: a, b: b, c: c, d: d, tx: offset.x, ty: offset.y)
    }

    public func scaledBy(x sx: CGFloat, y sy: CGFloat) -> Self {
        Self(a: sx * a, b: sx * b, c: sy * c, d: sy * d, tx: tx, ty: ty)
    }

    public func rotated(by angle: CGFloat) -> Self {
        let cosine = cos(Double(angle))
        let sine = sin(Double(angle))
        let first = applyingLinear(x: cosine, y: sine)
        let second = applyingLinear(x: -sine, y: cosine)
        return Self(
            a: CGFloat(first.x), b: CGFloat(first.y), c: CGFloat(second.x), d: CGFloat(second.y),
            tx: tx, ty: ty
        )
    }

    public func inverted() -> Self {
        let a = Double(a), b = Double(b), c = Double(c), d = Double(d)
        let determinant = a * d - b * c
        guard determinant != 0 else { return self }
        let reciprocal = 1 / determinant
        let inverseA = d * reciprocal
        let inverseB = -b * reciprocal
        let inverseC = -c * reciprocal
        let inverseD = a * reciprocal
        return Self(
            a: CGFloat(inverseA), b: CGFloat(inverseB), c: CGFloat(inverseC), d: CGFloat(inverseD),
            tx: CGFloat(-(Double(tx) * inverseA + Double(ty) * inverseC)),
            ty: CGFloat(-(Double(tx) * inverseB + Double(ty) * inverseD))
        )
    }

    // The WASI SDK stores CGFloat as Float. Round once when returning geometry.
    fileprivate func applyingLinear(x: Double, y: Double) -> (x: Double, y: Double) {
        (Double(a) * x + Double(c) * y, Double(b) * x + Double(d) * y)
    }

    fileprivate func applyingPoint(x: Double, y: Double) -> (x: Double, y: Double) {
        let linear = applyingLinear(x: x, y: y)
        return (linear.x + Double(tx), linear.y + Double(ty))
    }
}

extension CGPoint {
    public func applying(_ transform: CGAffineTransform) -> CGPoint {
        let point = transform.applyingPoint(x: Double(x), y: Double(y))
        return CGPoint(x: CGFloat(point.x), y: CGFloat(point.y))
    }
}

extension CGSize {
    public func applying(_ transform: CGAffineTransform) -> CGSize {
        let size = transform.applyingLinear(x: Double(width), y: Double(height))
        return CGSize(width: CGFloat(size.x), height: CGFloat(size.y))
    }
}

extension CGRect {
    public func applying(_ transform: CGAffineTransform) -> CGRect {
        guard !isNull, !isInfinite else { return self }

        let x = Double(origin.x)
        let y = Double(origin.y)
        let oppositeX = x + Double(size.width)
        let oppositeY = y + Double(size.height)
        let first = transform.applyingPoint(x: x, y: y)
        let second = transform.applyingPoint(x: oppositeX, y: y)
        let third = transform.applyingPoint(x: x, y: oppositeY)
        let fourth = transform.applyingPoint(x: oppositeX, y: oppositeY)
        let left = min(first.x, second.x, third.x, fourth.x)
        let right = max(first.x, second.x, third.x, fourth.x)
        let top = min(first.y, second.y, third.y, fourth.y)
        let bottom = max(first.y, second.y, third.y, fourth.y)
        return CGRect(x: CGFloat(left), y: CGFloat(top), width: CGFloat(right - left), height: CGFloat(bottom - top))
    }
}
#endif
