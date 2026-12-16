import SwiftUI

@main
struct TaskLifecycleApp: App {
    var body: some Scene {
        WindowGroup("Task Lifecycle") { TaskLifecycleScreen() }
    }
}

private struct Request: Equatable {
    let number: Int
}

@MainActor
private struct TaskLifecycleScreen {
    @State private var request = Request(number: 1)
    @State private var refreshes = 0
    @State private var starts: [Int] = []
    @State private var cancellations: [Int] = []
    @State private var completed: [Int] = []
    @State private var appearances = 0
    @State private var disappearances = 0
    @State private var unkeyedStarts = 0
    @State private var unkeyedCancellations = 0

    nonisolated init() {}

    var body: some View {
        let current = request
        return NavigationStack {
            VStack {
                status
                Button("Refresh label \(refreshes)") { refreshes += 1 }
                Button("Change request") {
                    Task {
                        await Task.yield()
                        request = Request(number: current.number + 1)
                    }
                }
                NavigationLink("Cover", value: "Cover")
            }
            .onAppear { appearances += 1 }
            .onDisappear(perform: { disappearances += 1 })
            .task { await watchAppearance() }
            .task(id: current) {
                starts.append(current.number)
                do {
                    try await Task.sleep(for: starts.count < 3 ? .seconds(60) : .milliseconds(120))
                    completed.append(current.number)
                } catch is CancellationError {
                    cancellations.append(current.number)
                } catch {}
            }
            .navigationTitle("Home")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { header in
                status.navigationTitle(header)
            }
        }
    }

    private var status: some View {
        VStack {
            Text("Started: \(String(describing: starts))")
            Text("Cancelled: \(String(describing: cancellations))")
            Text("Completed: \(String(describing: completed))")
            Text("Visibility: \(appearances), \(disappearances)")
            Text("Unkeyed: \(unkeyedStarts), \(unkeyedCancellations)")
        }
    }

    private func watchAppearance() async {
        unkeyedStarts += 1
        do {
            try await Task.sleep(for: .seconds(60))
        } catch is CancellationError {
            unkeyedCancellations += 1
        } catch {}
    }
}

#if os(WASI)
extension TaskLifecycleScreen: @preconcurrency View {}
#else
extension TaskLifecycleScreen: View {}
#endif
