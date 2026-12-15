@_exported import SwiftOpenUI

extension WindowGroup {
    public init(@ViewBuilder content: () -> Content) {
        self.init("", content: content)
    }
}

extension ForEach {
    public init<Items: RandomAccessCollection>(
        _ items: Items, id: KeyPath<Data, ID>, @ViewBuilder content: @escaping (Data) -> Content
    ) where Items.Element == Data {
        self.init(Array(items), id: id, content: content)
    }
}
