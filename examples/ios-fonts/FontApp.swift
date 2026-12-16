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
    private let bundled = SwiftUI.Font(
        UIFont(name: "AtkinsonHyperlegible-Regular", size: 29) ?? .systemFont(ofSize: 12)
    )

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
                .font(bundled)
                .foregroundStyle(Color(red: 0.22, green: 0.66, blue: 1))
            Button {
                larger.toggle()
            } label: {
                Text("Resize")
                    .font(.custom("AtkinsonHyperlegible-Regular", fixedSize: larger ? 35 : 17))
            }
        }
    }
}
