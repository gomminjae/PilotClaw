import Foundation
import SwiftUI

@main
struct AsyncImagesApp: App {
    var body: some Scene {
        WindowGroup("Remote images") { Covers() }
    }
}

private struct Covers: View {
    @State private var address: String? = "cover"

    private var url: URL? {
        address.flatMap { URL(string: "https://covers.pilotclaw.test/\($0)") }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 16) {
                AsyncImage(url: url, scale: 2, transaction: Transaction(animation: .linear(duration: 0.1))) { phase in
                    VStack(spacing: 0) {
                        if let image = phase.image {
                            thumbnail(image)
                            Text("Cover loaded")
                        } else if phase.error != nil {
                            thumbnailPlaceholder
                            Text("Cover unavailable")
                        } else {
                            thumbnailPlaceholder
                            Text("Cover waiting")
                        }
                    }
                }
                AsyncImage(url: url, scale: 2) { image in
                    image.frame(width: 80, height: 80)
                } placeholder: {
                    thumbnailPlaceholder
                }
            }
            Button("Load delayed cover") { address = "delayed" }
            Button("Load missing cover") { address = "missing" }
            Button("Load invalid cover") { address = "invalid" }
            Button("Load PNG cover") { address = "png" }
            Button("Clear cover") { address = nil }
            Button("Load JPEG cover") { address = "cover" }
        }
        .padding(.top, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func thumbnail(_ image: Image) -> some View {
        image.resizable().scaledToFill().frame(width: 80, height: 80).clipped()
    }

    private var thumbnailPlaceholder: some View {
        Color.gray.frame(width: 80, height: 80)
    }
}
