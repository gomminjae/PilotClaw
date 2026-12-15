#if os(WASI)
import Foundation

open class UIStackView: UIView {
    public enum Alignment: Int, Sendable { case fill }
    public enum Distribution: Int, Sendable { case fill }

    open var axis: NSLayoutConstraint.Axis = .horizontal {
        didSet { if axis != oldValue { setNeedsLayout() } }
    }
    open var spacing: CGFloat = 0 {
        didSet { if spacing != oldValue { setNeedsLayout() } }
    }
    open var alignment: Alignment = .fill
    open var distribution: Distribution = .fill
    public private(set) var arrangedSubviews: [UIView] = []

    public convenience init(arrangedSubviews: [UIView]) {
        self.init(frame: .zero)
        for view in arrangedSubviews { addArrangedSubview(view) }
    }

    public func addArrangedSubview(_ view: UIView) {
        guard !arrangedSubviews.contains(where: { $0 === view }) else { return }
        if view.superview !== self { addSubview(view) }
        guard view.superview === self else { return }
        arrangedSubviews.append(view)
        setNeedsLayout()
    }

    public func removeArrangedSubview(_ view: UIView) {
        guard let index = arrangedSubviews.firstIndex(where: { $0 === view }) else { return }
        arrangedSubviews.remove(at: index)
        setNeedsLayout()
    }

    func arrangementConstraints() -> [NSLayoutConstraint] {
        guard let first = arrangedSubviews.first, let last = arrangedSubviews.last else { return [] }
        let neighbors = zip(arrangedSubviews, arrangedSubviews.dropFirst())

        // Closing the chain fills the main axis while the solver balances intrinsic sizing priorities.
        switch (axis, alignment, distribution) {
        case (.horizontal, .fill, .fill):
            return [
                first.leadingAnchor.constraint(equalTo: leadingAnchor),
                last.trailingAnchor.constraint(equalTo: trailingAnchor),
            ] + neighbors.map { previous, next in
                next.leadingAnchor.constraint(equalTo: previous.trailingAnchor, constant: spacing)
            } + arrangedSubviews.flatMap { view in
                [view.topAnchor.constraint(equalTo: topAnchor), view.bottomAnchor.constraint(equalTo: bottomAnchor)]
            }
        case (.vertical, .fill, .fill):
            return [
                first.topAnchor.constraint(equalTo: topAnchor),
                last.bottomAnchor.constraint(equalTo: bottomAnchor),
            ] + neighbors.map { previous, next in
                next.topAnchor.constraint(equalTo: previous.bottomAnchor, constant: spacing)
            } + arrangedSubviews.flatMap { view in
                [view.leadingAnchor.constraint(equalTo: leadingAnchor), view.trailingAnchor.constraint(equalTo: trailingAnchor)]
            }
        }
    }
}
#endif
