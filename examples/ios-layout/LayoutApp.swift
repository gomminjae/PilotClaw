import SwiftUI

@main
struct LayoutApp: App {
    var body: some Scene {
        WindowGroup("SwiftUI frame layout") { LayoutPreview() }
    }
}

struct LayoutPreview: View {
    @State private var submitted = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            HStack(alignment: .bottom, spacing: 6) {
                Button {} label: {
                    Text("Back")
                        .frame(width: 72, height: 44)
                        .contentShape(Rectangle())
                }
                Spacer(minLength: 12)
                Button {
                    submitted.toggle()
                } label: {
                    Text(submitted ? "Saved" : "Save")
                        .frame(width: 104, height: 56)
                        .contentShape(Rectangle())
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity)

            Button {} label: {
                Text("Options")
                    .frame(width: 90, height: 40)
                    .contentShape(Rectangle())
            }
            .frame(minWidth: 140, maxWidth: 200, alignment: .trailing)
        }
        .padding(12)
    }
}
