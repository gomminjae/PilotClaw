import SwiftUI

@main
struct SafeAreaApp: App {
    var body: some Scene {
        WindowGroup { SafeAreaScreen() }
    }
}

private struct SafeAreaScreen: View {
    @State private var showInsets = false
    @State private var showCover = false
    @State private var taps = 0

    private let backdrop = Color(red: 0, green: 0, blue: 1)
    private let main = Color(red: 1, green: 0, blue: 0)
    private let bar = Color(red: 0, green: 1, blue: 0)
    private let side = Color(red: 1, green: 1, blue: 0)

    var body: some View {
        ZStack {
            if showInsets {
                measuredContent
                    .ignoresSafeArea(.keyboard)
                    .safeAreaInset(edge: .bottom, alignment: .trailing, spacing: 7) {
                        bar.frame(width: 90, height: 30)
                            .onTapGesture { taps += 1 }
                    }
                    .safeAreaInset(edge: .leading, alignment: .bottom, spacing: -4.5) {
                        side.frame(width: 30, height: 90)
                    }
                    .safeAreaInset(edge: .top) {
                        bar.frame(height: 20)
                    }
            } else {
                measuredContent.ignoresSafeArea(edges: [.top, .trailing])
            }
        }
        .background { backdrop.edgesIgnoringSafeArea(.all) }
        .overlay {
            VStack(spacing: 6) {
                Button(showInsets ? "Show edges" : "Show insets") { showInsets.toggle() }
                Button("Show cover") { showCover = true }
                Text("Inset taps: \(taps)")
            }
        }
        .fullScreenCover(isPresented: $showCover) {
            Button("Dismiss cover") { showCover = false }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { Color.black.ignoresSafeArea(.container) }
        }
    }

    private var measuredContent: some View {
        GeometryReader { geometry in
            let bounds = geometry.frame(in: .global)
            let insets = geometry.safeAreaInsets
            Text("Frame \(Int(bounds.minX)),\(Int(bounds.minY)) \(Int(bounds.width))×\(Int(bounds.height))")
            Text("Insets \(Int(insets.top)),\(Int(insets.leading)),\(Int(insets.bottom)),\(Int(insets.trailing))")
                .padding(.top, 26)
        }
        .background { main }
    }
}
