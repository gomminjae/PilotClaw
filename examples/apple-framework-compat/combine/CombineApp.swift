import Combine
import SwiftUI

@main
struct CombineApp: App {
    var body: some Scene {
        WindowGroup { PublisherView() }
    }
}

private struct PublisherView: View {
    var body: some View {
        var value = 0
        _ = Just(21).map { $0 * 2 }.sink { value = $0 }
        precondition(value == 42)
        return Text("Published value: \(value)")
    }
}
