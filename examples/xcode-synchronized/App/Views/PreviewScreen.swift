import SwiftUI

struct PreviewScreen: View {
    @State private var count = 0

    var body: some View {
        VStack {
            Text("Xcode folder preview")
            Text("Taps: \(count)")
            Button("Tap") { count += 1 }
        }
    }
}
