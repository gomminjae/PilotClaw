import SwiftUI

@main
struct ChecklistApp: App {
    var body: some Scene {
        WindowGroup("Trip Checklist") { ChecklistView() }
    }
}

struct ChecklistView: View {
    @State private var destination = ""
    @State private var ticketsReady = false
    @State private var showsDetails = false
    @State private var packed: Set<Int> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Trip Checklist")
                Text("PilotClaw 한글 a\u{0308}\u{0301}")
                TextField("Destination", text: $destination)
                Toggle("Tickets ready", isOn: $ticketsReady)
                HStack(spacing: 10) {
                    Button(showsDetails ? "Hide summary" : "Show summary") {
                        showsDetails.toggle()
                    }
                    Button("Reset") {
                        destination = ""
                        ticketsReady = false
                        showsDetails = false
                        packed.removeAll()
                    }
                    .disabled(destination.isEmpty && !ticketsReady && !showsDetails && packed.isEmpty)
                }
                if showsDetails {
                    Text(destination.isEmpty ? "Pick a destination" : "Destination: \(destination)")
                    Text(ticketsReady ? "Tickets are ready" : "Tickets are pending")
                }
                PassengerCount()
                Text("Packing list")
                ForEach(1...8, id: \.self) { item in
                    Button(packed.contains(item) ? "Item \(item) packed" : "Pack item \(item)") {
                        if packed.remove(item) == nil {
                            packed.insert(item)
                        }
                    }
                }
            }
            .padding(20)
        }
    }
}

struct PassengerCount: View {
    @State private var passengers = 1

    var body: some View {
        Button("Passengers: \(passengers)") {
            passengers += 1
        }
    }
}
