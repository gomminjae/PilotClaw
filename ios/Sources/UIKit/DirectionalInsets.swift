#if os(WASI)
import Foundation

public struct NSDirectionalEdgeInsets: Equatable, Sendable {
    public var top: CGFloat
    public var leading: CGFloat
    public var bottom: CGFloat
    public var trailing: CGFloat

    public init(top: CGFloat, leading: CGFloat, bottom: CGFloat, trailing: CGFloat) {
        self.top = top
        self.leading = leading
        self.bottom = bottom
        self.trailing = trailing
    }

    public static let zero = Self(top: 0, leading: 0, bottom: 0, trailing: 0)

    func inset(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX + leading, y: rect.minY + top,
               width: max(0, rect.width - leading - trailing), height: max(0, rect.height - top - bottom))
    }
}
#endif
