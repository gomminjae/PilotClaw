import SwiftUI

@main
struct AccessibilityGroupingApp: App {
    var body: some Scene {
        WindowGroup("Accessibility grouping") { GroupingScreen() }
    }
}

@MainActor
private struct GroupingScreen {
    @State private var hits = 0
    @State private var expanded = false

    nonisolated init() {}

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Headline").accessibilityLabel("Spoken headline")
                Text("Summary")
                Text("Decorative detail").accessibilityHidden(true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("combined_summary")

            HStack {
                Text("Row title")
                Text("Row metadata")
            }
            .frame(width: expanded ? 260 : 220, height: 48)
            .background(Color.gray)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Old row label")
            .accessibilityIdentifier("old_row_identifier")
            .accessibilityLabel("Article row")
            .accessibilityIdentifier("article_row")

            HStack {
                Text("Combined tools")
                Button("Combined action") { hits += 1 }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("combined_tools")

            VStack {
                Text("Container title").accessibilityIdentifier("container_title")
                HStack {
                    Button("Contained action") { hits += 10 }
                    Button("Unavailable action") { hits += 1000 }.disabled(true)
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Contained actions")
            }
            .frame(width: 260, height: 72)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Contained section")
            .accessibilityIdentifier("contained_section")

            HStack {
                Text("Ignored detail").accessibilityLabel("Ignored child label")
                Button("Ignored action") { hits += 100 }
            }
            .accessibilityElement()
            .accessibilityLabel("Replacement group")
            .accessibilityIdentifier("replacement_group")

            Text("Underlying text")
                .accessibilityLabel("Earlier label")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("New label")
                .accessibilityIdentifier("replacement_text")

            Button("Resize row") { expanded.toggle() }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("resize_row")
            Text("Hits: \(hits)")
        }
        .frame(width: 300)
    }
}

#if os(WASI)
extension GroupingScreen: @preconcurrency View {}
#else
extension GroupingScreen: View {}
#endif
