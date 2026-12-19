import SwiftUI

@main
struct AsyncEnvironmentApp: App {
    var body: some Scene {
        WindowGroup { EnvironmentHost() }
    }
}

private struct ProbeKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

private struct ProbeObjectKey: EnvironmentKey {
    static var defaultValue: ProbeObject? { nil }
}

private extension EnvironmentValues {
    var probeName: String? {
        get { self[ProbeKey.self] }
        set { self[ProbeKey.self] = newValue }
    }

    var probeObject: ProbeObject? {
        get { self[ProbeObjectKey.self] }
        set { self[ProbeObjectKey.self] = newValue }
    }
}

private final class ProbeObject {
    let name: String

    init(_ name: String) { self.name = name }
}

@MainActor
private final class ActionGate {
    private var continuation: CheckedContinuation<Void, Never>?

    nonisolated init() {}

    func wait(_ didSuspend: () -> Void) async {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            didSuspend()
        }
    }

    func resume() {
        let waiting = continuation
        continuation = nil
        waiting?.resume()
    }
}

@MainActor
private struct EnvironmentHost {
    @Environment(\.probeName) private var name
    @Environment(\.isPresented) private var isPresented
    @State private var siblingGate = ActionGate()
    @State private var modalGate = ActionGate()
    @State private var siblingResult = "idle"
    @State private var modalResult = "idle"
    @State private var showModal = false
    @State private var dismissals = 0

    nonisolated init() {}

    var body: some View {
        VStack(spacing: 12) {
            Text("Host: \(name ?? "root"), presented: \(String(isPresented))")
            SiblingProbe(gate: siblingGate, result: $siblingResult)
                .environment(\.probeName, "sibling")
                .environment(\.probeObject, ProbeObject("sibling object"))
            Text("Sibling result: \(siblingResult)")
            Text("Modal result: \(modalResult)")
            Text("Dismissals: \(dismissals)")
            openButton
        }
    }

    private var openButton: some View {
        let generation = dismissals + 1
        let button = Button("Open modal") { showModal = true }
        // The standalone WASI branch uses its existing full-screen renderer.
        #if os(WASI) && !PILOTCLAW_SHEET_TEST
        return button.fullScreenCover(isPresented: $showModal, onDismiss: didDismiss) { modal(generation) }
        #else
        return button.sheet(isPresented: $showModal, onDismiss: didDismiss) { modal(generation) }
        #endif
    }

    private func didDismiss() { dismissals += 1 }

    private func modal(_ generation: Int) -> some View {
        ModalProbe(generation: generation, gate: modalGate, siblingGate: siblingGate,
                   result: $modalResult, siblingResult: $siblingResult)
            .environment(\.probeName, "modal \(generation)")
            .environment(\.probeObject, ProbeObject("modal object \(generation)"))
    }
}

@MainActor
private struct SiblingProbe {
    @Environment(\.probeName) private var name
    @Environment(\.probeObject) private var object
    let gate: ActionGate
    @Binding var result: String

    var body: some View {
        Button("Start sibling action") {
            Task {
                await gate.wait { result = "waiting" }
                result = "\(name ?? "missing") / \(object?.name ?? "missing")"
            }
        }
    }
}

@MainActor
private struct ModalProbe {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPresented
    @Environment(\.probeName) private var name
    @Environment(\.probeObject) private var object
    let generation: Int
    let gate: ActionGate
    let siblingGate: ActionGate
    @Binding var result: String
    @Binding var siblingResult: String

    var body: some View {
        VStack(spacing: 12) {
            Text("Modal \(generation), presented: \(String(isPresented))")
            Text("Modal action: \(result)")
            Text("Sibling action: \(siblingResult)")
            Button("Start async dismissal") {
                Task {
                    await gate.wait { result = "waiting" }
                    result = "\(name ?? "missing") / \(object?.name ?? "missing")"
                    dismiss()
                }
            }
            Button("Resume sibling action") { siblingGate.resume() }
            Button("Resume async dismissal") { gate.resume() }
            Button("Close immediately") { dismiss() }
        }
    }
}

#if os(WASI)
extension EnvironmentHost: @preconcurrency View {}
extension SiblingProbe: @preconcurrency View {}
extension ModalProbe: @preconcurrency View {}
#else
extension EnvironmentHost: View {}
extension SiblingProbe: View {}
extension ModalProbe: View {}
#endif
