import SwiftUI
import UIKit

@main
struct FontApp: App {
    var body: some Scene {
        WindowGroup("SwiftUI Fonts") { FontExamples() }
    }
}

private struct FontExamples: View {
    @State private var larger = false

    private let sample = "Wide text"
    private let face = "AtkinsonHyperlegible-Regular"

    private var bundled: UIFont {
        UIFont(name: face, size: 29) ?? .systemFont(ofSize: 12)
    }

    private var cascaded: SwiftUI.Font {
        let descriptor = UIFont.systemFont(ofSize: 29).fontDescriptor.addingAttributes([
            UIFontDescriptor.AttributeName(rawValue: "NSCTFontCascadeListAttribute"): [
                UIFontDescriptor(fontAttributes: [.name: "UnavailablePreviewFace"]),
                UIFontDescriptor(fontAttributes: [.name: face]),
            ]
        ])
        return SwiftUI.Font(UIFont(descriptor: descriptor, size: 0)).bold()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(sample)
                .font(.system(size: 14))
                .foregroundStyle(Color(red: 1, green: 0.15, blue: 0.15))
            Text(sample)
                .font(.system(size: 32))
                .foregroundStyle(Color(red: 0.2, green: 1, blue: 0.25))
            Text(sample)
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(Color(red: 1, green: 0.75, blue: 0.18))
            VStack {
                Text(sample)
                    .fontWeight(.bold)
                    .foregroundStyle(Color(red: 0.8, green: 0.26, blue: 1))
            }
            .font(.system(size: 24))
            Text("Latin 한글")
                .font(SwiftUI.Font(UIFont(descriptor: bundled.fontDescriptor, size: 0)))
                .foregroundStyle(Color(red: 0.22, green: 0.66, blue: 1))
            // U+2074 is bundled in Atkinson Hyperlegible and absent from the preview system faces.
            HStack(spacing: 12) {
                Text("⁴⁴⁴⁴")
                    .font(SwiftUI.Font(bundled))
                    .foregroundStyle(Color(red: 0.15, green: 0.87, blue: 0.88))
                Text("⁴⁴⁴⁴")
                    .font(cascaded)
                    .foregroundStyle(Color(red: 0.95, green: 0.15, blue: 0.76))
                Text("⁴⁴⁴⁴")
                    .font(.system(size: 29, weight: .bold))
                    .foregroundStyle(Color(red: 1, green: 0.37, blue: 0.12))
            }
            Button {
                larger.toggle()
            } label: {
                Text("Resize")
                    .font(SwiftUI.Font(UIFont(descriptor: UIFontDescriptor(name: face, size: 17),
                                              size: larger ? 35 : 0)))
            }
        }
    }
}
