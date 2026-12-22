#if os(WASI)
import Foundation
import PilotClawLayoutABI
import PilotClawRuntime

@MainActor
struct AutoLayout {
    private var views: [UIView] = []
    private var items: [Item] = []
    private var indices: [ObjectIdentifier: Int] = [:]

    mutating func apply(to root: UIView) throws {
        try collect(root, parent: nil, depth: 0)
        let constraints = try collectConstraints()
        guard !constraints.isEmpty else { return }
        let frames = try resolve(constraints)

        for (index, view) in views.enumerated() where !items[index].fixed {
            let origin = view.superview?.bounds.origin ?? .zero
            let i = index * 4
            view.frame = CGRect(x: frames[i] + origin.x, y: frames[i + 1] + origin.y,
                                width: frames[i + 2], height: frames[i + 3])
        }
    }

    mutating func fittingSize(of root: UIView, target: CGSize, horizontal: UILayoutPriority,
                              vertical: UILayoutPriority) throws -> CGSize {
        try collect(root, parent: nil, depth: 0)
        var constraints = try collectConstraints()
        for (attribute, length, priority) in [(LayoutAttribute.width, target.width, horizontal),
                                                (.height, target.height, vertical)] where length.isFinite {
            constraints.append(Constraint(first: Anchor(item: 0, attribute: attribute), second: nil,
                                          relation: .equal, priority: Double(priority.rawValue),
                                          multiplier: 1, constant: max(0, length), identifier: nil))
        }
        let frames = try resolve(constraints, fitting: true)
        return CGSize(width: frames[2], height: frames[3])
    }

    private func collectConstraints() throws -> [Constraint] {
        try views.flatMap { view in
            let arrangement = (view as? UIStackView)?.arrangementConstraints() ?? []
            return try (view.constraints + arrangement).map { try encode($0) }
        }
    }

    private mutating func resolve(_ constraints: [Constraint], fitting: Bool = false) throws -> [Double] {
        let frames = try solve(constraints, fitting: fitting)
        var measured = false
        for (index, view) in views.enumerated() where !items[index].fixed {
            guard let label = view as? UILabel, label.numberOfLines != 1, frames[index * 4 + 2] > 0 else { continue }
            let height = label.sizeThatFits(CGSize(width: frames[index * 4 + 2], height: .infinity)).height
            guard height > 0 else { continue }
            items[index].intrinsic?.measuredHeight = height
            measured = true
        }
        return measured ? try solve(constraints, fitting: fitting) : frames
    }

    private func solve(_ constraints: [Constraint], fitting: Bool) throws -> [Double] {
        let data = try JSONEncoder().encode(Input(items: items, constraints: constraints, fitting: fitting))
        var frames = [Double](repeating: 0, count: items.count * 4)
        var message = [UInt8](repeating: 0, count: 2048)
        let status = data.withUnsafeBytes { source in
            frames.withUnsafeMutableBufferPointer { output in
                message.withUnsafeMutableBufferPointer { error in
                    pilotclaw_layout_solve(
                        source.bindMemory(to: UInt8.self).baseAddress, source.count,
                        output.baseAddress, output.count, error.baseAddress, error.count
                    )
                }
            }
        }
        guard status == 0 else {
            let reason = String(decoding: message.prefix { $0 != 0 }, as: UTF8.self)
            throw PreviewFailure(reason.isEmpty ? "UIKit Auto Layout failed." : reason)
        }

        return frames
    }

    private mutating func collect(_ view: UIView, parent: Int?, depth: Int) throws {
        guard depth < 64 else { throw PreviewFailure("UIKit view hierarchy exceeds 64 levels.") }
        let index = views.count
        let offset = view.superview?.bounds.origin ?? .zero
        let frame = view.frame
        let arranged = (view.superview as? UIStackView)?.arrangedSubviews.contains { $0 === view } ?? false
        let fixed = parent == nil || (view.translatesAutoresizingMaskIntoConstraints && !arranged)
        views.append(view)
        indices[ObjectIdentifier(view)] = index
        items.append(Item(
            parent: parent, frame: [frame.origin.x - offset.x, frame.origin.y - offset.y, frame.width, frame.height],
            fixed: fixed, intrinsic: fixed ? nil : intrinsicSize(of: view)
        ))
        for subview in view.subviews {
            try collect(subview, parent: index, depth: depth + 1)
        }
    }

    private func encode(_ constraint: NSLayoutConstraint) throws -> Constraint {
        func anchor(_ item: AnchorItem) throws -> Anchor {
            guard let view = item.view, let index = indices[ObjectIdentifier(view)] else {
                throw PreviewFailure("An active Auto Layout constraint references a view outside the window.")
            }
            return Anchor(item: index, attribute: item.attribute)
        }
        return try Constraint(
            first: anchor(constraint.first), second: constraint.second.map(anchor),
            relation: constraint.relation, priority: Double(constraint.priority.rawValue),
            multiplier: constraint.multiplier, constant: constraint.constant, identifier: constraint.identifier
        )
    }

    private func intrinsicSize(of view: UIView) -> Intrinsic? {
        let size: (label: String, padding: Double, minimumWidth: Double, height: Double)
        switch view {
        case let label as UILabel: size = (label.text ?? "", 0, 1, 30)
        case let button as UIButton: size = (button.currentTitle ?? "", 24, 44, 44)
        case let field as UITextField: size = (field.placeholder ?? "", 24, 44, 44)
        case is UISwitch: size = ("", 0, 51, 32)
        case is UISlider: size = ("", 0, 0, 34)
        case let imageView as UIImageView:
            guard let imageSize = imageView.previewIntrinsicSize else { return nil }
            size = ("", 0, imageSize.width, imageSize.height)
        default: return nil
        }
        return Intrinsic(
            label: size.label, padding: size.padding, minimumWidth: size.minimumWidth, height: size.height,
            font: (view as? UILabel)?.previewFont, hugging: view.layoutHugging.map { Double($0.rawValue) },
            compression: view.layoutCompression.map { Double($0.rawValue) }
        )
    }
}

private struct Input: Encodable {
    let items: [Item]
    let constraints: [Constraint]
    let fitting: Bool
}

private struct Item: Encodable {
    let parent: Int?
    let frame: [Double]
    let fixed: Bool
    var intrinsic: Intrinsic?
}

private struct Intrinsic: Encodable {
    let label: String
    let padding: Double
    let minimumWidth: Double
    let height: Double
    let font: FontSpec?
    var measuredHeight: Double? = nil
    let hugging: [Double]
    let compression: [Double]
}

private struct Anchor: Encodable {
    let item: Int
    let attribute: LayoutAttribute
}

private struct Constraint: Encodable {
    let first: Anchor
    let second: Anchor?
    let relation: NSLayoutConstraint.Relation
    let priority: Double
    let multiplier: Double
    let constant: Double
    let identifier: String?
}
#endif
