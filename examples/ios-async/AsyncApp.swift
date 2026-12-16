import SwiftUI

@main
struct AsyncApp: App {
    private let model = MainActor.assumeIsolated { RouteModel() }

    init() {
        let model = self.model
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            model.message = "Ready"
        }
    }

    var body: some Scene {
        WindowGroup("Async Navigation") { AsyncNavigation(model: model) }
    }
}

@MainActor
private final class RouteModel: ObservableObject {
    @Published var path: [Int] = []
    @Published var message = "Starting"
    private var request: Task<Void, Never>?

    func open() {
        guard request == nil else { return }
        message = "Checking"
        request = Task {
            let item = await Task.detached {
                await Task.yield()
                return 27
            }.value
            do {
                try await Task.sleep(nanoseconds: 900_000_000)
                try Task.checkCancellation()
                message = "Ready"
                path.append(item)
            } catch is CancellationError {
                message = "Cancelled"
            } catch {
                message = "Check failed"
            }
            request = nil
        }
    }

    func cancel() {
        request?.cancel()
    }
}

private struct AsyncNavigation: View {
    @ObservedObject var model: RouteModel

    var body: some View {
        let model = self.model
        let path = Binding(
            get: { MainActor.assumeIsolated { model.path } },
            set: { updated in MainActor.assumeIsolated { model.path = updated } }
        )
        let message = MainActor.assumeIsolated { model.message }
        return NavigationStack(path: path) {
            VStack {
                Text(message)
                Button("Open item") { MainActor.assumeIsolated { model.open() } }
                Button("Cancel check") { MainActor.assumeIsolated { model.cancel() } }
                AsyncCounter()
            }
            .navigationTitle("Library")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Int.self) { item in
                Text("Item \(item)")
                    .navigationTitle("Details")
            }
        }
    }
}


@MainActor
private struct AsyncCounter {
    @State private var count = 0

    nonisolated init() {}

    var body: some View {
        Button("Delayed count: \(count)") {
            Task {
                do {
                    try await Task.sleep(for: .milliseconds(120))
                    count += 1
                } catch {
                    return
                }
            }
        }
    }
}


#if os(WASI)
extension AsyncCounter: @preconcurrency View {}
#else
extension AsyncCounter: View {}
#endif
