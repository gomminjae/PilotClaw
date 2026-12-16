import Foundation
import CoreGraphics
import ImageIO
import SwiftUI
import UIKit

@main
struct ImageIOApp: App {
    var body: some Scene {
        WindowGroup("In-memory images") { BitmapPreview() }
    }
}

private struct BitmapPreview: View {
    @State private var selection: Format = .thumbnail

    var body: some View {
        VStack(spacing: 12) {
            if let image = selectedImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 84, height: 84)
                    .clipped()
                    .background(Color.blue)
                Text("\(Int(image.size.width)) × \(Int(image.size.height)) points")
            } else {
                Text("Image unavailable")
            }
            Button("Show thumbnail") { selection = .thumbnail }
            Button("Show rotated JPEG") { selection = .jpeg }
            Button("Show invalid image") { selection = .invalid }
        }
        .padding(.top, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private enum Format {
        case thumbnail, jpeg, invalid
    }

    private var selectedImage: UIImage? {
        switch selection {
        case .thumbnail:
            guard let bytes = Data(base64Encoded: png),
                  let source = CGImageSourceCreateWithData(bytes as CFData, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 36
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                return nil
            }
            return UIImage(cgImage: image, scale: 2, orientation: .up)
        case .jpeg:
            return Data(base64Encoded: jpeg).flatMap { UIImage(data: $0, scale: 2) }
        case .invalid:
            return UIImage(data: Data([1, 2, 3]))
        }
    }
}

private let png = "iVBORw0KGgoAAAANSUhEUgAAAEgAAAAwCAYAAACynDzrAAAAc0lEQVR4nO3QMQ3AQAwAscyv8gfbpYWRe8mDCXjemUk5z1eyHyJIkCBBJYEUQYIECarYDxEkSJCgkkCKIEGCBFXshwgSJEhQSSBFkCBBgir2QwQJEiSoJJAiSJAgQRX7IYIECRJUEkgRJEiQoIr9EEF3B/1d4H3tMW7w2gAAAABJRU5ErkJggg=="
private let jpeg = "/9j/4AAQSkZJRgABAQAAAQABAAD/4QAiRXhpZgAATU0AKgAAAAgAAQESAAMAAAABAAYAAAAAAAD/2wBDAAIBAQIBAQICAgICAgICAwUDAwMDAwYEBAMFBwYHBwcGBwcICQsJCAgKCAcHCg0KCgsMDAwMBwkODw0MDgsMDAz/2wBDAQICAgMDAwYDAwYMCAcIDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAz/wAARCAAYADADASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD5Looor+Yz/bgK+4K+H6+4K+Z4i/5d/P8AQ/xx/a0/80r/ANz3/umFFFFfMn+OJ8P0UUV+mH/Y4FfcFFFfM8Rf8u/n+h/jj+1p/wCaV/7nv/dMKKKK+ZP8cT//2Q=="
