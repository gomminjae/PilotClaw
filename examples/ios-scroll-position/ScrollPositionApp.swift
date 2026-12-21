import SwiftUI

@main
struct ScrollPositionApp: App {
    var body: some Scene {
        WindowGroup("Programmatic scrolling") {
            VStack(spacing: 12) {
                ReaderExample()
                BindingExample()
            }
        }
    }
}

private struct ReaderExample: View {
    @State private var rows = Array(1...16)
    @State private var selection: Int?

    var body: some View {
        ScrollViewReader { proxy in
            VStack(spacing: 4) {
                Button("Move and center reader row") {
                    rows = [101, 102, 103, 1, 2, 12] + rows.filter { (3...16).contains($0) && $0 != 12 }
                    proxy.scrollTo("row-12", anchor: .center)
                }
                HStack {
                    Button("Reveal first ID") { proxy.scrollTo(1) }
                    Button("Missing ID") { proxy.scrollTo("missing") }
                }
                Text(selection.map { "Selected reader row \($0)" } ?? "Select a reader row")
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(rows, id: \.self) { row in
                            Button {
                                selection = row
                            } label: {
                                Text("Reader row \(row)")
                                    .frame(width: 240, height: 32)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id("row-\(row)")
                        }
                    }
                }
                .frame(width: 240, height: 96)
            }
        }
    }
}

private struct BindingExample: View {
    @State private var cards = Array(1...14)
    @State private var position: Int? = 4
    @State private var targetsEnabled = true

    var body: some View {
        VStack(spacing: 4) {
            Text("Bound ID \(position ?? -1)")
            HStack {
                Button("Add and select card") {
                    cards = Array(1...9) + [40] + Array(10...14)
                    position = 40
                }
                Button("Move selected card") {
                    cards = [1, 2, 3, 40] + Array(4...14)
                }
            }
            Button(targetsEnabled ? "Disable targets" : "Enable targets") {
                targetsEnabled.toggle()
                if !targetsEnabled { position = 10 }
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(cards, id: \.self) { card in
                        Button {
                            position = card
                        } label: {
                            Text("Card \(card)")
                                .frame(width: 64, height: 40)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .scrollTargetLayout(isEnabled: targetsEnabled)
            }
            .scrollPosition(id: $position, anchor: .leading)
            .frame(width: 240, height: 40)
        }
    }
}
