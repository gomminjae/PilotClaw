import CoreGraphics
import SwiftUI

@main
struct CoreGraphicsApp: App {
    var body: some Scene {
        WindowGroup { InsetView() }
    }
}

private struct InsetView: View {
    var body: some View {
        let rect = CGRect(x: 0, y: 0, width: 100, height: 40)
        let inset = rect.insetBy(dx: 10, dy: 5)
        precondition(inset == CGRect(x: 10, y: 5, width: 80, height: 30))
        return Text("Inset size: \(Int(inset.width)) × \(Int(inset.height))")
    }
}
