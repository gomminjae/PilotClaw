import SwiftUI

@main
struct TemplateImagesApp: App {
    var body: some Scene {
        WindowGroup("SwiftUI template images") { TemplateImages() }
    }
}

struct TemplateImages: View {
    @State private var flipped = false

    private let background = Color(red: 40.0 / 255, green: 80.0 / 255, blue: 120.0 / 255)
    private let blue = Color(red: 0, green: 0, blue: 1)
    private let green = Color(red: 0, green: 1, blue: 0)

    var body: some View {
        let image = Image("template-mask")
        let template = image.renderingMode(.template)
        VStack(spacing: 12) {
            HStack(spacing: 16) {
                template.imageScale(.large).resizable()
                    .frame(width: 48, height: 24)
                Button {} label: {
                    image.resizable().renderingMode(.template).imageScale(.small)
                        .scaledToFit().frame(width: 48, height: 24)
                        .foregroundColor(flipped ? blue : green.opacity(0.5))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Hidden image button")
                .accessibilityHidden(true)
                template.renderingMode(.original).resizable()
                    .frame(width: 48, height: 24)
                template.renderingMode(nil).resizable()
                    .frame(width: 48, height: 24)
            }
            .foregroundStyle(flipped ? green : blue)

            HStack(spacing: 16) {
                template.frame(width: 48, height: 24)
                template.resizable().frame(width: 48, height: 24)
                    .foregroundStyle(blue.opacity(0))
                image.resizable().frame(width: 48, height: 24)
                    .foregroundStyle(blue)
                Spacer().frame(width: 48, height: 24)
            }

            Button("Change tint") { flipped.toggle() }
                .frame(width: 144, height: 44)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(background)
    }
}
