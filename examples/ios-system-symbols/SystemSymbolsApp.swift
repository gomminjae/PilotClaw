import SwiftUI

@main
struct SystemSymbolsApp: App {
    var body: some Scene {
        WindowGroup("Trail guide") { TrailGuide() }
    }
}

private struct TrailGuide: View {
    @State private var showsDetail = false
    @State private var favorite = false

    private let blue = Color(red: 0, green: 0.35, blue: 0.8)
    private let red = Color(red: 0.8, green: 0, blue: 0.2)
    private let orange = Color(red: 0.8, green: 0.35, blue: 0)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if showsDetail {
                Button("Back to trails") { showsDetail = false }
                Text("Riverside trail").font(.title2)
                Text("Easy · 2 km")
                Button {
                    favorite.toggle()
                } label: {
                    Label(favorite ? "Remove favorite" : "Add favorite",
                          systemImage: favorite ? "heart.fill" : "heart")
                        .imageScale(.large)
                        .foregroundStyle(red)
                }
                .buttonStyle(.plain)
            } else {
                Text("Trail guide").font(.title2)
                Button {
                    showsDetail = true
                } label: {
                    HStack(spacing: 12) {
                        Text("Riverside trail")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .imageScale(.small)
                            .font(.system(size: 34))
                            .foregroundStyle(blue)
                    }
                    .frame(width: 256, height: 44)
                }
                .buttonStyle(.plain)
                HStack(spacing: 8) {
                    Image(systemName: "trail.conditions")
                        .resizable().scaledToFit()
                        .frame(width: 28, height: 28)
                        .foregroundColor(orange)
                        .accessibilityAddTraits(.isImage)
                        .accessibilityLabel("Unknown conditions")
                    Text("Conditions unavailable")
                }
            }
        }
        .frame(width: 256, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Color.black)
        .background(Color.white)
    }
}
