import Foundation
import SwiftUI

@main
struct GesturesApp: App {
    var body: some Scene {
        WindowGroup("SwiftUI gestures") { GestureScreen() }
    }
}

private struct GestureScreen: View {
    @State private var taps = 0
    @State private var doubles = 0
    @State private var presses = 0
    @State private var pressing = false
    @State private var coordinate = 0
    @State private var priorityTaps = 0
    @State private var simultaneousTaps = 0
    @State private var buttonTaps = 0
    @GestureState private var pinching = false
    @State private var scale = 100
    @State private var rotation = 0
    @State private var scaleEnds = 0
    @State private var rotationEnds = 0

    var body: some View {
        VStack(spacing: 0) {
            Text(pinching ? "Pinching" : "Buttons \(buttonTaps) · Pressing \(pressing ? "yes" : "no")")
                .frame(width: 280, height: 44)

            tile("Taps \(taps)").onTapGesture { taps += 1 }
                .highPriorityGesture(TapGesture(count: 2).onEnded { taps += 10 })
            tile("Double taps \(doubles)").gesture(TapGesture(count: 2).onEnded { doubles += 1 })
            tile("Long presses \(presses)").onLongPressGesture(minimumDuration: 0.18, maximumDistance: 10) {
                presses += 1
            } onPressingChanged: { pressing = $0 }
            tile("Local tap X \(coordinate)").gesture(SpatialTapGesture().onEnded { coordinate = Int($0.location.x.rounded()) })

            Button { buttonTaps += 1 } label: { tile("Priority \(priorityTaps)") }
                .highPriorityGesture(TapGesture().onEnded { priorityTaps += 1 })
            Button { buttonTaps += 1 } label: { tile("Simultaneous \(simultaneousTaps)") }
                .simultaneousGesture(TapGesture().onEnded { simultaneousTaps += 1 })

            tile("Scale \(scale) · Rotation \(rotation) · Ends \(scaleEnds)/\(rotationEnds)")
                .gesture(MagnifyGesture().updating($pinching) { _, value, _ in value = true }
                    .onChanged { scale = Int(($0.magnification * 100).rounded()) }
                    .onEnded { _ in scaleEnds += 1 })
                .simultaneousGesture(RotateGesture().onChanged { rotation = Int($0.rotation.degrees.rounded()) }
                    .onEnded { _ in rotationEnds += 1 })
        }
        .frame(width: 320, height: 420, alignment: .top)
    }

    private func tile(_ title: String) -> some View {
        Text(title)
            .frame(width: 280, height: 48)
            .background(.blue.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
    }
}
