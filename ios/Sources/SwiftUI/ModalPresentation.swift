#if os(WASI)
import SwiftOpenUI

enum ModalKind {
    case sheet, fullScreenCover, alert, confirmationDialog, popover, menu
}

@MainActor
protocol PreviewModal {
    var presentingContent: any View { get }
    var onDismiss: (() -> Void)? { get }
    var modalKind: ModalKind { get }
    var overlay: PreviewOverlayStyle? { get }
    @MainActor func presentation() -> ModalPresentation?
}

extension PreviewModal {
    var overlay: PreviewOverlayStyle? { nil }
}

struct ModalPresentation {
    let key: AnyHashable
    let content: () -> any View
    let dismiss: () -> Void

    init?(isPresented: Binding<Bool>, content: @escaping () -> any View) {
        guard isPresented.wrappedValue else { return nil }
        key = AnyHashable(true)
        self.content = content
        dismiss = { isPresented.wrappedValue = false }
    }

    init?<Item: Identifiable>(item: Binding<Item?>, content: @escaping (Item) -> any View) {
        guard let value = item.wrappedValue else { return nil }
        let id = value.id
        key = AnyHashable(id)
        self.content = { content(value) }
        dismiss = {
            guard item.wrappedValue?.id == id else { return }
            item.wrappedValue = nil
        }
    }
}

extension SheetModifierView: PreviewModal {
    var presentingContent: any View { content }
    var modalKind: ModalKind { .sheet }

    @MainActor func presentation() -> ModalPresentation? {
        ModalPresentation(isPresented: isPresented) { sheetContent }
    }
}

extension ItemSheetModifierView: PreviewModal {
    var presentingContent: any View { content }
    var modalKind: ModalKind { .sheet }

    @MainActor func presentation() -> ModalPresentation? {
        ModalPresentation(item: item) { sheetContent($0) }
    }
}

struct PreviewPresentationView<Anchor: View>: View, PreviewModal {
    let anchor: Anchor
    var onDismiss: (() -> Void)? = nil
    let modalKind: ModalKind
    var overlay: PreviewOverlayStyle? = nil
    let resolve: () -> ModalPresentation?

    var presentingContent: any View { anchor }
    @MainActor func presentation() -> ModalPresentation? { resolve() }
    var body: Never { fatalError("PreviewPresentationView is a primitive view") }
}

extension View {
    public func fullScreenCover<Content: View>(
        isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        PreviewPresentationView(anchor: self, onDismiss: onDismiss, modalKind: .fullScreenCover) {
            ModalPresentation(isPresented: isPresented) { content() }
        }
    }

    public func fullScreenCover<Item: Identifiable, Content: View>(
        item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        PreviewPresentationView(anchor: self, onDismiss: onDismiss, modalKind: .fullScreenCover) {
            ModalPresentation(item: item) { content($0) }
        }
    }
}

private struct IsPresentedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    public internal(set) var isPresented: Bool {
        get { self[IsPresentedKey.self] }
        set { self[IsPresentedKey.self] = newValue }
    }
}
#endif
