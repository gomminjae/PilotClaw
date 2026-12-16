import Combine
import SwiftUI

@main
struct PublisherApp: App {
    var body: some Scene {
        WindowGroup { EventScreen() }
    }
}

private final class EventSources: ObservableObject {
    let first = PassthroughSubject<Int, Never>()
    let second = PassthroughSubject<Int, Never>()
}

private struct EventScreen: View {
    @StateObject private var sources = EventSources()
    @State private var alternate = false
    @State private var listening = true
    @State private var latest = "Waiting"
    @State private var events: [Int] = []

    var body: some View {
        let active = alternate ? sources.second : sources.first
        return NavigationStack {
            VStack {
                Text(latest)
                Text("Events: " + events.map(String.init).joined(separator: ", "))
                Button(alternate ? "Use first source" : "Use second source") { alternate.toggle() }
                Button("Send from both") {
                    sources.first.send(1)
                    sources.first.send(2)
                    sources.second.send(3)
                    sources.second.send(4)
                }
                Button(listening ? "Remove listener" : "Mount listener") { listening.toggle() }
                Button("Send and remove listener") {
                    active.send(6)
                    listening = false
                }
                if listening {
                    Text("Listening")
                        .onReceive(active.filter { $0.isMultiple(of: 2) }.eraseToAnyPublisher()) {
                            events.append($0)
                        }
                        .onReceive(Just("Ready").eraseToAnyPublisher()) { latest = $0 }
                        .onAppear { active.send(0) }
                }
                NavigationLink("Open cover", value: 1)
            }
            .navigationDestination(for: Int.self) { _ in
                Button("Send while covered") { active.send(8) }
                    .navigationTitle("Cover")
            }
        }
    }
}
