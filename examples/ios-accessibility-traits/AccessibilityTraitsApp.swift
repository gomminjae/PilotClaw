import SwiftUI
import UIKit

@main
struct AccessibilityTraitsApp: App {
    var body: some Scene {
        WindowGroup("Accessibility traits") { TraitsScreen() }
    }
}

@MainActor
private struct TraitsScreen {
    @State private var revision = 0
    @State private var query = ""
    @State private var alerts = false

    nonisolated init() {}

    var body: some View {
        VStack(spacing: 8) {
            Text("Activity")
                .accessibilityAddTraits([.isHeader, .isSelected])
                .accessibilityRemoveTraits([.isHeader, .isSelected])
                .padding(4)
                .accessibilityAddTraits(.isHeader)

            LoadingIndicator()
                .frame(width: 50, height: 50)
                .accessibilityLabel("Loading \(revision)")
                .accessibilityIdentifier("loading_view")
                .accessibilityAddTraits(.updatesFrequently)
                .accessibilityRemoveTraits(revision < 2 ? [] : .updatesFrequently)

            Text("Artwork").accessibilityAddTraits(.isImage)

            Button("Advance") { revision += 1 }
                .accessibilityAddTraits([.isLink, .isSelected])
                .accessibilityRemoveTraits(removedTraits)
                .accessibilityLabel("Advance preview")

            Button("Unavailable") { revision += 10 }
                .disabled(true)
                .accessibilityAddTraits(.isLink)

            TextField("Search", text: $query)
                .accessibilityLabel("Find activity")
                .accessibilityAddTraits(.isSearchField)
                .accessibilityRemoveTraits(revision < 2 ? [] : .isSearchField)
            Text("Query: \(query)")

            Toggle("Alerts", isOn: $alerts)
                .accessibilityRemoveTraits(revision < 2 ? [] : .isToggle)
            Text(alerts ? "Alerts on" : "Alerts off")
        }
        .frame(width: 260)
    }

    private var removedTraits: AccessibilityTraits {
        switch revision {
        case 0: [.isButton]
        case 1: [.isLink]
        default: [.isLink, .isButton, .isSelected]
        }
    }
}

private struct LoadingIndicator: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = UIColor(red: 0.15, green: 0.35, blue: 0.8, alpha: 1)
        let accent = UIView(frame: CGRect(x: 15, y: 15, width: 20, height: 20))
        accent.backgroundColor = .white
        view.addSubview(accent)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

#if os(WASI)
extension TraitsScreen: @preconcurrency View {}
#else
extension TraitsScreen: View {}
#endif
