#if os(WASI)
import Foundation

open class UITableViewHeaderFooterView: UIView {
    public let reuseIdentifier: String?
    public let contentView = UIView()
    private let title = UILabel()
    private let configuredContent = ConfiguredCellContent()

    open var textLabel: UILabel? { title }
    open var detailTextLabel: UILabel? { nil }
    open var contentConfiguration: (any UIContentConfiguration)? {
        didSet { updateContentConfiguration() }
    }
    open var backgroundView: UIView? {
        didSet {
            guard backgroundView !== oldValue else { return }
            oldValue?.removeFromSuperview()
            if let backgroundView {
                addSubview(backgroundView)
                addSubview(contentView)
            }
        }
    }

    public required init(reuseIdentifier: String?) {
        self.reuseIdentifier = reuseIdentifier
        super.init(frame: .zero)
        configure()
    }

    public required init() {
        reuseIdentifier = nil
        super.init()
        configure()
    }

    open func defaultContentConfiguration() -> UIListContentConfiguration {
        var content = UIListContentConfiguration.cell()
        content.textProperties.font = .systemFont(ofSize: 15, weight: .semibold)
        content.textProperties.numberOfLines = 0
        return content
    }

    open func prepareForReuse() {}

    open override func sizeThatFits(_ size: CGSize) -> CGSize {
        if let height = configuredContent.fittedHeight(width: size.width) {
            return CGSize(width: size.width, height: height)
        }
        let fitted = contentView.systemLayoutSizeFitting(
            CGSize(width: size.width, height: 0), withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
        if fitted.height > 0 { return fitted }
        if title.text?.isEmpty == false {
            let text = title.sizeThatFits(CGSize(width: max(0, size.width - 32), height: .infinity))
            return CGSize(width: size.width, height: text.height + 12)
        }
        return super.sizeThatFits(size)
    }

    open override func layoutSubviews() {
        super.layoutSubviews()
        backgroundView?.frame = bounds
        contentView.frame = bounds
        title.frame = bounds.insetBy(dx: 16, dy: 0)
        updateContentConfiguration(force: false)
        configuredContent.layout(in: contentView)
        var constraints = AutoLayout()
        try? constraints.apply(to: contentView)
    }

    private func configure() {
        backgroundColor = .systemBackground
        title.numberOfLines = 0
        addSubview(contentView)
        contentView.addSubview(title)
    }

    private func updateContentConfiguration(force: Bool = true) {
        title.isHidden = contentConfiguration != nil
        configuredContent.update(contentConfiguration, in: contentView,
                                 state: UICellConfigurationState(traitCollection: .current), force: force)
    }
}
#endif
