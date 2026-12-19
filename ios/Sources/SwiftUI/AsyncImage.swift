#if os(WASI)
import Foundation
import PilotClawRuntime
import SwiftOpenUI

public struct Transaction {
    public var animation: Animation?
    public var disablesAnimations = false

    public init(animation: Animation? = nil) {
        self.animation = animation
    }
}

public enum AsyncImagePhase {
    case empty
    case success(Image)
    case failure(any Error)

    public var image: Image? {
        if case .success(let image) = self { return image }
        return nil
    }

    public var error: (any Error)? {
        if case .failure(let error) = self { return error }
        return nil
    }
}

@MainActor
protocol PreviewAsyncImage {
    @MainActor func previewContent() -> (view: any View, animation: Animation?)
}

public struct AsyncImage<Content: View>: View, PreviewAsyncImage {
    private let url: URL?
    private let scale: CGFloat
    private let transaction: Transaction
    private let makeContent: (AsyncImagePhase) -> any View

    public var body: Never { fatalError("AsyncImage is a primitive view") }

    public init(url: URL?, scale: CGFloat = 1, transaction: Transaction = Transaction(),
                @ViewBuilder content: @escaping (AsyncImagePhase) -> Content) {
        self.init(url: url, scale: scale, transaction: transaction, makeContent: content)
    }

    public init(url: URL?, scale: CGFloat = 1) where Content == Image {
        self.init(url: url, scale: scale, transaction: Transaction(), makeContent: { phase in
            if let image = phase.image { return image }
            return Color.gray.opacity(0.2)
        })
    }

    public init<Loaded: View, Placeholder: View>(
        url: URL?, scale: CGFloat = 1,
        @ViewBuilder content: @escaping (Image) -> Loaded,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) where Content == _ConditionalView<Loaded, Placeholder> {
        self.init(url: url, scale: scale, transaction: Transaction(), makeContent: { phase in
            if let image = phase.image { return content(image) }
            return placeholder()
        })
    }

    private init(url: URL?, scale: CGFloat, transaction: Transaction,
                 makeContent: @escaping (AsyncImagePhase) -> any View) {
        self.url = url
        self.scale = scale
        self.transaction = transaction
        self.makeContent = makeContent
    }

    @MainActor func previewContent() -> (view: any View, animation: Animation?) {
        let (state, changed) = PreviewRemoteImages.phase(url: url, scale: Double(scale))
        let phase: AsyncImagePhase
        switch state {
        case .empty: phase = .empty
        case .success(let path): phase = .success(Image(filePath: path))
        case .failure(let error): phase = .failure(error)
        }
        return (makeContent(phase), changed && !transaction.disablesAnimations ? transaction.animation : nil)
    }
}
#endif
