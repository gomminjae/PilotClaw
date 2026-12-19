import SwiftUI

@main
struct TransitionsApp: App {
    var body: some Scene {
        WindowGroup { TransitionDemo() }
    }
}

private struct TransitionDemo: View {
    private enum Visibility: Equatable { case shown, hidden }

    @State private var fade = true
    @State private var top = false
    @State private var topAnimationValue: Visibility?
    @State private var bottom = false
    @State private var horizontal = false
    @State private var suppressBottom = false
    @State private var hits = 0
    @State private var label = "Fade"

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                action("Fade") { withAnimation(.linear(duration: 1)) { fade.toggle() } }
                action("Plain") { fade.toggle() }
                action("Rename") { withAnimation(.linear(duration: 1)) { label = "Changed" } }
            }
            HStack(spacing: 4) {
                action("Top") { toggleTop() }
                action("Both") {
                    toggleTop()
                    fade.toggle()
                }
                action("Bottom") { withAnimation(.linear(duration: 1)) { bottom.toggle() } }
            }
            HStack(spacing: 4) {
                action("Suppress") {
                    withAnimation(.linear(duration: 1)) {
                        bottom.toggle()
                        suppressBottom.toggle()
                    }
                }
                action("Edges") { withAnimation(.linear(duration: 1)) { horizontal.toggle() } }
                action("Untracked") { top.toggle() }
            }
            HStack(spacing: 8) {
                VStack {
                    if fade {
                        target(label, color: .red)
                            .transition(.opacity)
                    }
                }
                .frame(width: 84, height: 72)
                ZStack {
                    animated(topAnimationValue, animation: .linear(duration: 0.5)) {
                        VStack {
                            if top {
                                target("Top target", color: .green)
                                    .transition(.move(edge: .top).combined(with: .opacity))
                            }
                        }
                    }
                    VStack {
                        if top {
                            Rectangle().fill(Color.blue).frame(width: 8, height: 8)
                                .transition(.opacity)
                        }
                    }
                    .frame(width: 84, height: 72, alignment: .bottomTrailing)
                }
                .frame(width: 84, height: 72)
                .clipped()
                .animation(.linear(duration: 1), value: topAnimationValue)
            }
            HStack(spacing: 8) {
                horizontalSlot("Leading", edge: .leading)
                horizontalSlot("Trailing", edge: .trailing)
                horizontalSlot("RTL leading", edge: .leading)
                    .environment(\.layoutDirection, .rightToLeft)
            }
            ScrollView {
                VStack(spacing: 0) {
                    Color.black.frame(width: 112, height: 46)
                    VStack {
                        if bottom {
                            target("Bottom target", color: .blue)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .frame(width: 112, height: 72)
                    Color.black.frame(width: 112, height: 88)
                }
                .animation(nil, value: suppressBottom)
            }
            .frame(width: 112, height: 72)
            Text("Hits: \(hits)").foregroundColor(.white)
        }
        .buttonStyle(.plain)
        .frame(width: 280, height: 372)
        .background(Color.black)
    }

    private func toggleTop() {
        top.toggle()
        topAnimationValue = topAnimationValue == nil ? .shown : nil
    }

    private func action(_ title: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(title)
                .foregroundColor(.white)
                .frame(width: 84, height: 28)
        }
    }

    private func animated<Value: Equatable, Content: View>(
        _ value: Value, animation: Animation?, @ViewBuilder content: () -> Content
    ) -> some View {
        content().animation(animation, value: value)
    }

    private func target(_ text: String, color: Color) -> some View {
        Button {
            hits += 1
        } label: {
            VStack(spacing: 2) {
                Text(text).font(.system(size: 13)).foregroundColor(.white)
                Rectangle().fill(Color.yellow).frame(width: 20, height: 4)
            }
            .frame(width: 76, height: 44)
            .background(color)
            .clipShape(Capsule())
        }
        .accessibilityLabel(text + " button")
    }

    private func horizontalSlot(_ title: String, edge: Edge) -> some View {
        VStack {
            if horizontal {
                target(title, color: .red)
                    .transition(.move(edge: edge))
            }
        }
        .frame(width: 84, height: 56)
        .clipped()
    }
}
