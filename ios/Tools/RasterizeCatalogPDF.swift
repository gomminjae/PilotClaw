import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

private struct RasterizationError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

private func render(_ input: URL, to output: URL, scale: CGFloat) throws -> CGSize {
    guard let document = CGPDFDocument(input as CFURL), document.numberOfPages == 1,
          let page = document.page(at: 1) else {
        throw RasterizationError("Use a readable single-page PDF for the image set.")
    }
    let crop = page.getBoxRect(.cropBox).intersection(page.getBoxRect(.mediaBox))
    let swapped = page.rotationAngle % 180 != 0
    let size = swapped ? CGSize(width: crop.height, height: crop.width) : crop.size
    let width = (size.width * scale).rounded(.up)
    let height = (size.height * scale).rounded(.up)
    guard width.isFinite, height.isFinite, width > 0, height > 0,
          width <= 8192, height <= 8192, width * height * 4 <= 128 * 1024 * 1024 else {
        throw RasterizationError("PDF image bounds exceed the preview texture limits.")
    }
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: Int(width), height: Int(height),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw RasterizationError("Could not create the PDF image bitmap.")
    }
    context.clear(CGRect(x: 0, y: 0, width: width, height: height))
    // The page transform can reduce a page to fit. Apply the pixel scale separately.
    context.translateBy(x: 0, y: height - size.height * scale)
    context.scaleBy(x: scale, y: scale)
    let target = CGRect(origin: .zero, size: size)
    context.clip(to: target)
    context.concatenate(page.getDrawingTransform(.cropBox, rect: target, rotate: 0, preserveAspectRatio: true))
    context.drawPDFPage(page)
    guard let image = context.makeImage(),
          let writer = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw RasterizationError("Could not create the PNG for the PDF image.")
    }
    CGImageDestinationAddImage(writer, image, nil)
    guard CGImageDestinationFinalize(writer) else {
        throw RasterizationError("Could not write the PNG for the PDF image.")
    }
    return size
}

do {
    guard CommandLine.arguments.count == 4,
          let scale = Int(CommandLine.arguments[3]), (1...3).contains(scale) else {
        throw RasterizationError("Expected input PDF, output PNG, and display scale.")
    }
    let size = try render(URL(fileURLWithPath: CommandLine.arguments[1]),
                          to: URL(fileURLWithPath: CommandLine.arguments[2]), scale: CGFloat(scale))
    FileHandle.standardOutput.write(try JSONEncoder().encode([size.width, size.height]))
} catch {
    let text = (error as? RasterizationError)?.message ?? String(describing: error)
    FileHandle.standardError.write(Data(text.utf8))
    exit(EXIT_FAILURE)
}
