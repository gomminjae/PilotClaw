#if os(WASI)
import Foundation
import WASILibc

package indirect enum Element: Encodable {
    case text(id: UInt32, label: String, ink: [UInt8]? = nil)
    case button(id: UInt32, label: String, enabled: Bool, accessibilityLabel: String? = nil)
    case toggle(id: UInt32, label: String, checked: Bool, enabled: Bool, accessibilityLabel: String? = nil)
    case textField(id: UInt32, label: String, value: String, enabled: Bool, accessibilityLabel: String? = nil)
    case stack(axis: String, alignment: String, spacing: Int, children: [Element])
    case padding(top: Int, bottom: Int, leading: Int, trailing: Int, child: Element)
    case scroll(child: Element)
    case fill(id: UInt32, rgba: [UInt8])
    case positioned(width: Double, height: Double, children: [PositionedElement])
}

package struct PositionedElement: Encodable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double
    let element: Element

    package init(frame: CGRect, element: Element) {
        x = frame.origin.x
        y = frame.origin.y
        width = frame.width
        height = frame.height
        self.element = element
    }
}

package enum Control {
    case tap(@MainActor () -> Void)
    case edit(@MainActor (String) -> Void)
}

package struct Screen {
    let title: String
    let root: Element
    let controls: [UInt32: Control]

    package init(title: String, root: Element, controls: [UInt32: Control]) {
        self.title = title
        self.root = root
        self.controls = controls
    }
}

package struct PreviewFailure: Error, CustomStringConvertible {
    package let description: String

    package init(_ description: String) {
        self.description = description
    }
}

@MainActor
package enum Preview {
    private static var render: (@MainActor (CGSize) throws -> Screen)?
    fileprivate static var viewport = CGSize.zero
    fileprivate static var controls: [UInt32: Control] = [:]

    package static func open(_ render: @escaping @MainActor (CGSize) throws -> Screen) {
        self.render = render
        controls = [:]
    }

    fileprivate static func publish() -> Int32 {
        do {
            guard let render else { throw PreviewFailure("The app did not open a window.") }
            let screen = try render(viewport)
            guard send(Frame(title: screen.title, root: screen.root)) else { return -1 }
            controls = screen.controls
            return 0
        } catch {
            return failure(String(describing: error))
        }
    }

    fileprivate static func failure(_ message: String) -> Int32 {
        _ = send(Frame(error: message))
        return -1
    }

    private static func send(_ frame: Frame) -> Bool {
        guard let data = try? JSONEncoder().encode(frame) else { return false }
        print("\nPILOTCLAW_FRAME \(String(decoding: data, as: UTF8.self))")
        return fflush(nil) == 0
    }
}

private struct Frame: Encodable {
    var title: String?
    var root: Element?
    var error: String?
}

// The single-threaded WASIp1 host calls these synchronously on the same executor as the app entry point.
@c(pilotclaw_app_mount)
public func mountApp(_ width: UInt32, _ height: UInt32) -> Int32 {
    MainActor.assumeIsolated {
        guard width > 0, height > 0 else {
            return Preview.failure("The preview viewport must have a positive size.")
        }
        Preview.viewport = CGSize(width: Double(width), height: Double(height))
        return Preview.publish()
    }
}

@c(pilotclaw_app_tap)
public func tapApp(_ id: UInt32) -> Int32 {
    MainActor.assumeIsolated {
        guard case .tap(let action) = Preview.controls[id] else {
            return Preview.failure("No enabled button or toggle for node \(id).")
        }
        action()
        return Preview.publish()
    }
}

@c(pilotclaw_app_edit)
public func editApp(_ id: UInt32, _ length: Int32) -> Int32 {
    MainActor.assumeIsolated {
        guard case .edit(let action) = Preview.controls[id] else {
            return Preview.failure("No enabled text field for node \(id).")
        }
        guard (0...65_536).contains(length) else {
            return Preview.failure("Text field input must fit in 64 KiB of UTF-8.")
        }

        do {
            var bytes: [UInt8] = []
            while bytes.count < Int(length) {
                guard let chunk = try FileHandle.standardInput.read(upToCount: Int(length) - bytes.count),
                      !chunk.isEmpty else { return Preview.failure("Incomplete text field input.") }
                bytes.append(contentsOf: chunk)
            }
            guard let value = String(bytes: bytes, encoding: .utf8) else {
                return Preview.failure("Invalid UTF-8 text field input.")
            }
            action(value)
            return Preview.publish()
        } catch {
            return Preview.failure("Could not read text field input: \(error)")
        }
    }
}
#endif
