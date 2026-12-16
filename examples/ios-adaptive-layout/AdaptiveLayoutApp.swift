import SwiftUI

@main
struct AdaptiveLayoutApp: App {
    var body: some Scene {
        WindowGroup("Adaptive layout") { AdaptivePreview() }
    }
}

private struct AdaptivePreview: View {
    @Environment(\.horizontalSizeClass) private var viewportSizeClass
    @State private var layoutOverride: UserInterfaceSizeClass?

    var body: some View {
        let sizeClass = layoutOverride ?? viewportSizeClass
        VStack(spacing: 24) {
            AdaptiveActions()
                .environment(\.horizontalSizeClass, sizeClass)
            Button("Change arrangement") {
                layoutOverride = sizeClass == .compact ? .regular : .compact
            }
        }
    }
}

private struct AdaptiveActions: View {
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let layout = sizeClass == .compact
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 7.5))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: 7.5))
        layout {
            Counter()
            Button {} label: {
                Text("Other action")
                    .frame(width: 112, height: 52)
                    .background(Color.blue)
            }
            .buttonStyle(.plain)
        }
    }
}

private struct Counter: View {
    @State private var count = 0

    var body: some View {
        Button {
            count += 1
        } label: {
            Text("Count: \(count)")
                .frame(width: 96, height: 44)
                .background(Color.blue)
        }
        .buttonStyle(.plain)
    }
}
