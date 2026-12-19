import SwiftUI

@main
struct PreviewMacroApp: App {
    var body: some Scene {
        WindowGroup { Counter(label: "App counter") }
    }
}

private struct Counter: View {
    let label: String
    @State private var count = 0

    var body: some View {
        Button("\(label): \(count)") { count += 1 }
    }
}

#Preview("Named counter") {
    Counter(label: "Preview counter")
    Text("Preview caption")
}

#Preview {
    Counter(label: "Unnamed counter")
}
