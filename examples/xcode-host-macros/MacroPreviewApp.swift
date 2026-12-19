import PreviewCaption
import SwiftUI

@main
struct MacroPreviewApp: App {
    var body: some Scene {
        WindowGroup {
            MacroCounter()
        }
    }
}

struct MacroCounter: View {
    @State private var count = 0

    var body: some View {
        VStack {
            Text(count == 0 ? startingCaption() : #previewCaption(count))
            Button("Advance macro count") { count += 1 }
        }
    }
}
