import Foundation
import SwiftUI
import WASILibc

private struct CounterScene: Encodable {
    struct Node: Encodable {
        let id: UInt32
        let label: String
        let rgb: [UInt8]
        let bounds = ["left": 64, "top": 110, "right": 256, "bottom": 306]
    }

    let nodes: [Node]
}

@MainActor
private enum Counter {
    static let root = CounterView()
    static let buttonID: UInt32 = 1

    static func publish(tap id: UInt32? = nil) -> Int32 {
        if id == buttonID {
            (root.body as? Button<Text>)?.action()
        }
        guard let button = root.body as? Button<Text> else { return -1 }
        let value = root.value

        let rgb: [UInt8] = value.isMultiple(of: 2) ? [114, 232, 180] : [89, 111, 255]
        let scene = CounterScene(nodes: [
            CounterScene.Node(id: buttonID, label: button.label.content, rgb: rgb)
        ])
        guard let data = try? JSONEncoder().encode(scene) else { return -1 }

        // Each WASI stdout line is one complete scene for the browser host.
        print(String(decoding: data, as: UTF8.self))
        return fflush(nil) == 0 ? value : -1
    }
}

@c(pilotclaw_mount)
public func mount() -> Int32 {
    // The single-threaded WASI host calls these exports on the main executor.
    MainActor.assumeIsolated { Counter.publish() }
}

@c(pilotclaw_tap)
public func tap(_ id: UInt32) -> Int32 {
    MainActor.assumeIsolated { Counter.publish(tap: id) }
}
