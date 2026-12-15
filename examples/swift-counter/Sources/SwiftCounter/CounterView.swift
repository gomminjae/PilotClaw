import SwiftUI

struct CounterView: View {
    @State private var count: Int32 = 0

    var value: Int32 { count }

    var body: some View {
        Button("Increment: \(count)") {
            if count < .max {
                count += 1
            }
        }
    }
}
