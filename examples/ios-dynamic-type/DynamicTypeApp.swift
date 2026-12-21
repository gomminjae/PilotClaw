import SwiftUI

@main
struct DynamicTypeApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(alignment: .leading, spacing: 12) {
                Text("Scalable body").font(.body).foregroundColor(.red)
                Text("Fixed size").font(.system(size: 17)).foregroundColor(.green)
                Text("Capped body").dynamicTypeSize(...DynamicTypeSize.large).foregroundColor(.blue)
                TextMetrics()
                TextMetrics()
                    .dynamicTypeSize(.accessibility1)
                    .dynamicTypeSize(...DynamicTypeSize.large)
            }
            .padding()
        }
    }
}

private struct TextMetrics: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption) private var metric: CGFloat = 12

    var body: some View {
        Text("\(typeSize.isAccessibilitySize ? "Accessibility" : "Standard") caption: \(Int(metric.rounded()))")
            .font(.caption)
    }
}
