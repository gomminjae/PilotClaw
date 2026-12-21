import SwiftUI

@main
struct TimelineApp: App {
    var body: some Scene {
        WindowGroup { Timelines() }
    }
}

private struct Timelines: View {
    @State private var start = Date()
    @State private var paused = false

    var body: some View {
        VStack(spacing: 12) {
            TimelineView(.periodic(from: start, by: 0.25)) { context in
                let elapsed = max(0, context.date.timeIntervalSince(start))
                Text(elapsed < 0.25 ? "Waiting for tick" : "Periodic schedule fired")
            }
            TimelineView(.explicit([.distantPast, Date(timeIntervalSince1970: 10)])) { context in
                Text("Final entry: \(Int64(context.date.timeIntervalSince1970))")
            }
            TimelineView(.animation(minimumInterval: 0.25, paused: paused)) { context in
                Text("Animation time: \(Int64(context.date.timeIntervalSince1970 * 4))")
            }
            Button(paused ? "Resume animation" : "Pause animation") { paused.toggle() }
        }
        .padding()
    }
}
