import SwiftUI

@main
struct OpacityApp: App {
    var body: some Scene {
        WindowGroup { OpacityDemo() }
    }
}

private struct OpacityDemo: View {
    @State private var alpha = 1.0
    @State private var quickFade = false
    @State private var show = true
    @State private var detail = false
    @State private var hit = "None"

    private let blue = Color(red: 0, green: 0, blue: 1)
    private let red = Color(red: 1, green: 0, blue: 0)
    private let white = Color(red: 1, green: 1, blue: 1)
    private let fade = Animation.linear(duration: 1)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                swatch(blue, width: 60).opacity(0)
                swatch(blue, width: 60).opacity(1)
                swatch(blue, width: 60).opacity(0.5).opacity(0.5)
                ZStack(alignment: .leading) {
                    swatch(red, width: 80)
                    swatch(blue, width: 80).offset(x: 40)
                }
                .frame(width: 120, height: 48, alignment: .leading)
                .opacity(0.5)
            }
            HStack(spacing: 0) {
                swatch(blue, width: 64)
                    .opacity(alpha)
                    .animation(quickFade ? .linear(duration: 0.4) : fade, value: alpha)
                swatch(blue, width: 64).opacity(alpha)
                swatch(alpha == 1 ? red : blue, width: 64)
                    .animation(fade, value: alpha)
                    .opacity(alpha == 1 ? 1 : 0.5)
                swatch(blue, width: 64).opacity(alpha)
                    .animation(nil, value: alpha)
            }
            HStack(spacing: 0) {
                ZStack {
                    swatch(red, width: 80)
                    if show {
                        swatch(blue, width: 80).transition(.opacity)
                    }
                }
                .opacity(0.5)
                ZStack {
                    swatch(red, width: 80)
                    if show {
                        swatch(blue, width: 96).opacity(0.5)
                            .transition(.opacity)
                    }
                }
                .frame(width: 80, height: 48)
                .clipped()
            }
            HStack(spacing: 0) {
                Button("Fade") { alpha = 0 }
                Button("Retarget") {
                    quickFade = true
                    alpha = 0.25
                }
                Button("Reset") {
                    withAnimation(fade) {
                        quickFade = false
                        alpha = 1
                    }
                }
                Button("Toggle") { withAnimation(fade) { show.toggle() } }
                Button("Detail") { detail.toggle() }
            }
            .frame(height: 42)
            Text("Alpha: \(alpha), \(detail ? "detail" : "summary"), \(show ? "shown" : "hidden")")
                .frame(height: 24)
            ZStack {
                Button("Underlying") { hit = "Underlying" }
                Button("Transparent") { hit = "Transparent" }.opacity(0)
            }
            .frame(height: 36)
            ZStack {
                swatch(red, width: 100).onTapGesture { hit = "Lower gesture" }
                swatch(blue, width: 100).onTapGesture { hit = "Upper gesture" }.opacity(0.5)
            }
            Text("Hit: \(hit)").frame(height: 24)
            HStack(spacing: 0) {
                scrollSample.opacity(0)
                scrollSample.opacity(0.5)
            }
        }
        .frame(width: 320, height: 420, alignment: .top)
        .background(white)
    }

    private func swatch(_ color: Color, width: CGFloat) -> some View {
        Rectangle().fill(color).frame(width: width, height: 48)
    }

    private var scrollSample: some View {
        ScrollView {
            VStack(spacing: 0) {
                swatch(red, width: 100)
                swatch(blue, width: 100)
            }
        }
        .frame(width: 100, height: 48)
    }
}
