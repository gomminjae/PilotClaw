#if os(WASI)
@_exported import UIKit
import Foundation
import PilotClawRuntime

public struct WKContentWorld: Hashable, Sendable {
    let name: String
    public static func world(name: String) -> Self { Self(name: name) }
}

public enum WKUserScriptInjectionTime: Sendable {
    case atDocumentStart, atDocumentEnd
}

public final class WKUserScript: Sendable {
    let script: WebScript

    public init(source: String, injectionTime: WKUserScriptInjectionTime, forMainFrameOnly: Bool, in contentWorld: WKContentWorld) {
        script = WebScript(source: source, world: contentWorld.name, atStart: injectionTime == .atDocumentStart)
    }
}

@MainActor
public protocol WKScriptMessageHandler: AnyObject {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage)
}

public struct WKFrameInfo {
    public let isMainFrame: Bool
}

public struct WKScriptMessage {
    public let name: String
    public let body: Any
    public let frameInfo = WKFrameInfo(isMainFrame: true)
}

@MainActor
public final class WKUserContentController {
    fileprivate var handlers: [String: [String: any WKScriptMessageHandler]] = [:]
    fileprivate var scripts: [WebScript] = []

    public init() {}

    public func add(_ handler: any WKScriptMessageHandler, contentWorld: WKContentWorld, name: String) {
        handlers[contentWorld.name, default: [:]][name] = handler
    }

    public func removeScriptMessageHandler(forName name: String, contentWorld: WKContentWorld) {
        handlers[contentWorld.name]?.removeValue(forKey: name)
    }

    public func addUserScript(_ userScript: WKUserScript) { scripts.append(userScript.script) }
}

@MainActor
public final class WKWebpagePreferences {
    public var allowsContentJavaScript = true
}

@MainActor
public final class WKWebViewConfiguration {
    public var userContentController = WKUserContentController()
    public var defaultWebpagePreferences = WKWebpagePreferences()
    public init() {}
}

public final class WKNavigation {}
public enum WKNavigationType { case linkActivated, other }
public enum WKNavigationActionPolicy { case cancel, allow }

public struct WKNavigationAction {
    public struct Request { public let url: URL? }

    public let navigationType: WKNavigationType
    public let request: Request
    public let targetFrame: WKFrameInfo?
}

@MainActor
public protocol WKNavigationDelegate: AnyObject {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!)
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void)
}

extension WKNavigationDelegate {
    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {}
    public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) { decisionHandler(.allow) }
}

open class WKWebView: UIView, PreviewWebView {
    public let configuration: WKWebViewConfiguration
    public let scrollView = UIScrollView(documentBacked: true)
    public weak var navigationDelegate: (any WKNavigationDelegate)?
    public private(set) var isLoading = false
    public private(set) var url: URL?
    private var generation: UInt32 = 0
    private var html: String?
    private var baseURL: URL?
    private var navigation: WKNavigation?
    private var nextCallID: UInt32 = 1
    private var calls: [WebCall] = []
    private var completions: [UInt32: @MainActor @Sendable (Result<Any, any Error>) -> Void] = [:]

    public init(frame: CGRect, configuration: WKWebViewConfiguration) {
        self.configuration = configuration
        super.init(frame: frame)
    }

    public required init() {
        configuration = WKWebViewConfiguration()
        super.init()
    }

    @discardableResult
    open func loadHTMLString(_ string: String, baseURL: URL?) -> WKNavigation? {
        stopLoading()
        generation &+= 1
        html = string
        self.baseURL = baseURL
        url = URL(string: "about:blank")
        isLoading = true
        let navigation = WKNavigation()
        self.navigation = navigation
        scrollView.resetPreviewScrollOffset()
        return navigation
    }

    open func stopLoading() {
        html = nil
        navigation = nil
        isLoading = false
        calls.removeAll()
        let pending = completions
        completions.removeAll()
        for completion in pending.values { completion(.failure(URLError(.cancelled))) }
    }

    open func callAsyncJavaScript(
        _ functionBody: String, arguments: [String: Any] = [:], in frame: WKFrameInfo? = nil,
        in contentWorld: WKContentWorld,
        completionHandler: (@MainActor @Sendable (Result<Any, any Error>) -> Void)? = nil
    ) {
        guard html != nil, frame?.isMainFrame != false,
              let bytes = try? JSONSerialization.data(withJSONObject: arguments) else {
            completionHandler?(.failure(URLError(.cannotParseResponse)))
            return
        }
        let id = nextCallID
        nextCallID &+= 1
        calls.append(WebCall(id: id, source: functionBody, world: contentWorld.name,
                             arguments: String(decoding: bytes, as: UTF8.self)))
        completions[id] = completionHandler
    }

    package func previewDocument() throws -> WebDocument? {
        guard let html else { return nil }
        guard !configuration.defaultWebpagePreferences.allowsContentJavaScript else {
            throw PreviewFailure("WKWebView previews require document JavaScript to be disabled.")
        }
        let controller = configuration.userContentController
        guard !controller.scripts.contains(where: { $0.atStart }) else {
            throw PreviewFailure("WKWebView previews support app scripts at document end.")
        }
        return WebDocument(generation: generation, html: html, baseURL: baseURL?.absoluteString,
                           scrollEnabled: scrollView.isScrollEnabled,
                           scrollPosition: scrollView.previewScrollPosition,
                           scripts: controller.scripts,
                           handlers: controller.handlers.mapValues { $0.keys.sorted() }, calls: calls)
    }

    package func handlePreviewEvent(_ event: WebEvent) {
        guard event.generation == generation, html != nil else { return }
        switch event.kind {
        case "scroll":
            guard let scroll = event.scroll else { return }
            scrollView.recordScrollOffset(CGPoint(x: scroll.x, y: scroll.y), revision: scroll.revision,
                                          programmatic: scroll.programmatic, finished: scroll.finished)
        case "ready":
            guard isLoading else { return }
            isLoading = false
            navigationDelegate?.webView(self, didFinish: navigation)
        case "message":
            let controller = configuration.userContentController
            guard let world = event.world, let name = event.name,
                  let handler = controller.handlers[world]?[name],
                  let body = event.body, let data = body.data(using: .utf8),
                  let value = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) else { return }
            handler.userContentController(controller, didReceive: WKScriptMessage(name: name, body: value))
        case "link":
            guard let body = event.body, let link = URL(string: body) else { return }
            let action = WKNavigationAction(navigationType: .linkActivated, request: .init(url: link),
                                            targetFrame: WKFrameInfo(isMainFrame: true))
            if let navigationDelegate {
                navigationDelegate.webView(self, decidePolicyFor: action) { policy in
                    if policy == .allow { Preview.openURL(link) }
                }
            } else {
                Preview.openURL(link)
            }
        case "result":
            guard let id = event.callID, calls.contains(where: { $0.id == id }) else { return }
            calls.removeAll { $0.id == id }
            guard let completion = completions.removeValue(forKey: id) else { return }
            if let error = event.error {
                completion(.failure(PreviewFailure(error)))
            } else if let body = event.body, let value = try? JSONSerialization.jsonObject(with: Data(body.utf8), options: .fragmentsAllowed) {
                completion(.success(value))
            } else {
                completion(.success(NSNull()))
            }
        default: break
        }
    }
}
#endif
