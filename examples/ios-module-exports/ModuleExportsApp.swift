import SwiftUI

@main
struct ModuleExportsApp: App {
    var body: some Scene {
        WindowGroup { ModuleExportsView() }
    }
}

private struct ModuleExportsView: View {
    @StateObject private var model = MainActor.assumeIsolated { ModuleExportsModel() }

    var body: some View {
        let model = model
        let message = MainActor.assumeIsolated { model.message }
        return VStack {
            Text(message)
            Button("Check module exports") {
                MainActor.assumeIsolated { model.check() }
            }
        }
        .padding()
    }
}

@MainActor
private final class ModuleExportsModel: ObservableObject {
    @Published private(set) var message = "Ready to check exports"

    func check() {
        let id = UUID()
        let bounds: CoreGraphics.CGRect = CGRect(x: 0, y: 0, width: 42, height: 20)
        let view: UIKit.UIView = .init(frame: bounds)
        let width: CGFloat = view.frame.width
        let delay: TimeInterval = 0.01
        let queue: DispatchQueue = .main
        guard width == 42, queue === foundationMainQueue(),
              let result = checkUIKitExports(id: id, bounds: view.frame, queue: queue) else {
            message = "Module export check failed"
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            self.message = result
        }
    }
}
