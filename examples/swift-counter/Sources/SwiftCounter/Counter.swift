import Foundation
import SwiftUI
import Synchronization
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

private enum Counter {
    static let root = Mutex(CounterView())
    static let buttonID: UInt32 = 1

    static func publish(tap id: UInt32? = nil) -> Int32 {
        let snapshot = root.withLock { view -> (value: Int32, label: String)? in
            if id == buttonID {
                (view.body as? Button<Text>)?.action()
            }
            guard let button = view.body as? Button<Text> else { return nil }
            return (view.value, button.label.content)
        }
        guard let snapshot else { return -1 }

        let rgb: [UInt8] = snapshot.value.isMultiple(of: 2) ? [114, 232, 180] : [89, 111, 255]
        let scene = CounterScene(nodes: [
            CounterScene.Node(id: buttonID, label: snapshot.label, rgb: rgb)
        ])
        guard let data = try? JSONEncoder().encode(scene) else { return -1 }

        // Each WASI stdout line is one complete scene for the browser host.
        print(String(decoding: data, as: UTF8.self))
        return fflush(nil) == 0 ? snapshot.value : -1
    }
}

@c(pilotclaw_mount)
public func mount() -> Int32 {
    Counter.publish()
}

@c(pilotclaw_tap)
public func tap(_ id: UInt32) -> Int32 {
    Counter.publish(tap: id)
}
