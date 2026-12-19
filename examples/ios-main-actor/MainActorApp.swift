import SwiftUI

@MainActor
private final class CounterModel: ObservableObject {
    @Published private(set) var count = 0

    func increment() {
        count += counterStep()
    }
}

private final class CounterStep {
    var value: Int { 1 }
}

// This helper and its model are independent of SwiftUI's actor inference.
private nonisolated func counterStep() -> Int {
    CounterStep().value
}

@main
struct MainActorApp: App {
    private let model = CounterModel()

    var body: some Scene {
        // The preview entry point expects a WindowGroup.
        CounterWindow(model: model).body
    }
}

private struct CounterWindow: Scene {
    let model: CounterModel

    var body: some Scene {
        WindowGroup(title) {
            CounterView(model: model)
        }
    }

    private var title: String {
        "Counter starts at \(model.count)"
    }
}

private struct CounterView: View {
    @ObservedObject var model: CounterModel

    var body: some View {
        VStack {
            Text(label)
            Button("Increment", action: increment)
        }
    }

    private var label: String {
        "Count: \(model.count)"
    }

    private func increment() {
        model.increment()
    }
}
