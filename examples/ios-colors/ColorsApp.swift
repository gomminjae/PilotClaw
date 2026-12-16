import SwiftUI

@main
struct ColorsApp: App {
    var body: some Scene {
        WindowGroup("SwiftUI colors") { ColorPreview() }
    }
}

struct ColorPreview: View {
    @State private var active = false
    @State private var name = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Text("Foreground")
                    .foregroundColor(.red)
                    .padding(12)
                    .background(Color.blue.opacity(0.5))
                TextField("Name", text: $name)
                Button {
                    active.toggle()
                } label: {
                    Text(active ? "Active" : "Change color")
                        .foregroundColor(active ? .yellow : .white)
                }
            }
            .foregroundColor(.pink)
            .padding(12)
        }
        .background(Color(red: 0.12, green: 0.04, blue: 0.25))
    }
}
