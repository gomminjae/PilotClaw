import Foundation
import Kingfisher
import SwiftUI

@main
struct StaticKingfisherApp: App {
    var body: some Scene {
        WindowGroup("Static Kingfisher") { Covers() }
    }
}

private struct Covers: View {
    @Environment(\.displayScale) private var displayScale
    @State private var selection: Cover = .network
    @State private var report = "No cached image selected"
    private let processor = DownsamplingImageProcessor(size: CGSize(width: 12, height: 12))

    var body: some View {
        VStack(spacing: 10) {
            KFImage(source: selection.source)
                .placeholder { Color.gray }
                .setProcessor(processor)
                .scaleFactor(displayScale)
                .resizable()
                .scaledToFill()
                .frame(width: 84, height: 84)
                .clipped()

            Text(report)
            Button("Inspect image") {
                let options: KingfisherOptionsInfo = [.processor(processor), .scaleFactor(displayScale)]
                if let key = selection.source?.cacheKey,
                   let image = ImageCache.default.retrieveImageInMemoryCache(forKey: key, options: options),
                   let pixels = image.cgImage {
                    report = "\(pixels.width) × \(pixels.height) pixels"
                } else {
                    report = "Image unavailable"
                }
            }
            Button("Load delayed cover") { select(.delayed) }
            Button("Load provider cover") { select(.provider) }
            Button("Return to network cover") { select(.network) }
        }
        .padding(.top, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func select(_ cover: Cover) {
        selection = cover
        report = "No cached image selected"
    }
}

private enum Cover {
    case network, delayed, provider

    var source: Source? {
        switch self {
        case .network, .delayed:
            let path = self == .network ? "cover" : "delayed"
            return URL(string: "https://covers.pilotclaw.test/\(path)").map { .network($0) }
        case .provider:
            return Data(base64Encoded: providerImage).map {
                .provider(RawImageDataProvider(data: $0, cacheKey: "local-cover"))
            }
        }
    }
}

private let providerImage = "iVBORw0KGgoAAAANSUhEUgAAAEgAAAAwCAYAAACynDzrAAAAc0lEQVR4nO3QMQ3AQAwAscyv8gfbpYWRe8mDCXjemUk5z1eyHyJIkCBBJYEUQYIECarYDxEkSJCgkkCKIEGCBFXshwgSJEhQSSBFkCBBgir2QwQJEiSoJJAiSJAgQRX7IYIECRJUEkgRJEiQoIr9EEF3B/1d4H3tMW7w2gAAAABJRU5ErkJggg=="
