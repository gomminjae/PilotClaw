#if os(WASI)
import CoreGraphics
import PilotClawRuntime
import Synchronization

@MainActor
public final class UIScreen {
    public static let main = UIScreen()

    public var bounds: CGRect { CGRect(origin: .zero, size: Preview.viewportSize) }
    public var scale: CGFloat { CGFloat(PreviewPreferences.displayScale) }

    private init() {}
}

public final class UIImage: Sendable {
    public enum Orientation: Int, Sendable {
        case up, down, left, right, upMirrored, downMirrored, leftMirrored, rightMirrored

        fileprivate var exif: UInt8 {
            switch self {
            case .up: 1
            case .upMirrored: 2
            case .down: 3
            case .downMirrored: 4
            case .leftMirrored: 5
            case .right: 6
            case .rightMirrored: 7
            case .left: 8
            }
        }

        fileprivate init(exif: UInt8) {
            self = [Self.up, .upMirrored, .down, .downMirrored, .leftMirrored, .right, .rightMirrored, .left]
                .first(where: { $0.exif == exif }) ?? .up
        }
    }

    private let path: Mutex<String?>
    public let cgImage: CGImage?
    public let size: CGSize
    public let scale: CGFloat
    public let imageOrientation: Orientation

    package var previewPath: String {
        path.withLock { path in
            if let path { return path }
            guard let bitmap = cgImage?.encode(orientation: imageOrientation.exif) else {
                return PreviewBitmaps.invalidReference
            }
            let reference = PreviewBitmaps.reference(bitmap.data, width: bitmap.width,
                                                      height: bitmap.height, scale: Double(scale))
            path = reference
            return reference
        }
    }

    public init?(named name: String) {
        guard let asset = PreviewImages.image(named: name) else { return nil }
        path = Mutex(asset.path)
        cgImage = nil
        size = CGSize(width: asset.width, height: asset.height)
        scale = CGFloat(asset.scale ?? 1)
        imageOrientation = .up
    }

    public convenience init?(data: Data) {
        self.init(data: data, scale: 1)
    }

    public convenience init?(data: Data, scale: CGFloat) {
        guard let decoded = CGImage.decode(data) else { return nil }
        self.init(cgImage: decoded, scale: scale, orientation: Orientation(exif: decoded.sourceOrientation))
    }

    public convenience init(cgImage: CGImage) {
        self.init(cgImage: cgImage, scale: 1, orientation: .up)
    }

    public init(cgImage: CGImage, scale: CGFloat, orientation: Orientation) {
        self.cgImage = cgImage
        imageOrientation = orientation
        path = Mutex(nil)
        let longest = CGFloat(max(cgImage.width, cgImage.height))
        let scale = scale > 0 && scale.isFinite && (longest / scale).isFinite ? scale : 1
        self.scale = scale
        if orientation.exif >= 5 {
            size = CGSize(width: CGFloat(cgImage.height) / scale, height: CGFloat(cgImage.width) / scale)
        } else {
            size = CGSize(width: CGFloat(cgImage.width) / scale, height: CGFloat(cgImage.height) / scale)
        }
    }

    public func pngData() -> Data? {
        cgImage?.encode(orientation: imageOrientation.exif)?.data
    }

    public func jpegData(compressionQuality: CGFloat) -> Data? {
        guard compressionQuality.isFinite else { return nil }
        let quality = max(1, UInt8((min(max(compressionQuality, 0), 1) * 100).rounded()))
        return cgImage?.encode(orientation: imageOrientation.exif, jpegQuality: quality)?.data
    }
}

open class UIImageView: UIView {
    open var image: UIImage? {
        didSet { setNeedsLayout() }
    }

    public required init() {
        super.init()
        isUserInteractionEnabled = false
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
    }

    public convenience init(image: UIImage?) {
        self.init(frame: CGRect(origin: .zero, size: image?.size ?? .zero))
        self.image = image
    }

    func imageFrame(for image: UIImage, inside frame: CGRect) -> CGRect {
        switch contentMode {
        case .scaleToFill, .redraw:
            return frame
        case .scaleAspectFit, .scaleAspectFill:
            let horizontal = frame.width / image.size.width
            let vertical = frame.height / image.size.height
            let scale = contentMode == .scaleAspectFit ? min(horizontal, vertical) : max(horizontal, vertical)
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            return CGRect(
                x: frame.midX - size.width / 2, y: frame.midY - size.height / 2,
                width: size.width, height: size.height
            )
        default:
            let x: CGFloat
            let y: CGFloat
            switch contentMode {
            case .left, .topLeft, .bottomLeft: x = frame.minX
            case .right, .topRight, .bottomRight: x = frame.maxX - image.size.width
            default: x = frame.midX - image.size.width / 2
            }
            switch contentMode {
            case .top, .topLeft, .topRight: y = frame.minY
            case .bottom, .bottomLeft, .bottomRight: y = frame.maxY - image.size.height
            default: y = frame.midY - image.size.height / 2
            }
            return CGRect(origin: CGPoint(x: x, y: y), size: image.size)
        }
    }
}
#endif
