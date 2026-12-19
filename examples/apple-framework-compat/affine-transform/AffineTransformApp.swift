import SwiftUI

private func checkGeometry() -> (summary: String, passed: Bool) {
    var checks = 0
    var failures: [String] = []
    func check(_ name: String, _ matches: Bool) {
        checks += 1
        if matches {
            print("PASS \(name)")
        } else {
            failures.append(name)
        }
    }

    func components(_ transform: CGAffineTransform) -> [CGFloat] {
        [transform.a, transform.b, transform.c, transform.d, transform.tx, transform.ty]
    }

    func close(_ actual: CGFloat, _ expected: CGFloat) -> Bool {
        abs(actual - expected) <= 5 * CGFloat.ulpOfOne * max(1, abs(expected))
    }

    let shear = CGAffineTransform(a: 2, b: 3, c: 5, d: 7, tx: 11, ty: 13)
    let translation = CGAffineTransform(translationX: 17, y: 19)
    let scale = CGAffineTransform(scaleX: 2, y: 3)
    let rotation = CGAffineTransform(rotationAngle: .pi / 2)
    let point = CGPoint(x: 23, y: 29)
    let size = CGSize(width: 23, height: 29)

    check("default constructor", components(CGAffineTransform()) == [0, 0, 0, 0, 0, 0])
    check("component constructors", shear == CGAffineTransform(2, 3, 5, 7, 11, 13))
    var changed = shear
    changed.tx = 23
    check("mutable value semantics", changed.tx == 23 && shear.tx == 11)
    check("identity", CGAffineTransform.identity.isIdentity && !CGAffineTransform().isIdentity
        && CGAffineTransform.identity == CGAffineTransform(scaleX: 1, y: 1))
    check("translation constructor", components(translation) == [1, 0, 0, 1, 17, 19])
    check("scale constructor", components(scale) == [2, 0, 0, 3, 0, 0])
    check("rotation constructor", close(rotation.a, 0) && close(rotation.b, 1)
        && close(rotation.c, -1) && close(rotation.d, 0) && rotation.tx == 0 && rotation.ty == 0)

    check("point application", point.applying(shear) == CGPoint(x: 202, y: 285))
    check("size application", size.applying(shear) == CGSize(width: 191, height: 272))
    check("size keeps signed components", size.applying(.init(scaleX: -1, y: 2)) == CGSize(width: -23, height: 58))
    let cancellation = CGAffineTransform(a: 8193, b: 0, c: -8192, d: 1, tx: 0, ty: 0)
    check("point and size round after the sum", CGPoint(x: 8191, y: 8192).applying(cancellation).x == -1
        && CGSize(width: 8191, height: 8192).applying(cancellation).width == -1)
    check("concatenation applies the receiver first", components(shear.concatenating(translation)) == [2, 3, 5, 7, 28, 32]
        && point.applying(shear.concatenating(scale)) == point.applying(shear).applying(scale))
    check("translatedBy applies translation first", components(shear.translatedBy(x: 17, y: 19)) == [2, 3, 5, 7, 140, 197])
    check("scaledBy applies scaling first", components(shear.scaledBy(x: 2, y: 3)) == [4, 6, 15, 21, 11, 13])
    let rotated = shear.rotated(by: .pi / 2)
    check("rotated(by:) applies rotation first", close(rotated.a, 5) && close(rotated.b, 7)
        && close(rotated.c, -2) && close(rotated.d, -3) && rotated.tx == 11 && rotated.ty == 13)
    let mirrored = CGAffineTransform(translationX: 40, y: 0).rotated(by: .pi / 2)
        .translatedBy(x: 60, y: 0).scaledBy(x: -1, y: 1)
    let mirroredPoint = CGPoint(x: 10, y: 4).applying(mirrored)
    check("orientation-style composition", close(mirroredPoint.x, 36) && close(mirroredPoint.y, 50))

    check("inverse and round trip", components(shear.inverted()) == [-7, 3, 5, -2, 12, -7]
        && point.applying(shear).applying(shear.inverted()) == point)
    let singular = CGAffineTransform(a: 2, b: 3, c: 4, d: 6, tx: 7, ty: 9)
    check("singular inverse preserves the transform", singular.inverted() == singular)
    let smallScale = CGAffineTransform(scaleX: 1e-32, y: 1)
    check("small nonzero determinant is invertible", close(smallScale.inverted().a * smallScale.a, 1))
    let delta: CGFloat = 1 / 8192
    let nearlySingular = CGAffineTransform(a: 1 + delta, b: 1, c: 1, d: 1 - delta, tx: 0, ty: 0)
    check("determinant keeps the difference of the products", nearlySingular.inverted().b == 67_108_864)

    let negative = CGRect(x: 2, y: 3, width: -4, height: 6)
    check("identity standardizes negative dimensions", negative.applying(.identity).origin == CGPoint(x: -2, y: 3)
        && negative.applying(.identity).size == CGSize(width: 4, height: 6))
    check("sheared rectangle bounds", negative.applying(shear) == CGRect(x: 22, y: 28, width: 38, height: 54))
    let rect = CGRect(x: 1, y: 3, width: 4, height: 6)
    check("reflected rectangle bounds", rect.applying(.init(scaleX: -2, y: 3)) == CGRect(x: -10, y: 9, width: 8, height: 18))
    let line = CGRect(x: 1, y: 3, width: 0, height: 6).applying(rotation)
    check("zero-width rectangle rotates", close(line.minX, -9) && close(line.minY, 1)
        && close(line.width, 6) && close(line.height, 0))
    let collapse = CGAffineTransform(scaleX: 0, y: 0)
    check("zero scale collapses a finite rectangle", rect.applying(collapse) == .zero)
    check("null rectangle stays null", CGRect.null.applying(shear).isNull && CGRect.null.applying(collapse).isNull)
    check("infinite rectangle stays infinite", CGRect.infinite.applying(shear).isInfinite
        && CGRect.infinite.applying(collapse).isInfinite)

    if failures.isEmpty {
        return ("CoreGraphics affine geometry passed (\(checks) checks)", true)
    }
    return ("CoreGraphics affine geometry failed: \(failures.joined(separator: ", "))", false)
}

#if PILOTCLAW_AFFINE_NATIVE_CHECK
@main
struct AffineTransformApp {
    static func main() {
        let result = checkGeometry()
        print(result.summary)
        precondition(result.passed, result.summary)
    }
}
#else
@main
struct AffineTransformApp: App {
    var body: some Scene {
        WindowGroup { Text(checkGeometry().summary) }
    }
}
#endif
