import Foundation
import SwiftUI

@main
struct TrailCatalogPreviewApp: App {
    private let trails: [Trail]? = {
        guard let url = Bundle.main.url(forResource: "Trails", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let trails = try? JSONDecoder().decode([Trail].self, from: data),
              !trails.isEmpty else { return nil }
        return trails
    }()

    var body: some Scene {
        WindowGroup("Trail catalog") {
            if let trails {
                TrailCatalog(trails: trails)
            } else {
                Text("Could not load Trails.json from the preview bundle.")
            }
        }
    }
}
