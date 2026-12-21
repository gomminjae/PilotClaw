#if os(WASI)
import Foundation
import SwiftOpenUI

public enum PopoverAttachmentAnchor {
    public struct Rect: Sendable {
        public static let bounds = Rect()
    }

    case rect(Rect)
    case point(UnitPoint)
}

struct PreviewOverlayStyle {
    var title: String
    var attachment: PopoverAttachmentAnchor? = nil
    var arrowEdge: Edge? = nil

    func position(panel: CGRect, in host: CGRect, attachedTo source: CGRect, direction: LayoutDirection) -> CGPoint {
        var target = source
        if case .point(let unit) = attachment {
            let x = direction == .rightToLeft ? 1 - unit.x : unit.x
            target = CGRect(x: source.minX + source.width * x, y: source.minY + source.height * unit.y,
                            width: 0, height: 0)
        }
        let gap = 8.0
        let below = target.maxY + gap
        let above = target.minY - panel.height - gap
        let right = target.maxX + gap
        let left = target.minX - panel.width - gap
        var x = target.midX - panel.width / 2
        var y = target.midY - panel.height / 2
        switch arrowEdge {
        case .leading, .trailing:
            let openRight = (arrowEdge == .leading) == (direction == .leftToRight)
            if openRight {
                x = right + panel.width <= host.maxX - gap || left < host.minX + gap ? right : left
            } else {
                x = left >= host.minX + gap || right + panel.width > host.maxX - gap ? left : right
            }
        case .bottom:
            y = above >= host.minY + gap || below + panel.height > host.maxY - gap ? above : below
        default:
            y = below + panel.height <= host.maxY - gap || above < host.minY + gap ? below : above
        }
        return CGPoint(
            x: max(host.minX + gap, min(x, host.maxX - gap - panel.width)) - host.minX,
            y: max(host.minY + gap, min(y, host.maxY - gap - panel.height)) - host.minY
        )
    }
}

struct PreviewDialogContent: View {
    let title: Text?
    let message: any View
    let actions: any View

    var body: Never { fatalError("PreviewDialogContent is a primitive view") }
}

extension View {
    public func alert<Actions: View>(
        _ title: some StringProtocol, isPresented: Binding<Bool>, @ViewBuilder actions: @escaping () -> Actions
    ) -> some View {
        alert(Text(String(title)), isPresented: isPresented, actions: actions)
    }

    public func alert<Actions: View, Message: View>(
        _ title: some StringProtocol, isPresented: Binding<Bool>,
        @ViewBuilder actions: @escaping () -> Actions, @ViewBuilder message: @escaping () -> Message
    ) -> some View {
        alert(Text(String(title)), isPresented: isPresented, actions: actions, message: message)
    }

    public func alert<Actions: View>(
        _ title: Text, isPresented: Binding<Bool>, @ViewBuilder actions: @escaping () -> Actions
    ) -> some View {
        alert(title, isPresented: isPresented, actions: actions, message: { EmptyView() })
    }

    public func alert<Actions: View, Message: View>(
        _ title: Text, isPresented: Binding<Bool>,
        @ViewBuilder actions: @escaping () -> Actions, @ViewBuilder message: @escaping () -> Message
    ) -> some View {
        dialog(.alert, title: title, isPresented: isPresented, titleVisibility: .visible, actions: actions, message: message)
    }

    public func alert<Data, Actions: View>(
        _ title: some StringProtocol, isPresented: Binding<Bool>, presenting data: Data?,
        @ViewBuilder actions: @escaping (Data) -> Actions
    ) -> some View {
        alert(Text(String(title)), isPresented: isPresented, presenting: data, actions: actions)
    }

    public func alert<Data, Actions: View>(
        _ title: Text, isPresented: Binding<Bool>, presenting data: Data?,
        @ViewBuilder actions: @escaping (Data) -> Actions
    ) -> some View {
        alert(title, isPresented: isPresented, presenting: data, actions: actions, message: { _ in EmptyView() })
    }

    public func alert<Data, Actions: View, Message: View>(
        _ title: some StringProtocol, isPresented: Binding<Bool>, presenting data: Data?,
        @ViewBuilder actions: @escaping (Data) -> Actions, @ViewBuilder message: @escaping (Data) -> Message
    ) -> some View {
        alert(Text(String(title)), isPresented: isPresented, presenting: data, actions: actions, message: message)
    }

    public func alert<Data, Actions: View, Message: View>(
        _ title: Text, isPresented: Binding<Bool>, presenting data: Data?,
        @ViewBuilder actions: @escaping (Data) -> Actions, @ViewBuilder message: @escaping (Data) -> Message
    ) -> some View {
        dialog(.alert, title: title, isPresented: isPresented, titleVisibility: .visible, presenting: data,
               actions: actions, message: message)
    }

    public func confirmationDialog<Actions: View>(
        _ title: some StringProtocol, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic,
        @ViewBuilder actions: @escaping () -> Actions
    ) -> some View {
        confirmationDialog(Text(String(title)), isPresented: isPresented, titleVisibility: titleVisibility, actions: actions)
    }

    public func confirmationDialog<Actions: View, Message: View>(
        _ title: some StringProtocol, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic,
        @ViewBuilder actions: @escaping () -> Actions, @ViewBuilder message: @escaping () -> Message
    ) -> some View {
        confirmationDialog(Text(String(title)), isPresented: isPresented, titleVisibility: titleVisibility,
                           actions: actions, message: message)
    }

    public func confirmationDialog<Actions: View>(
        _ title: Text, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic,
        @ViewBuilder actions: @escaping () -> Actions
    ) -> some View {
        confirmationDialog(title, isPresented: isPresented, titleVisibility: titleVisibility,
                           actions: actions, message: { EmptyView() })
    }

    public func confirmationDialog<Actions: View, Message: View>(
        _ title: Text, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic,
        @ViewBuilder actions: @escaping () -> Actions, @ViewBuilder message: @escaping () -> Message
    ) -> some View {
        dialog(.confirmationDialog, title: title, isPresented: isPresented, titleVisibility: titleVisibility,
               actions: actions, message: message)
    }

    public func confirmationDialog<Data, Actions: View>(
        _ title: some StringProtocol, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic,
        presenting data: Data?, @ViewBuilder actions: @escaping (Data) -> Actions
    ) -> some View {
        confirmationDialog(Text(String(title)), isPresented: isPresented, titleVisibility: titleVisibility,
                           presenting: data, actions: actions)
    }

    public func confirmationDialog<Data, Actions: View>(
        _ title: Text, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic,
        presenting data: Data?, @ViewBuilder actions: @escaping (Data) -> Actions
    ) -> some View {
        confirmationDialog(title, isPresented: isPresented, titleVisibility: titleVisibility,
                           presenting: data, actions: actions, message: { _ in EmptyView() })
    }

    public func confirmationDialog<Data, Actions: View, Message: View>(
        _ title: some StringProtocol, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic,
        presenting data: Data?, @ViewBuilder actions: @escaping (Data) -> Actions,
        @ViewBuilder message: @escaping (Data) -> Message
    ) -> some View {
        confirmationDialog(Text(String(title)), isPresented: isPresented, titleVisibility: titleVisibility,
                           presenting: data, actions: actions, message: message)
    }

    public func confirmationDialog<Data, Actions: View, Message: View>(
        _ title: Text, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic,
        presenting data: Data?, @ViewBuilder actions: @escaping (Data) -> Actions,
        @ViewBuilder message: @escaping (Data) -> Message
    ) -> some View {
        dialog(.confirmationDialog, title: title, isPresented: isPresented, titleVisibility: titleVisibility,
               presenting: data, actions: actions, message: message)
    }

    public func popover<Content: View>(
        isPresented: Binding<Bool>, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
        arrowEdge: Edge? = nil, @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        PreviewPresentationView(anchor: self, modalKind: .popover,
                                overlay: PreviewOverlayStyle(title: "Popover", attachment: attachmentAnchor, arrowEdge: arrowEdge)) {
            ModalPresentation(isPresented: isPresented) { content() }
        }
    }

    public func popover<Item: Identifiable, Content: View>(
        item: Binding<Item?>, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
        arrowEdge: Edge? = nil, @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        PreviewPresentationView(anchor: self, modalKind: .popover,
                                overlay: PreviewOverlayStyle(title: "Popover", attachment: attachmentAnchor, arrowEdge: arrowEdge)) {
            ModalPresentation(item: item) { content($0) }
        }
    }

    public func contextMenu<Actions: View>(@ViewBuilder menuItems: @escaping () -> Actions) -> some View {
        PreviewMenuTrigger(label: self, title: "Context actions", isContextMenu: true, actions: menuItems)
    }

    private func dialog(
        _ kind: ModalKind, title: Text, isPresented: Binding<Bool>, titleVisibility: Visibility,
        actions: @escaping () -> any View, message: @escaping () -> any View
    ) -> some View {
        dialog(kind, title: title, isPresented: isPresented, titleVisibility: titleVisibility, presenting: (),
               actions: { _ in actions() }, message: { _ in message() })
    }

    private func dialog<Data>(
        _ kind: ModalKind, title: Text, isPresented: Binding<Bool>, titleVisibility: Visibility, presenting data: Data?,
        actions: @escaping (Data) -> any View, message: @escaping (Data) -> any View
    ) -> some View {
        PreviewPresentationView(anchor: self, modalKind: kind, overlay: PreviewOverlayStyle(title: title.content)) {
            guard let data else { return nil }
            return ModalPresentation(isPresented: isPresented) {
                PreviewDialogContent(title: titleVisibility == .hidden ? nil : title,
                                     message: message(data), actions: actions(data))
            }
        }
    }
}

@MainActor
protocol PreviewMenu {
    var previewTrigger: PreviewMenuTrigger { get }
}

extension Menu: PreviewMenu {
    var previewTrigger: PreviewMenuTrigger {
        PreviewMenuTrigger(label: label, title: (label as? Text)?.content ?? (label as? SwiftOpenUI.Label)?.title ?? "Menu",
                           isContextMenu: false, actions: { content })
    }
}

struct PreviewMenuTrigger: View {
    let label: any View
    let title: String
    let isContextMenu: Bool
    let actions: () -> any View
    @State private var isOpen = false

    init(label: any View, title: String, isContextMenu: Bool, actions: @escaping () -> any View) {
        self.label = label
        self.title = title
        self.isContextMenu = isContextMenu
        self.actions = actions
    }

    var presented: Binding<Bool> { $isOpen }
    var body: Never { fatalError("PreviewMenuTrigger is a primitive view") }
}

extension Button where Label == SwiftOpenUI.Label {
    public init(_ title: some StringProtocol, systemImage: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.init(role: role, action: action) { SwiftOpenUI.Label(String(title), systemImage: systemImage) }
    }
}

extension Menu where Label == SwiftOpenUI.Label {
    public init(_ title: some StringProtocol, systemImage: String, @ViewBuilder content: () -> Content) {
        self.init(content: content) { SwiftOpenUI.Label(String(title), systemImage: systemImage) }
    }
}
#endif
