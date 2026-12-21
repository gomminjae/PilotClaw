import SwiftUI

@main
struct PreferenceStorageApp: App {
    var body: some Scene { WindowGroup { Preferences() } }
}

private struct Preferences: View {
    private enum Mode: String { case compact, detailed }

    @AppStorage("current") private var count = 0
    @AppStorage("mode") private var mode: Mode = .compact
    @SceneStorage("current") private var draft = ""
    @SceneStorage("note") private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Saved count: \(count)")
            Button("Increment count") { count += 1 }
            Text("Mode: \(mode.rawValue)")
            Button("Change mode") { mode = mode == .compact ? .detailed : .compact }
            TextField("Draft", text: $draft)
            Text(note ?? "No note")
            Button("Add note") { note = "A local note" }
            Button("Remove note") { note = nil }
        }
        .padding()
    }
}
