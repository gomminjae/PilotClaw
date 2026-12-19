import SwiftUI
import UIKit

@main
struct ScrollBackingApp: App {
    var body: some Scene {
        WindowGroup { ScrollBackingScreen() }
    }
}

private struct ScrollBackingScreen: View {
    @State private var mounted = true
    @State private var expanded = false
    @State private var disabled = false
    @State private var shortContent = false
    @State private var report = "Waiting for UIKit"
    @State private var probe = MainActor.assumeIsolated { ScrollProbe() }

    var body: some View {
        let probe = probe
        VStack(spacing: 8) {
            Text(report)
            HStack {
                Button("Inspect UIKit") { report = MainActor.assumeIsolated { probe.report } }
                Button(expanded ? "Contract" : "Expand") { expanded.toggle() }
                Button(mounted ? "Unmount" : "Remount") {
                    if mounted { MainActor.assumeIsolated { probe.rememberOuter() } }
                    mounted.toggle()
                }
            }
            HStack {
                Button(disabled ? "Enable SwiftUI" : "Disable SwiftUI") { disabled.toggle() }
                Button("Toggle UIKit") { MainActor.assumeIsolated { probe.toggleUIKitScrolling() } }
                Button("Jump") { MainActor.assumeIsolated { probe.scroll(to: 80, animated: false) } }
            }
            HStack {
                Button("Animate") { MainActor.assumeIsolated { probe.scroll(to: 28, animated: true) } }
                Button(shortContent ? "Grow content" : "Shrink content") { shortContent.toggle() }
            }
            if mounted {
                ScrollView {
                    VStack(spacing: 0) {
                        Text("Outer content").frame(height: 24)
                            .background(ScrollMarker(probe: probe, inner: false).frame(width: 0, height: 0))
                        ScrollView(.horizontal) {
                            HStack(spacing: 0) {
                                Text("Inner start").frame(width: 105)
                                    .background(ScrollMarker(probe: probe, inner: true).frame(width: 0, height: 0))
                                Color.blue.frame(width: 150)
                                Text("Inner end").frame(width: 105)
                            }
                            .frame(height: 48)
                        }
                        .frame(width: 216, height: 48)
                        .scrollDisabled(false)
                        if !shortContent {
                            Color.green.frame(width: 240, height: 156)
                            Button("Bottom action") { report = "Bottom action tapped" }.frame(height: 32)
                        }
                    }
                    .frame(width: 240)
                }
                .frame(width: 240, height: expanded ? 148 : 112)
                .scrollDisabled(disabled)
            }
        }
    }
}

@MainActor
private final class ScrollProbe: NSObject, UIScrollViewDelegate {
    private weak var outer: UIScrollView?
    private weak var inner: UIScrollView?
    private var initialOuter: UIScrollView?
    private var retired: UIScrollView?
    private var scrollEvents = 0

    func observe(_ scroll: UIScrollView, inner isInner: Bool) {
        if isInner {
            guard inner !== scroll else { return }
            inner = scroll
        } else {
            guard outer !== scroll else { return }
            outer = scroll
            if initialOuter == nil { initialOuter = scroll }
        }
        scroll.delegate = self
        let role = isInner ? "inner" : "outer"
        print("SCROLL_BACKING mounted \(role) \(dimensions(scroll))")
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        scrollEvents += 1
    }

    func rememberOuter() { retired = outer }

    func toggleUIKitScrolling() {
        if let outer { outer.isScrollEnabled.toggle() }
    }

    func scroll(to y: CGFloat, animated: Bool) {
        outer?.setContentOffset(CGPoint(x: 0, y: y), animated: animated)
    }

    private func dimensions(_ scroll: UIScrollView) -> String {
        "\(Int(scroll.bounds.width))x\(Int(scroll.bounds.height)) / \(Int(scroll.contentSize.width))x\(Int(scroll.contentSize.height))"
    }

    var report: String {
        let retiredIsDetached = retired.map { $0.window == nil && $0.superview == nil } ?? false
        guard let outer, let inner, outer.window != nil, inner.window === outer.window else {
            return retiredIsDetached ? "UIKit detached" : "Waiting for UIKit"
        }
        let nested = inner.isDescendant(of: outer) && outer.clipsToBounds && inner.clipsToBounds
        let scrollState = "\(outer.isScrollEnabled ? "on" : "off")/\(inner.isScrollEnabled ? "on" : "off")"
        let identity = outer === initialOuter ? "original" : retiredIsDetached && retired !== outer ? "new" : "replaced"
        let events = scrollEvents > 0 ? "delegate" : "idle"
        return "\(dimensions(outer)) @\(Int(outer.contentOffset.y.rounded())),\(Int(inner.contentOffset.x.rounded())) \(scrollState) \(nested ? "nested" : "separate") \(events) \(identity)"
    }
}

private struct ScrollMarker: UIViewControllerRepresentable {
    let probe: ScrollProbe
    let inner: Bool

    func makeUIViewController(context: Context) -> MarkerController {
        let marker = MarkerController()
        marker.probe = probe
        marker.inner = inner
        return marker
    }

    func updateUIViewController(_ marker: MarkerController, context: Context) {}
}

private final class MarkerController: UIViewController {
    weak var probe: ScrollProbe?
    var inner = false

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        observeAncestor()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        observeAncestor()
    }

    private func observeAncestor() {
        var ancestor = view.superview
        while let current = ancestor {
            if let scroll = current as? UIScrollView, scroll.window != nil, scroll.contentSize != .zero {
                probe?.observe(scroll, inner: inner)
                return
            }
            ancestor = current.superview
        }
    }
}
