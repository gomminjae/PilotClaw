#if os(WASI)
import SwiftOpenUI

protocol PreviewFullScreenCover {
    var presentingContent: any View { get }
    var onDismiss: (() -> Void)? { get }
    @MainActor func presentation() -> FullScreenPresentation?
}

struct FullScreenPresentation {
    let key: AnyHashable
    let content: () -> any View
    let dismiss: () -> Void
}

private struct FullScreenCoverView<Anchor: View>: View, PreviewFullScreenCover {
    let anchor: Anchor
    let onDismiss: (() -> Void)?
    let resolve: () -> FullScreenPresentation?

    var presentingContent: any View { anchor }
    @MainActor func presentation() -> FullScreenPresentation? { resolve() }
    var body: Never { fatalError("FullScreenCoverView is a primitive view") }
}

extension View {
    public func fullScreenCover<Content: View>(
        isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        FullScreenCoverView(anchor: self, onDismiss: onDismiss) {
            guard isPresented.wrappedValue else { return nil }
            return FullScreenPresentation(key: AnyHashable(true), content: { content() }) {
                isPresented.wrappedValue = false
            }
        }
    }

    public func fullScreenCover<Item: Identifiable, Content: View>(
        item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        FullScreenCoverView(anchor: self, onDismiss: onDismiss) {
            guard let value = item.wrappedValue else { return nil }
            return FullScreenPresentation(key: AnyHashable(value.id), content: { content(value) }) {
                guard item.wrappedValue?.id == value.id else { return }
                item.wrappedValue = nil
            }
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
