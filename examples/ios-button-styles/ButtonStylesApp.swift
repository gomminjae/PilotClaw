import SwiftUI

@main
struct ButtonStylesApp: App {
    var body: some Scene {
        WindowGroup("Button Styles") {
            DocumentActions()
        }
    }
}

private struct DocumentActions: View {
    @State private var saves = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                saves += 1
            } label: {
                Text("Save changes")
                    .font(.headline)
                    .frame(width: 160, height: 48)
            }
            .accessibilityLabel("Save item")

            Button("Unavailable") { saves += 100 }
                .disabled(true)

            Button {
                saves = 0
            } label: {
                HStack(spacing: 5) {
                    Text("Reset")
                    Text("changes")
                }
                .font(.headline)
                .frame(width: 136, height: 48)
            }
            .buttonStyle(.bordered)

            Text("Saves: \(saves)")
        }
        .buttonStyle(.borderedProminent)
        .padding(20)
        .frame(width: 320, height: 420, alignment: .topLeading)
    }
}
