import SwiftUI
import WebKit

#if os(WASI)
private typealias NavigationDecision = (WKNavigationActionPolicy) -> Void
#else
private typealias NavigationDecision = @MainActor @Sendable (WKNavigationActionPolicy) -> Void
#endif

@main
struct WebKitApp: App {
    var body: some Scene {
        WindowGroup("HTML in SwiftUI") { HTMLScreen() }
    }
}

@MainActor
private struct HTMLScreen {
    @State private var condensed = false
    @State private var height: CGFloat = 1
    @State private var requestedLink = ""

    nonisolated init() {}

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Button("Shorten document") { condensed = true }
                HTMLDocument(condensed: condensed, height: $height, requestedLink: $requestedLink)
                    .frame(width: 270, height: height)
                Text("After the document")
                Text(requestedLink)
            }
        }
    }
}

#if os(WASI)
extension HTMLScreen: @preconcurrency View {}
#else
extension HTMLScreen: View {}
#endif

private struct HTMLDocument: UIViewRepresentable {
    let condensed: Bool
    @Binding var height: CGFloat
    @Binding var requestedLink: String
    static let world = WKContentWorld.world(name: "Preview")

    func makeCoordinator() -> Coordinator {
        Coordinator(height: $height, requestedLink: $requestedLink)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let controller = configuration.userContentController
        controller.add(context.coordinator, contentWorld: Self.world, name: "height")
        controller.addUserScript(WKUserScript(source: """
            const measure = () => window.webkit.messageHandlers.height.postMessage(document.body.offsetHeight);
            new ResizeObserver(measure).observe(document.body);
            measure();
            """, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Self.world))
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.scrollView.isScrollEnabled = false
        view.navigationDelegate = context.coordinator
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.height = $height
        coordinator.requestedLink = $requestedLink
        guard coordinator.lastCondensed != condensed else { return }
        coordinator.lastCondensed = condensed
        let sections = condensed ? "" : "<p>First paragraph</p><p>Second paragraph</p><p>Third paragraph</p>"
        view.loadHTMLString("""
            <!doctype html><head><style>
            body { margin: 0; font: 16px/24px sans-serif }
            h1 { margin: 0; font-size: 20px; line-height: 28px }
            p { margin: 0; line-height: 30px }
            .document-ready h1 { color: rgb(24, 80, 136) }
            </style></head>
            <body><h1>Rendered HTML</h1>\(sections)
            <a href="https://example.invalid/details">Read details</a>
            <script>document.querySelector("h1").textContent = "Page script executed";</script>
            </body>
            """, baseURL: nil)
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.stopLoading()
        view.configuration.userContentController.removeScriptMessageHandler(forName: "height", contentWorld: world)
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var height: Binding<CGFloat>
        var requestedLink: Binding<String>
        var lastCondensed: Bool?

        init(height: Binding<CGFloat>, requestedLink: Binding<String>) {
            self.height = height
            self.requestedLink = requestedLink
        }

        func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
            view.callAsyncJavaScript("document.body.className = className;",
                                     arguments: ["className": "document-ready"],
                                     in: nil, in: HTMLDocument.world, completionHandler: nil)
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            if let value = message.body as? Double, value.isFinite, value > 0 {
                height.wrappedValue = value
            }
        }

        func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping NavigationDecision) {
            if action.navigationType == .linkActivated, let url = action.request.url {
                requestedLink.wrappedValue = "Requested \(url.path)"
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)
            }
        }
    }
}
