#if os(WASI)
import Foundation
import PilotClawRuntime

public struct UICellAccessory {
    public enum DisplayedState: Hashable { case always, whenEditing, whenNotEditing }
    public enum LayoutDimension { case actual, standard, custom(CGFloat) }

    public struct DisclosureIndicatorOptions {
        public var isHidden: Bool
        public var reservedLayoutWidth: LayoutDimension
        public var tintColor: UIColor?

        public init(isHidden: Bool? = nil, reservedLayoutWidth: LayoutDimension? = nil, tintColor: UIColor? = nil) {
            self.isHidden = isHidden ?? false
            self.reservedLayoutWidth = reservedLayoutWidth ?? .actual
            self.tintColor = tintColor
        }
    }

    public struct CheckmarkOptions {
        public var isHidden: Bool
        public var reservedLayoutWidth: LayoutDimension
        public var tintColor: UIColor?

        public init(isHidden: Bool? = nil, reservedLayoutWidth: LayoutDimension? = nil, tintColor: UIColor? = nil) {
            self.isHidden = isHidden ?? false
            self.reservedLayoutWidth = reservedLayoutWidth ?? .actual
            self.tintColor = tintColor
        }
    }

    public struct ReorderOptions {
        public var isHidden: Bool
        public var reservedLayoutWidth: LayoutDimension
        public var tintColor: UIColor?
        public var showsVerticalSeparator: Bool

        public init(isHidden: Bool? = nil, reservedLayoutWidth: LayoutDimension? = nil, tintColor: UIColor? = nil,
                    showsVerticalSeparator: Bool? = nil) {
            self.isHidden = isHidden ?? false
            self.reservedLayoutWidth = reservedLayoutWidth ?? .actual
            self.tintColor = tintColor
            self.showsVerticalSeparator = showsVerticalSeparator ?? true
        }
    }

    public static func disclosureIndicator(displayed: DisplayedState = .always,
                                           options: DisclosureIndicatorOptions = DisclosureIndicatorOptions()) -> UICellAccessory {
        Self(kind: .disclosure, displayed: displayed, isHidden: options.isHidden,
             dimension: options.reservedLayoutWidth, tintColor: options.tintColor)
    }

    public static func checkmark(displayed: DisplayedState = .always,
                                 options: CheckmarkOptions = CheckmarkOptions()) -> UICellAccessory {
        Self(kind: .checkmark, displayed: displayed, isHidden: options.isHidden,
             dimension: options.reservedLayoutWidth, tintColor: options.tintColor)
    }

    public static func reorder(displayed: DisplayedState = .whenEditing,
                               options: ReorderOptions = ReorderOptions()) -> UICellAccessory {
        Self(kind: .reorder, displayed: displayed, isHidden: options.isHidden,
             dimension: options.reservedLayoutWidth, tintColor: options.tintColor,
             showsVerticalSeparator: options.showsVerticalSeparator)
    }

    fileprivate enum Kind {
        case disclosure, checkmark, reorder

        var width: CGFloat {
            switch self {
            case .disclosure: 10
            case .checkmark: 15
            case .reorder: 44
            }
        }

        var path: [CanvasPathElement] {
            switch self {
            case .disclosure: [.move(x: 2, y: 3), .line(x: 8, y: 9), .line(x: 2, y: 15)]
            case .checkmark: [.move(x: 2, y: 9), .line(x: 6, y: 13), .line(x: 13, y: 5)]
            case .reorder: []
            }
        }

        var defaultTint: UIColor { self == .disclosure ? Self.disclosureTint : Self.checkmarkTint }

        private static let disclosureTint = UIColor { traits in
            let gray: CGFloat = traits.userInterfaceStyle == .dark ? 0.55 : 0.64
            return UIColor(red: gray, green: gray, blue: gray, alpha: 1)
        }
        private static let checkmarkTint = UIColor { traits in
            UIColor(red: traits.userInterfaceStyle == .dark ? 0.04 : 0,
                    green: traits.userInterfaceStyle == .dark ? 0.52 : 0.48, blue: 1, alpha: 1)
        }
    }

    fileprivate let kind: Kind
    fileprivate let displayed: DisplayedState
    fileprivate let isHidden: Bool
    fileprivate let dimension: LayoutDimension
    fileprivate let tintColor: UIColor?
    fileprivate var showsVerticalSeparator = false

    fileprivate var width: CGFloat {
        switch dimension {
        case .actual: kind.width
        case .standard: 24
        case .custom(let width): width.isFinite ? max(0, width) : 0
        }
    }

    fileprivate var color: UIColor { tintColor ?? kind.defaultTint }

    fileprivate func isVisible(editing: Bool) -> Bool {
        !isHidden && width > 0 && (displayed == .always || displayed == (editing ? .whenEditing : .whenNotEditing))
    }
}

open class UICollectionViewListCell: UICollectionViewCell {
    public var accessories: [UICellAccessory] = [] {
        didSet { setNeedsLayout() }
    }

    private let accessoryView = AccessoryView()
    private let separator = UIView()
    private var reorderHandle: ListReorderHandle?
    private var editing = false
    private static let trailingPadding: CGFloat = 12
    private static let accessorySpacing: CGFloat = 6

    public required init(frame: CGRect) {
        super.init(frame: frame)
        accessoryView.isUserInteractionEnabled = false
        separator.isUserInteractionEnabled = false
        separator.isHidden = true
        separator.backgroundColor = .systemGray4
        addSubview(accessoryView)
        addSubview(separator)
    }

    open func defaultContentConfiguration() -> UIListContentConfiguration { .cell() }

    open override func prepareForReuse() {
        super.prepareForReuse()
        accessories = []
        applyListRow(nil, editing: false)
        reorderHandle?.isHidden = true
    }

    func applyListRow(_ row: CollectionListRow?, editing: Bool) {
        if self.editing != editing {
            self.editing = editing
            setNeedsLayout()
        }
        separator.isHidden = row?.showsSeparator != true
    }

    private var visibleAccessories: [UICellAccessory] {
        let visible = accessories.filter { $0.kind != .reorder && $0.isVisible(editing: editing) }
        let reorder = reorderHandle?.isHidden == false ? visibleReorder.map { [$0] } ?? [] : []
        return reorder + visible.filter { $0.kind == .disclosure } + visible.filter { $0.kind == .checkmark }
    }

    private var visibleReorder: UICellAccessory? {
        accessories.first { $0.kind == .reorder && $0.isVisible(editing: editing) }
    }

    var wantsPreviewReorderHandle: Bool { visibleReorder != nil }

    func resetPreviewReorderHandle() { reorderHandle?.reset() }

    func showPreviewReorderHandle(at path: IndexPath, enabled: Bool, itemCount: Int) {
        guard enabled, let accessory = visibleReorder else {
            if let reorderHandle, !reorderHandle.isHidden {
                reorderHandle.isHidden = true
                reorderHandle.reset()
                setNeedsLayout()
            }
            return
        }
        let handle: ListReorderHandle
        if let reorderHandle {
            handle = reorderHandle
        } else {
            handle = ListReorderHandle()
            reorderHandle = handle
            handle.onDrag = { [weak self] phase, point in
                guard let self else { return }
                (superview as? UICollectionView)?.handlePreviewMove(self, phase: phase, point: point)
            }
            handle.onStep = { [weak self] step in
                guard let self else { return }
                (superview as? UICollectionView)?.stepPreviewMove(self, by: step)
            }
            addSubview(handle)
        }
        if handle.isHidden {
            handle.isHidden = false
            setNeedsLayout()
        }
        handle.name = previewItemLabel(at: path)
        handle.canMoveEarlier = path.item > 0
        handle.canMoveLater = path.item + 1 < itemCount
        handle.tint = accessory.tintColor
        handle.showsSeparator = accessory.showsVerticalSeparator && accessories.contains {
            $0.kind != .reorder && $0.isVisible(editing: editing)
        }
    }

    override func contentWidth(for width: CGFloat) -> CGFloat {
        let accessories = visibleAccessories
        guard !accessories.isEmpty else { return width }
        let reserved = accessories.reduce(Self.trailingPadding) { $0 + $1.width + Self.accessorySpacing }
        return max(0, width - min(width, reserved))
    }

    open override func layoutSubviews() {
        super.layoutSubviews()
        accessoryView.frame = CGRect(x: contentView.frame.maxX, y: bounds.minY,
                                     width: max(0, bounds.maxX - contentView.frame.maxX), height: bounds.height)
        accessoryView.accessories = visibleAccessories
        if let reorderHandle, !reorderHandle.isHidden, let reorder = visibleReorder {
            let right = max(contentView.frame.maxX, bounds.maxX - Self.trailingPadding)
            let width = min(reorder.width, right - contentView.frame.maxX)
            reorderHandle.frame = CGRect(x: right - width, y: bounds.minY, width: width, height: bounds.height)
        }
        let pixel = 1 / max(1, UIScreen.main.scale)
        let inset = (contentConfiguration as? UIListContentConfiguration)?.directionalLayoutMargins.leading ?? 16
        separator.frame = CGRect(x: bounds.minX + inset, y: bounds.maxY - pixel,
                                 width: max(0, bounds.width - inset), height: pixel)
    }

    private final class AccessoryView: UIView, PreviewEmbeddedView {
        private let id = Preview.allocateViewID()
        var accessories: [UICellAccessory] = []

        func previewContent(size: CGSize, enabled: Bool) throws -> (Element, [UInt32: Control]) {
            var trailing = max(0, size.width - UICollectionViewListCell.trailingPadding)
            var commands: [CanvasCommand] = []
            for accessory in accessories {
                let width = min(trailing, accessory.width)
                if accessory.kind == .reorder {
                    trailing = max(0, trailing - width - UICollectionViewListCell.accessorySpacing)
                    continue
                }
                let scale = min(1, width / accessory.kind.width, size.height / 18)
                guard scale > 0 else { break }
                let x = trailing - (width + accessory.kind.width * scale) / 2
                let y = (size.height - 18 * scale) / 2
                commands.append(CanvasCommand(path: accessory.kind.path, rgba: accessory.color.rgba,
                    transform: [scale, 0, 0, scale, x, y],
                    stroke: StrokeSpec(width: 2, inset: false, cap: "round", join: "round", dash: [], phase: 0),
                    evenOdd: false))
                trailing = max(0, trailing - width - UICollectionViewListCell.accessorySpacing)
            }
            return (.canvas(id: id, width: size.width, height: size.height, commands: commands), [:])
        }
    }
}
#endif
