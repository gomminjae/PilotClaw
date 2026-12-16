import Foundation
import SwiftUI

@main
struct PreviewApp: App {
    private let buttonTitle: String = {
        guard let url = Bundle.main.url(forResource: "Button Label", withExtension: "txt"),
              let label = try? String(contentsOf: url, encoding: .utf8) else {
            fatalError("Missing Button Label.txt in the app bundle.")
        }
        return label.trimmingCharacters(in: .whitespacesAndNewlines)
    }()

    var body: some Scene {
        WindowGroup("Xcode target preview") {
            PreviewTitle(buttonTitle: buttonTitle)
        }
    }
}
