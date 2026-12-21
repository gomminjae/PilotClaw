import SwiftUI

@main
struct CanvasApp: App {
    var body: some Scene { WindowGroup { DrawingPreview() } }
}

private struct DrawingPreview: View {
    @State private var selected = false

    var body: some View {
        VStack(spacing: 12) {
            Canvas { context, size in
                let panel = CGRect(x: 0, y: 0, width: size.width * 0.45, height: size.height)
                context.fill(Path(panel), with: .color(selected ? .blue : .red))
                var marker = context
                marker.translateBy(x: size.width / 2, y: 12)
                marker.fill(Path(ellipseIn: CGRect(x: 18, y: 18, width: 50, height: 50)), with: .color(.green))
                marker.stroke(Path(CGRect(x: 7, y: 7, width: 72, height: 72)),
                              with: .color(.yellow), style: StrokeStyle(lineWidth: 4, dash: [8, 4]))
                context.fill(Path(CGRect(x: size.width + 2, y: 0, width: 30, height: 30)),
                             with: .color(Color(red: 1, green: 0, blue: 1)))
            }
            .frame(width: 240, height: 100)
            Button("Change drawing") { selected.toggle() }
        }
    }
}
