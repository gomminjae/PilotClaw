#if os(WASI)
import Foundation
import SwiftUI
import UIKit

public struct KFImage {
    private struct Request: Hashable, Sendable {
        let source: Source
        let processor: String
        let scale: CGFloat
    }

    private struct LoadedImage {
        let request: Request
        let image: UIImage
    }

    @State private var loaded: LoadedImage?
    private let source: Source?
    private var options = KingfisherParsedOptionsInfo()
    private var placeholderView: @MainActor () -> AnyView = { AnyView(Color.clear) }
    private var isResizable = false
    private var contentMode: ContentMode?

    public init(source: Source?) {
        self.source = source
    }

    public init(_ url: URL?) {
        self.init(source: url.map { .network($0) })
    }

    @MainActor @ViewBuilder public var body: some View {
        let request = source.map { Request(source: $0, processor: options.processor.identifier, scale: options.scaleFactor) }
        Group {
            if let request, let image = image(for: request) {
                picture(image)
            } else {
                placeholderView()
            }
        }
        .task(id: request) { @MainActor in
            if let request { await load(request) }
        }
    }

    public func placeholder<Placeholder: View>(
        @ViewBuilder _ view: @escaping @MainActor () -> Placeholder
    ) -> Self {
        var copy = self
        copy.placeholderView = { AnyView(view()) }
        return copy
    }

    public func setProcessor(_ processor: any ImageProcessor) -> Self {
        var copy = self
        copy.options.processor = processor
        return copy
    }

    public func scaleFactor(_ scale: CGFloat) -> Self {
        var copy = self
        copy.options.scaleFactor = scale.isFinite && scale > 0 ? scale : 1
        return copy
    }

    public func resizable() -> Self {
        var copy = self
        copy.isResizable = true
        return copy
    }

    public func scaledToFit() -> Self {
        var copy = self
        copy.contentMode = .fit
        return copy
    }

    public func scaledToFill() -> Self {
        var copy = self
        copy.contentMode = .fill
        return copy
    }

    private func image(for request: Request) -> UIImage? {
        if let loaded, loaded.request == request { return loaded.image }
        return ImageCache.default.image(for: request.source.cacheKey, options: options)
    }

    @MainActor @ViewBuilder
    private func picture(_ bitmap: UIImage) -> some View {
        let original = Image(uiImage: bitmap)
        let image = isResizable ? original.resizable() : original
        if let contentMode {
            image.aspectRatio(contentMode: contentMode)
        } else {
            image
        }
    }

    @MainActor private func load(_ request: Request) async {
        if let cached = image(for: request) {
            loaded = LoadedImage(request: request, image: cached)
            return
        }
        do {
            let bytes = try await request.source.load()
            try Task.checkCancellation()
            guard let bitmap = options.processor.process(item: .data(bytes), options: options) else { return }
            ImageCache.default.store(bitmap, for: request.source.cacheKey, options: options)
            loaded = LoadedImage(request: request, image: bitmap)
        } catch {
            // Keep the placeholder when the image cannot be loaded.
        }
    }
}
extension KFImage: @preconcurrency View {}
#endif
