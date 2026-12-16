import SwiftUI

@main
struct ImagesApp: App {
    var body: some Scene {
        WindowGroup("SwiftUI images") { ImagePreview() }
    }
}

struct ImagePreview: View {
    @State private var showsJPEG = false

    var body: some View {
        VStack(spacing: 8) {
            Image(showsJPEG ? "opaque" : "transparent")
                .resizable()
                .scaledToFit()
                .frame(width: 96, height: 48)
                .background(Color(red: 0.16, green: 0.24, blue: 0.52))
            Button {
                showsJPEG.toggle()
            } label: {
                Text("Switch image")
                    .foregroundColor(.white)
                    .frame(width: 140, height: 44)
                    .contentShape(Rectangle())
            }
        }
    }
}
