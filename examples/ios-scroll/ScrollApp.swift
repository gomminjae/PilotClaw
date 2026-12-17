import SwiftUI

@main
struct ScrollApp: App {
    var body: some Scene {
        WindowGroup("Nested scroll preview") { FeedScreen() }
    }
}

private struct FeedScreen: View {
    @State private var selection = "Select a card"

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Text(selection).frame(height: 42)
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Color.clear.frame(height: 166)
                        Carousel(title: "Featured") { selection = "Selected \($0)" }
                        Carousel(title: "Recent") { selection = "Selected \($0)" }
                        NavigationLink("Open details", value: 1)
                        Color.clear.frame(height: 330)
                    }
                    .padding(.horizontal, 12)
                }
            }
            .navigationDestination(for: Int.self) { _ in
                DetailScreen()
            }
        }
    }
}

private struct Carousel: View {
    let title: String
    let select: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(1...8, id: \.self) { index in
                        let name = "\(title) \(index)"
                        Button { select(name) } label: {
                            Text(name)
                                .frame(width: 108, height: 48)
                                .contentShape(Rectangle())
                        }
                    }
                }
            }
            .frame(height: 52)
        }
    }
}

private struct DetailScreen: View {
    @State private var selected = false

    var body: some View {
        VStack {
            Text(selected ? "Found the corner" : "Collection details")
            ScrollView([.horizontal, .vertical]) {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(width: 700, height: 520)
                    HStack(spacing: 0) {
                        Color.clear.frame(width: 520, height: 52)
                        Button("Far corner") { selected = true }
                            .frame(width: 140, height: 52)
                            .contentShape(Rectangle())
                    }
                }
            }
        }
    }
}
