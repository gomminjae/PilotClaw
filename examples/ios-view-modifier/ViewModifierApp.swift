import SwiftUI

@MainActor
private final class RecordingClient {
    private var count = 0

    func record() -> Int {
        count += 1
        return count
    }
}

private struct RecordingModifier: ViewModifier {
    let client: RecordingClient
    let isOn: Bool
    @State private var recordedCount = 0

    func body(content: Content) -> some View {
        VStack {
            content
            Text("Recorded: \(recordedCount)")
        }
        .onChange(of: isOn) { _, _ in record() }
    }

    private func record() {
        recordedCount = client.record()
    }
}

private nonisolated func apply<Content: View, Modifier: ViewModifier>(
    _ modifier: Modifier, to content: Content
) -> ModifiedContent<Content, Modifier> {
    content.modifier(modifier)
}

private struct RecordingView: View {
    private let client = RecordingClient()
    @State private var isOn = false

    var body: some View {
        apply(RecordingModifier(client: client, isOn: isOn), to: Button(isOn ? "Turn off" : "Turn on") {
            isOn.toggle()
        })
    }
}

@main
struct ViewModifierApp: App {
    var body: some Scene {
        WindowGroup { RecordingView() }
    }
}
