#if os(WASI)
import Foundation
import SwiftOpenUI
import UIKit

public struct UIHostingConfiguration<Content: View, Background: View>: UIContentConfiguration {
    private let content: Content
    private let decoration: Background
    private var insets: EdgeInsets

    public init(@ViewBuilder content: () -> Content) where Background == EmptyView {
        self.init(content: content(), decoration: EmptyView(),
                  insets: EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
    }

    private init(content: Content, decoration: Background, insets: EdgeInsets) {
        self.content = content
        self.decoration = decoration
        self.insets = insets
    }

    public func background<Decoration: View>(@ViewBuilder content: () -> Decoration) -> UIHostingConfiguration<Content, Decoration> {
        .init(content: self.content, decoration: content(), insets: insets)
    }

    public func background(_ color: Color) -> UIHostingConfiguration<Content, Color> {
        .init(content: content, decoration: color, insets: insets)
    }

    public func margins(_ edges: Edge.Set = .all, _ length: CGFloat) -> Self {
        margins(edges, EdgeInsets(top: length, leading: length, bottom: length, trailing: length))
    }

    public func margins(_ edges: Edge.Set = .all, _ insets: EdgeInsets) -> Self {
        var result = self
        if edges.contains(.top) { result.insets.top = insets.top }
        if edges.contains(.leading) { result.insets.leading = insets.leading }
        if edges.contains(.bottom) { result.insets.bottom = insets.bottom }
        if edges.contains(.trailing) { result.insets.trailing = insets.trailing }
        return result
    }

    @MainActor
    public func makeContentView() -> any UIView & UIContentView {
        HostingConfigurationView(configuration: self)
    }

    public func updated(for state: any UIConfigurationState) -> Self { self }
}

@MainActor
private protocol HostingConfigurationContent {
    var root: AnyView { get }
}

extension UIHostingConfiguration: HostingConfigurationContent {
    fileprivate var root: AnyView {
        AnyView(
            VStack(spacing: 0) {
                Color.clear.frame(height: margin(insets.top))
                HStack(spacing: 0) {
                    Color.clear.frame(width: margin(insets.leading))
                    content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    Color.clear.frame(width: margin(insets.trailing))
                }
                Color.clear.frame(height: margin(insets.bottom))
            }
            .background { decoration }
        )
    }

    private func margin(_ length: CGFloat) -> CGFloat {
        length.isFinite ? max(0, length) : 0
    }
}

private final class HostingConfigurationView: UIView, UIContentView {
    private let host: UIHostingController<AnyView>
    var configuration: any UIContentConfiguration {
        didSet {
            if let hosting = configuration as? any HostingConfigurationContent {
                host.rootView = hosting.root
            }
        }
    }

    init(configuration: any UIContentConfiguration & HostingConfigurationContent) {
        self.configuration = configuration
        host = UIHostingController(rootView: configuration.root)
        super.init(frame: .zero)
        addSubview(host.view)
    }

    required convenience init() {
        self.init(configuration: UIHostingConfiguration { EmptyView() })
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize { host.sizeThatFits(in: size) }

    override func layoutSubviews() {
        super.layoutSubviews()
        host.view.frame = bounds
    }
}
#endif
