import SwiftUI

// This separate target has its own entry point, even though it shares a source folder.
@main
struct PreviewApp: App {
    var body: some Scene {
        WindowGroup {
            Text("Other Xcode target")
        }
    }
}
