#if os(WASI)
import Foundation

@MainActor
protocol PreviewMovableRows {
    var moveContent: any View { get }
    var moveRows: ((IndexSet, Int) -> Void)? { get }
}

private struct MovableRows<Content: View>: View, PreviewMovableRows {
    let content: Content
    let moveRows: ((IndexSet, Int) -> Void)?
    var moveContent: any View { content }
    var body: Content { content }
}

extension ForEach {
    public func onMove(perform action: ((IndexSet, Int) -> Void)?) -> some View {
        MovableRows(content: self, moveRows: action)
    }
}

extension RangeReplaceableCollection where Self: MutableCollection {
    public mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        guard !source.isEmpty, destination >= 0, destination <= count, let last = source.last, last < count else { return }
        let moving = source.map { self[index(startIndex, offsetBy: $0)] }
        for offset in source.reversed() { remove(at: index(startIndex, offsetBy: offset)) }
        let offset = destination - source.count(in: 0..<destination)
        insert(contentsOf: moving, at: index(startIndex, offsetBy: offset))
    }
}

@MainActor
protocol PreviewDraggable {
    var dragContent: any View { get }
    func dragValue() -> Any
}

@MainActor
protocol PreviewDropDestination {
    var dropContent: any View { get }
    func acceptsDrop(_ value: Any?) -> Bool
    func dropTargetChanged(_ targeted: Bool)
    func performDrop(_ value: Any, at point: CGPoint) -> Bool
}

private struct DraggableContent<Content: View, Value: Sendable>: View, PreviewDraggable {
    let content: Content
    let value: () -> Value
    var body: Content { content }
    var dragContent: any View { content }
    func dragValue() -> Any { value() }
}

private struct DropDestinationContent<Content: View, Value: Sendable>: View, PreviewDropDestination {
    let content: Content
    let action: ([Value], CGPoint) -> Bool
    let onTarget: (Bool) -> Void
    var body: Content { content }
    var dropContent: any View { content }
    func acceptsDrop(_ value: Any?) -> Bool { value is Value }
    func dropTargetChanged(_ targeted: Bool) { onTarget(targeted) }
    func performDrop(_ value: Any, at point: CGPoint) -> Bool {
        guard let value = value as? Value else { return false }
        return action([value], point)
    }
}

extension View {
    public func draggable<Value: Sendable>(_ payload: @autoclosure @escaping () -> Value) -> some View {
        DraggableContent(content: self, value: payload)
    }

    public func dropDestination<Value: Sendable>(for payloadType: Value.Type, action: @escaping ([Value], CGPoint) -> Bool,
                                                 isTargeted: @escaping (Bool) -> Void = { _ in }) -> some View {
        DropDestinationContent(content: self, action: action, onTarget: isTargeted)
    }
}
#endif
