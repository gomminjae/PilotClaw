import SwiftUI

@main
struct LoggerApp: App {
    var body: some Scene {
        WindowGroup {
            LoggerScreen()
        }
    }
}

private struct LoggerScreen: View {
    @State private var count = 0

    var body: some View {
        VStack {
            Text("Log runs: \(count)")
            Button("Write logs") {
                writeNamedLogs()
                writeDefaultLogs()
                count += 1
            }
        }
    }
}
