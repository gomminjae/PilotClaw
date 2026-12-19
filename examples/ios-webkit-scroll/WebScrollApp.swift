import UIKit
import WebKit

@main
final class WebScrollApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        window.rootViewController = WebScrollController()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class WebScrollController: UIViewController, UIScrollViewDelegate {
    private let web: WKWebView = {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        return WKWebView(frame: CGRect(x: 18, y: 158, width: 284, height: 280), configuration: configuration)
    }()
    private let offset = UILabel(frame: CGRect(x: 18, y: 120, width: 284, height: 30))
    private var lastOffset = CGPoint.zero
    private var callbacks = 0
    private var duplicates = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        do {
            let temporaryDelegate = NSObjectScrollDelegate()
            web.scrollView.delegate = temporaryDelegate
        }
        precondition(web.scrollView.delegate == nil)
        web.scrollView.delegate = self

        addButton("Next document", x: 18, y: 12) { $0.load(title: "New document") }
        addButton("Toggle scrolling", x: 164, y: 12) { $0.web.scrollView.isScrollEnabled.toggle() }
        addButton("Toggle mount", x: 18, y: 48) { $0.web.isHidden.toggle() }
        addButton("Go past bottom", x: 164, y: 48) { $0.web.scrollView.contentOffset = CGPoint(x: 0, y: 50_000) }
        addButton("Set offset to 320", x: 164, y: 84) {
            $0.web.scrollView.setContentOffset(CGPoint(x: 0, y: 320), animated: false)
        }
        let top = addButton("Back to top", x: 18, y: 84) { $0.web.scrollView.setContentOffset(.zero, animated: true) }
        top.isHidden = true
        self.top = top
        view.addSubview(offset)
        updateOffsetLabel()
        view.addSubview(web)
        load(title: "Long document")
    }

    private weak var top: UIButton?

    @discardableResult
    private func addButton(_ title: String, x: CGFloat, y: CGFloat,
                           action: @escaping @MainActor (WebScrollController) -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.frame = CGRect(x: x, y: y, width: 138, height: 32)
        button.setTitle(title, for: .normal)
        button.addAction(UIAction { [weak self] _ in
            if let self { action(self) }
        }, for: .touchUpInside)
        view.addSubview(button)
        return button
    }

    private func load(title: String) {
        let sections = (1...24).map { "<section>Section \($0)</section>" }.joined()
        web.loadHTMLString("""
            <!doctype html><meta name="viewport" content="width=device-width, initial-scale=1">
            <style>
            body { margin: 0; font: 16px sans-serif }
            h1, section { box-sizing: border-box; margin: 0; height: 80px; padding: 20px }
            section:nth-of-type(odd) { background: #eee }
            </style>
            <h1>\(title)</h1>\(sections)
            <script>document.querySelector('h1').textContent = 'Document script ran';</script>
            """, baseURL: nil)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        precondition(scrollView === web.scrollView)
        let position = scrollView.contentOffset
        if position == lastOffset { duplicates += 1 }
        lastOffset = position
        callbacks += 1
        top?.isHidden = position.y <= 200
        updateOffsetLabel()
    }

    private func updateOffsetLabel() {
        offset.text = "Offset \(Int(lastOffset.y)) · \(callbacks) changes · \(duplicates) repeats"
    }
}

private final class NSObjectScrollDelegate: NSObject, UIScrollViewDelegate {}
