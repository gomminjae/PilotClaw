import SwiftUI

@main
struct PointerOrderApp: App {
    var body: some Scene {
        WindowGroup { PointerOrderSamples() }
    }
}

struct PointerOrderSamples: View {
    @State private var fades = 0
    @State private var dismissals = 0
    @State private var circles = 0
    @State private var circleOutside = 0
    @State private var simultaneousButton = 0
    @State private var simultaneousAncestor = 0
    @State private var priorityButton = 0
    @State private var priorityAncestor = 0

    private var backdrop: some View {
        Color.blue.frame(width: 240, height: 104).contentShape(Rectangle())
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("Popup \(fades)/\(dismissals) Circle \(circles)/\(circleOutside)")
                .frame(height: 32)
            ZStack {
                backdrop.simultaneousGesture(TapGesture().onEnded { dismissals += 1 })
                Button { fades += 1 } label: {
                    Text("Fade popup").frame(width: 128, height: 80).background(Color.yellow)
                }
                .buttonStyle(.plain)
            }
            ZStack {
                backdrop.highPriorityGesture(TapGesture().onEnded { circleOutside += 1 })
                Button { circles += 1 } label: {
                    Text("Circle popup").frame(width: 128, height: 80).background(Color.yellow)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 16) {
                Button { simultaneousButton += 1 } label: {
                    Text("Simultaneous").frame(width: 112, height: 80).background(Color.yellow)
                }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture().onEnded { simultaneousAncestor += 1 })

                Button { priorityButton += 1 } label: {
                    Text("Priority").frame(width: 112, height: 80).background(Color.yellow)
                }
                .buttonStyle(.plain)
                .highPriorityGesture(TapGesture().onEnded { priorityAncestor += 1 })
            }
            Text("Simultaneous \(simultaneousButton)/\(simultaneousAncestor) Priority \(priorityButton)/\(priorityAncestor)")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
