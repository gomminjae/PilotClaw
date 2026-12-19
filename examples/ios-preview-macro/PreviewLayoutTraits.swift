import SwiftUI

#Preview(traits: .sizeThatFitsLayout) {
    PreviewLayoutButton()
}

#Preview("Fixed preview", traits: .fixedLayout(width: 140, height: 80)) {
    PreviewLayoutButton()
}

#Preview(
    "Ordered layouts",
    traits: .defaultLayout,
    .init(.sizeThatFitsLayout, .fixedLayout(width: 113.5, height: 63.25))
) {
    Text("Ordered layouts")
}

private struct PreviewLayoutButton: View {
    var body: some View {
        Button(action: {}) {
            Text("Preview content")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(.plain)
    }
}
