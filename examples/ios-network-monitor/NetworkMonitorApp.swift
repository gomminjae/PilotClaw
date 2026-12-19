import Network
import SwiftUI

@main
struct NetworkMonitorApp: App {
    private let model = MainActor.assumeIsolated { ConnectivityModel() }

    var body: some Scene {
        WindowGroup { ConnectivityView(model: model) }
    }
}

@MainActor
private final class ConnectivityModel: ObservableObject {
    @Published private(set) var status = "Waiting for initial path"
    @Published private(set) var probeStatus = "No probe yet"
    private var updates = 0
    private var probes = 0
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "Connectivity")

    init() {
        monitor.pathUpdateHandler = { [weak self, weak monitor, queue] path in
            precondition(monitor?.queue === queue && monitor?.currentPath == path)
            let online = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                self.updates += 1
                self.status = "Monitor: \(online ? "online" : "offline") (\(self.updates))"
            }
        }
        monitor.start(queue: queue)
    }

    func probe() {
        let probe = NWPathMonitor()
        probe.pathUpdateHandler = { [weak self] path in
            probe.cancel()
            let online = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                self.probes += 1
                self.probeStatus = "Probe: \(online ? "online" : "offline") (\(self.probes))"
            }
        }
        probe.start(queue: queue)
    }

    func stop() {
        monitor.cancel()
        // A cancelled monitor cannot be restarted.
        monitor.start(queue: queue)
    }
}

private struct ConnectivityView: View {
    @ObservedObject var model: ConnectivityModel

    var body: some View {
        let model = self.model
        let (status, probeStatus) = MainActor.assumeIsolated { (model.status, model.probeStatus) }
        return VStack {
            Text(status)
            Text(probeStatus)
            Button("Probe connectivity") { MainActor.assumeIsolated { model.probe() } }
            Button("Stop monitor") { MainActor.assumeIsolated { model.stop() } }
        }
    }
}
