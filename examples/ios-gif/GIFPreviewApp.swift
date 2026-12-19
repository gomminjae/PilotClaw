import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UIKit

@main
struct GIFPreviewApp: App {
    var body: some Scene {
        WindowGroup("Bundled GIF") { GIFPreview() }
    }
}

private struct GIFPreview: View {
    @State private var mode: PlaybackMode = .loop
    @State private var playback = Playback()
    @State private var status = ""

    var body: some View {
        VStack(spacing: 8) {
            if let sequence = GIFSequence.bundled {
                GIFImage(sequence: sequence, mode: mode, playback: playback)
                    .frame(width: 96, height: 96)
                Text(sequence.timing)
                Button("Stop") { mode = .stopped }
                Button("Loop") { mode = .loop }
                Button("Play twice") { mode = .twice }
                Button("Check playback") {
                    MainActor.assumeIsolated {
                        status = playback.view?.isAnimating == true ? "Animating" : "Stopped"
                    }
                }
                Text(status)
            } else {
                Text("GIF unavailable")
            }
        }
        .padding(.top, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private enum PlaybackMode { case loop, twice, stopped }

@MainActor
private final class Playback {
    weak var view: UIImageView?
    var mode: PlaybackMode?

    nonisolated init() {}
}

private struct GIFImage: UIViewRepresentable {
    let sequence: GIFSequence
    let mode: PlaybackMode
    let playback: Playback

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.animationImages = sequence.images
        view.animationDuration = sequence.duration
        playback.view = view
        playback.mode = nil
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        guard playback.mode != mode else { return }
        playback.mode = mode
        switch mode {
        case .stopped: view.stopAnimating()
        case .loop, .twice:
            view.animationRepeatCount = mode == .twice ? 2 : 0
            view.startAnimating()
        }
    }
}

private struct GIFSequence: Sendable {
    let images: [UIImage]
    let duration: TimeInterval
    let timing: String

    static let bundled: Self? = {
        let main = Bundle.main
        guard let frameworkURL = main.url(forResource: "PreviewFrames", withExtension: "framework", subdirectory: "Frameworks")
                ?? main.url(forResource: "PreviewFrames", withExtension: "framework"),
              let bundle = Bundle(url: frameworkURL),
              let url = bundle.url(forResource: "Sequence", withExtension: "gif"),
              let data = try? Data(contentsOf: url),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }

        var images: [UIImage] = []
        var duration = 0.0
        var timing: [String] = []
        for index in 0..<CGImageSourceGetCount(source) {
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { return nil }
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let raw = gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double
            let clamped = gif?[kCGImagePropertyGIFDelayTime] as? Double
            duration += raw ?? clamped ?? 0.1
            images.append(UIImage(cgImage: image))
            timing.append("\(milliseconds(raw))/\(milliseconds(clamped))")
        }
        return Self(images: images, duration: duration, timing: timing.joined(separator: " "))
    }()

    private static func milliseconds(_ delay: Double?) -> String {
        delay.map { String(Int(($0 * 1000).rounded())) } ?? "–"
    }
}
