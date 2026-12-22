#if os(WASI)
import Foundation

public protocol UIConfigurationState {
    var traitCollection: UITraitCollection { get set }
}

public struct UICellConfigurationState: UIConfigurationState {
    public var traitCollection: UITraitCollection
    public var isSelected = false
    public var isHighlighted = false

    public init(traitCollection: UITraitCollection) { self.traitCollection = traitCollection }
}

public protocol UIContentConfiguration {
    @MainActor func makeContentView() -> any UIView & UIContentView
    func updated(for state: any UIConfigurationState) -> Self
}

@MainActor
public protocol UIContentView: AnyObject {
    var configuration: any UIContentConfiguration { get set }
    func supports(_ configuration: any UIContentConfiguration) -> Bool
}

extension UIContentView {
    public func supports(_ configuration: any UIContentConfiguration) -> Bool {
        type(of: self.configuration) == type(of: configuration)
    }
}

public struct UIListContentConfiguration: UIContentConfiguration {
    public struct TextProperties {
        public var font: UIFont
        public var color: UIColor = .label

        fileprivate init(font: UIFont) { self.font = font }
    }

    public var text: String?
    public var secondaryText: String?
    public var image: UIImage?
    public var textProperties = TextProperties(font: .systemFont(ofSize: 17))
    public var secondaryTextProperties = TextProperties(font: .systemFont(ofSize: 13))
    public var directionalLayoutMargins = NSDirectionalEdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16)
    public var imageToTextPadding: CGFloat = 12
    public var textToSecondaryTextVerticalPadding: CGFloat = 2
    private var stacksText = false

    private init() {}

    public static func cell() -> Self { Self() }

    public static func subtitleCell() -> Self {
        var configuration = Self()
        configuration.stacksText = true
        return configuration
    }

    public static func valueCell() -> Self { Self() }

    @MainActor
    public func makeContentView() -> any UIView & UIContentView { UIListContentView(configuration: self) }

    public func updated(for state: any UIConfigurationState) -> Self { self }

    fileprivate var stacksSecondaryText: Bool { stacksText }
}

open class UIListContentView: UIView, UIContentView {
    private var listConfiguration: UIListContentConfiguration
    private let primary = UILabel()
    private let secondary = UILabel()
    private let image = UIImageView()

    open var configuration: any UIContentConfiguration {
        get { listConfiguration }
        set {
            guard let newValue = newValue as? UIListContentConfiguration else { return }
            listConfiguration = newValue
            configure()
        }
    }

    public init(configuration: UIListContentConfiguration) {
        listConfiguration = configuration
        super.init(frame: .zero)
        installViews()
    }

    public required convenience init() {
        self.init(configuration: .cell())
    }

    private func installViews() {
        image.contentMode = .scaleAspectFit
        addSubview(image)
        addSubview(primary)
        addSubview(secondary)
        configure()
    }

    private func configure() {
        primary.text = listConfiguration.text
        primary.font = listConfiguration.textProperties.font
        primary.textColor = listConfiguration.textProperties.color
        secondary.text = listConfiguration.secondaryText
        secondary.font = listConfiguration.secondaryTextProperties.font
        secondary.textColor = listConfiguration.secondaryTextProperties.color
        secondary.isHidden = listConfiguration.secondaryText?.isEmpty != false
        image.image = listConfiguration.image
        image.isHidden = image.image == nil
        setNeedsLayout()
    }

    open override func layoutSubviews() {
        super.layoutSubviews()
        var textFrame = listConfiguration.directionalLayoutMargins.inset(bounds)
        if let source = image.image, source.size.width > 0, source.size.height > 0 {
            let scale = min(1, textFrame.height / source.size.height, textFrame.width / source.size.width)
            let width = source.size.width * scale
            let height = source.size.height * scale
            image.frame = CGRect(x: textFrame.minX, y: textFrame.midY - height / 2, width: width, height: height)
            let consumed = min(textFrame.width, width + max(0, listConfiguration.imageToTextPadding))
            textFrame.origin.x += consumed
            textFrame.size.width -= consumed
        } else {
            image.frame = .zero
        }

        guard !secondary.isHidden else {
            primary.frame = textFrame
            secondary.frame = .zero
            return
        }

        if listConfiguration.stacksSecondaryText {
            let gap = max(0, listConfiguration.textToSecondaryTextVerticalPadding)
            let textHeight = min(textFrame.height, primary.font.pointSize + secondary.font.pointSize + 6 + gap)
            let primaryHeight = min(textHeight, primary.font.pointSize + 3)
            let top = textFrame.midY - textHeight / 2
            primary.frame = CGRect(x: textFrame.minX, y: top, width: textFrame.width, height: primaryHeight)
            secondary.frame = CGRect(x: textFrame.minX, y: top + primaryHeight + gap,
                                     width: textFrame.width, height: max(0, textHeight - primaryHeight - gap))
        } else {
            let width = textFrame.width
            let primaryWidth = width * 0.6
            primary.frame = CGRect(x: textFrame.minX, y: textFrame.minY, width: primaryWidth, height: textFrame.height)
            secondary.frame = CGRect(x: textFrame.minX + primaryWidth, y: textFrame.minY,
                                     width: width - primaryWidth, height: textFrame.height)
        }
    }

    var previewText: String? {
        let labels = [listConfiguration.text, listConfiguration.secondaryText].compactMap { $0 }.filter { !$0.isEmpty }
        return labels.isEmpty ? nil : labels.joined(separator: ", ")
    }

    func ownsLabel(_ label: UILabel) -> Bool { label === primary || label === secondary }
}

@MainActor
final class ConfiguredCellContent {
    private var view: (any UIView & UIContentView)?
    private var lastState: UICellConfigurationState?

    var previewText: String? { (view as? UIListContentView)?.previewText }

    func update(_ configuration: (any UIContentConfiguration)?, in container: UIView,
                state: UICellConfigurationState, force: Bool = true) {
        guard force || lastState?.traitCollection != state.traitCollection ||
                lastState?.isSelected != state.isSelected || lastState?.isHighlighted != state.isHighlighted else { return }
        lastState = state
        guard let configuration else {
            reset()
            return
        }
        let updated = configuration.updated(for: state)
        if let view, view.supports(updated) {
            view.configuration = updated
        } else {
            view?.removeFromSuperview()
            let content = updated.makeContentView()
            container.addSubview(content)
            view = content
        }
        layout(in: container)
    }

    func layout(in container: UIView) { view?.frame = container.bounds }

    func reset() {
        view?.removeFromSuperview()
        view = nil
        lastState = nil
    }
}
#endif
