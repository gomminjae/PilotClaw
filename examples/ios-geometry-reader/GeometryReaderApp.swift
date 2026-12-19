import Foundation
import SwiftUI

@main
struct GeometryReaderApp: App {
    var body: some Scene {
        WindowGroup("Geometry Reader") { GeometryExample() }
    }
}

struct GeometryExample: View {
    @State private var wide = false
    @State private var visible = true
    @State private var backgroundFrame = CGRect.zero

    var body: some View {
        GeometryReader { _ in
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Button("Resize") { wide.toggle() }
                    Button(visible ? "Unmount" : "Remount") { visible.toggle() }
                }
                .frame(height: 32, alignment: .leading)

                if visible {
                    GeometryReader { proxy in
                        VStack(alignment: .leading, spacing: 0) {
                            report("Outer", proxy).frame(height: 24, alignment: .topLeading)
                            ReaderCounter().frame(height: 24, alignment: .leading)
                            GeometryReader { report("Inner", $0).fixedSize() }
                                .frame(width: 52, height: 16)
                                .padding(.leading, 7)
                                .padding(.top, 5)
                        }
                    }
                    .frame(width: wide ? 180 : 140, height: 80)
                    .padding(10)
                    .frame(width: 240, height: 100, alignment: .trailing)
                } else {
                    Color.clear.frame(width: 240, height: 100)
                }

                Text("Background \(Int(backgroundFrame.width))x\(Int(backgroundFrame.height))")
                    .frame(width: 154, height: 22, alignment: .leading)
                    .background(
                        GeometryReader { proxy in
                            Color.clear
                                .onAppear { backgroundFrame = proxy.frame(in: .global) }
                                .onChange(of: proxy.frame(in: .global)) { _, frame in backgroundFrame = frame }
                        }
                    )

                GeometryReader { proxy in report("Ideal", proxy).fixedSize() }
                    .fixedSize()
                    .frame(width: 160, height: 22, alignment: .topLeading)

                #if os(WASI)
                verticalScroll
                #else
                ScrollViewReader { scroll in
                    verticalScroll.task {
                        guard CommandLine.arguments.contains("--geometry-audit") else { return }
                        try? await Task.sleep(for: .milliseconds(400))
                        wide = true
                        try? await Task.sleep(for: .milliseconds(300))
                        scroll.scrollTo("end", anchor: .bottom)
                        try? await Task.sleep(for: .milliseconds(300))
                        visible = false
                        try? await Task.sleep(for: .milliseconds(300))
                        visible = true
                    }
                }
                #endif

                horizontalScroll
            }
            .padding(.leading, 16)
            .padding(.top, 16)
        }
    }

    private var verticalScroll: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                GeometryReader { proxy in report("Scroll", proxy).fixedSize() }
                Color.clear.frame(height: 160).id("end")
            }
        }
        .frame(width: 240, height: 68)
    }

    @ViewBuilder
    private var horizontalScroll: some View {
        let scroll = ScrollView(.horizontal) {
            GeometryReader { proxy in report("Horizontal", proxy).fixedSize() }
        }
        .frame(width: 240, height: 24, alignment: .topLeading)
        #if os(WASI)
        scroll.environment(\.safeAreaInsets, EdgeInsets(top: 6))
        #else
        scroll
        #endif
    }

    private func report(_ name: String, _ proxy: GeometryProxy) -> some View {
        let frame = proxy.frame(in: .global)
        let local = proxy.frame(in: .local)
        let message = "\(name) \(Int(proxy.size.width))x\(Int(proxy.size.height)) @\(Int(frame.minX)),\(Int(frame.minY))"
        let text = Text(name == "Horizontal" ? "\(message) inset \(Int(proxy.safeAreaInsets.top))" : message)
        #if os(WASI)
        return local == CGRect(origin: .zero, size: proxy.size) ? text : Text("Invalid local frame")
        #else
        let details = "\(message) local=\(local) safeTop=\(proxy.safeAreaInsets.top)"
        return text
            .onAppear { record(details) }
            .onChange(of: details) { _, newValue in record(newValue) }
            .onDisappear { record("unmount \(name)") }
        #endif
    }

    #if !os(WASI)
    private func record(_ details: String) {
        guard CommandLine.arguments.contains("--geometry-audit") else { return }
        FileHandle.standardOutput.write(Data("GEOMETRY \(details)\n".utf8))
    }
    #endif
}

private struct ReaderCounter: View {
    @State private var count = 0

    var body: some View {
        Button("Child count \(count)") { count += 1 }
    }
}
