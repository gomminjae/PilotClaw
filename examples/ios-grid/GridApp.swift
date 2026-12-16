import SwiftUI

@main
struct GridApp: App {
    var body: some Scene {
        WindowGroup("Collection Grid") { CollectionGrid() }
    }
}

private struct CollectionGrid: View {
    @State private var selected: Int?
    private let columns = [
        GridItem(.fixed(62), spacing: 10),
        GridItem(.adaptive(minimum: 120), spacing: 12),
    ]
    private let rowGap: CGFloat = 14.5

    var body: some View {
        VStack(spacing: 0) {
            Text(selected.map { "Selected card \($0)" } ?? "Choose a card")
                .font(.headline)
                .frame(minWidth: 0, maxWidth: .infinity)
                .frame(height: 48)
                .background(Color(red: 0.14, green: 0.18, blue: 0.3))

            ScrollView {
                LazyVGrid(columns: columns, spacing: rowGap) {
                    ForEach(1...24, id: \.self) { item in
                        Button {
                            selected = item
                        } label: {
                            VStack(spacing: 4) {
                                Image("tile")
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 36, height: 26)
                                Text("Card \(item)")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .frame(minWidth: 0, maxWidth: .infinity)
                            .frame(height: 72)
                            .background(selected == item
                                ? Color(red: 0.31, green: 0.2, blue: 0.45)
                                : Color(red: 0.09, green: 0.36, blue: 0.42))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
            }
        }
    }
}
