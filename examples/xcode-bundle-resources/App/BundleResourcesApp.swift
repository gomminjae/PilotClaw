import Foundation
import ResourceKit
import SwiftUI

@main
struct BundleResourcesApp: App {
    var body: some Scene {
        WindowGroup("Xcode bundle resources") {
            ResourceScreen()
        }
    }
}

struct ResourceScreen: View {
    private let results = resourceResults()

    var body: some View {
        VStack(spacing: 12) {
            ForEach(results, id: \.self) { result in
                Text(result)
            }
        }
        .onAppear {
            print("Bundle resources: " + results.joined(separator: " | "))
        }
    }
}

private func resourceResults() -> [String] {
    #if os(WASI)
    let framework = Bundle(url: Bundle.main.bundleURL.appendingPathComponent("ResourceKit.framework"))
    #else
    let framework = Bundle(for: ResourceAnchor.self)
    #endif
    let data = Bundle.main.url(forResource: "ResourceData", withExtension: "bundle")
        .flatMap { Bundle(url: $0) }
    let bundles: [(String, Bundle?)] = [("App", .main), ("Framework", framework), ("Bundle", data)]

    return bundles.map { owner, bundle in
        let translations = ["en", "ja", "ko"].map { locale in
            bundle?.url(forResource: "Preview", withExtension: "strings", subdirectory: nil, localization: locale)
                .flatMap { Bundle(url: $0.deletingLastPathComponent()) }?
                .localizedString(forKey: "greeting", value: "missing \(locale)", table: "Preview")
                ?? "missing \(locale)"
        }
        let names = owner == "App" ? ["core", "selection"] : ["core"]
        let scripts = names.map { name in
            let url = bundle?.url(forResource: "highlight-\(name)", withExtension: "js")
            let expected = "globalThis.pilotclawBundledScript = \"\(owner) \(name)\";\n"
            return url.flatMap { try? String(contentsOf: $0, encoding: .utf8) } == expected
                ? name : "missing \(name)"
        }
        return translations.joined(separator: " / ") + " · " + scripts.joined(separator: " + ")
    }
}
