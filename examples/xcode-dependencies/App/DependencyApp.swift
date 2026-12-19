import Foundation
import SwiftUI
import UIKit
import PreviewWidgets
#if !os(WASI)
import CoreText
#endif

@main
struct DependencyApp: App {
    var body: some Scene {
        WindowGroup("Xcode dependency preview") {
            DependencyScreen()
        }
    }
}

struct DependencyScreen: View {
    @State private var score = 0

    var body: some View {
        VStack(spacing: 12) {
            ScoreCaption(score: score)
            Button(ScoreCaption.nextTitle(after: score)) {
                score += 1
            }
            BundleAssets()
        }
    }
}

private struct BundleAssets: View {
    private static let widgets: Bundle = {
        #if os(WASI)
        let directory = Bundle.main.bundleURL
        #else
        let directory = Bundle.main.privateFrameworksURL!
        #endif
        return Bundle(url: directory.appendingPathComponent("PreviewWidgets.framework"))!
    }()
    private static let palette = Bundle(path: Bundle.main.bundleURL
        .appendingPathComponent("PreviewPalette.bundle").path)!
    private static let tile = Image("Tile", bundle: widgets)
    private static let panel = UIColor(named: "Panel", in: widgets, compatibleWith: nil)!

    private static let font: UIFont = {
        let url = widgets.url(forResource: "AtkinsonHyperlegible-Regular", withExtension: "ttf")!
        let bytes = try! Data(contentsOf: url)
        precondition(bytes.starts(with: [0, 1, 0, 0]))
        #if !os(WASI)
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        #endif
        return UIFont(name: "AtkinsonHyperlegible-Regular", size: 20)!
    }()

    var body: some View {
        let widgets = Self.widgets
        let palette = Self.palette
        let pathBundle = Bundle(path: widgets.bundlePath)!
        let appImage = UIImage(named: "Tile", in: nil, compatibleWith: nil)!
        let widgetImage = UIImage(named: "Tile", in: pathBundle, compatibleWith: nil)!
        precondition(widgets.bundleURL != Bundle.main.bundleURL)
        precondition(UIImage(named: "Tile", in: .main, compatibleWith: nil)?.size == appImage.size)
        precondition(UIImage(named: "Tile", in: palette, compatibleWith: nil) == nil)
        precondition(UIColor(named: "WidgetOnly", in: nil, compatibleWith: nil) == nil)

        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image("Tile", bundle: .main)
                Self.tile
                Image(uiImage: widgetImage)
            }
            HStack(spacing: 8) {
                Color("Panel").frame(width: 20, height: 20)
                Color("Panel", bundle: pathBundle).frame(width: 20, height: 20)
                Color(uiColor: Self.panel).frame(width: 20, height: 20)
                Color("Panel", bundle: palette).frame(width: 20, height: 20)
            }
            Text("UIKit scales \(Int(appImage.scale))/\(Int(widgetImage.scale))")
            Text("Framework font loaded").font(.custom(Self.font.fontName, size: Self.font.pointSize))
        }
    }
}
