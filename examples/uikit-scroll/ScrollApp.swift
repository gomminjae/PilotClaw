import UIKit

@main
final class ScrollApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 420))
        window.rootViewController = ScrollController()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class ScrollController: UIViewController, UIScrollViewDelegate {
    private let feed = UIScrollView(frame: .init(x: 20, y: 80, width: 280, height: 310))
    private let cards = UIScrollView(frame: .init(x: 12, y: 220, width: 256, height: 92))
    private let selection = UILabel(frame: .init(x: 20, y: 6, width: 280, height: 30))
    private let position = UILabel(frame: .init(x: 20, y: 392, width: 280, height: 28))

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        selection.text = "Browse cards"
        view.addSubview(selection)

        let reset = UIButton(type: .system)
        reset.frame = CGRect(x: 20, y: 36, width: 280, height: 38)
        reset.setTitle("Go to first card", for: .normal)
        reset.addAction(UIAction { [weak self] _ in
            self?.feed.setContentOffset(CGPoint(x: 0, y: 140), animated: false)
            self?.cards.setContentOffset(.zero, animated: true)
        }, for: .touchUpInside)
        view.addSubview(reset)

        feed.backgroundColor = .tertiarySystemGroupedBackground
        feed.contentSize = CGSize(width: 280, height: 750)
        feed.contentOffset = CGPoint(x: 0, y: 120)
        view.addSubview(feed)
        let title = UILabel(frame: .init(x: 12, y: 184, width: 256, height: 34))
        title.text = "Collection"
        feed.addSubview(title)

        cards.backgroundColor = .systemBackground
        cards.contentSize = CGSize(width: 900, height: 92)
        cards.contentOffset = CGPoint(x: 100, y: 0)
        feed.addSubview(cards)

        for number in 1...8 {
            let button = UIButton(type: .system)
            button.frame = CGRect(x: 10 + (number - 1) * 110, y: 22, width: 104, height: 48)
            button.setTitle("Card \(number)", for: .normal)
            button.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                let x = Int(cards.contentOffset.x.rounded())
                let y = Int(feed.contentOffset.y.rounded())
                selection.text = "Card \(number) at \(x), \(y)"
            }, for: .touchUpInside)
            cards.addSubview(button)
        }
        feed.delegate = self
        cards.delegate = self
        view.addSubview(position)
        updatePosition()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updatePosition()
    }

    private func updatePosition() {
        let x = Int(cards.contentOffset.x.rounded())
        let y = Int(feed.contentOffset.y.rounded())
        position.text = "Scroll offset \(x), \(y)"
    }
}
