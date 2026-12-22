import Foundation
import SwiftUI

@main
struct FixtureApp: App {
    private let buttonTitle: String? = {
        guard let url = Bundle.main.url(forResource: "Fixture Label", withExtension: "txt"),
              let value = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let title = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : title
    }()

    var body: some Scene {
        WindowGroup("Fixture-backed preview") {
            if let buttonTitle {
                PreviewTitle(buttonTitle: buttonTitle)
            } else {
                Text("Missing Fixture Label.txt in the preview target.")
            }
        }
    }
}
