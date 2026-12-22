#if os(WASI)
import Foundation

@MainActor
open class UITabBarItem: NSObject {
    open var title: String? { didSet { owner?.tabBarController?.updateTabBar() } }
    open var image: UIImage?
    open var selectedImage: UIImage?
    open var tag: Int
    weak var owner: UIViewController?

    public init(title: String?, image: UIImage?, tag: Int) {
        self.title = title
        self.image = image
        self.tag = tag
        super.init()
    }

    public convenience init(title: String?, image: UIImage?, selectedImage: UIImage?) {
        self.init(title: title, image: image, tag: 0)
        self.selectedImage = selectedImage
    }
}

@MainActor
public protocol UITabBarControllerDelegate: AnyObject {
    func tabBarController(_ tabBarController: UITabBarController, shouldSelect viewController: UIViewController) -> Bool
    func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController)
}

extension UITabBarControllerDelegate {
    public func tabBarController(_ tabBarController: UITabBarController, shouldSelect viewController: UIViewController) -> Bool { true }
    public func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {}
}

open class UITabBar: UIView {
    open private(set) var items: [UITabBarItem]?
    open private(set) var selectedItem: UITabBarItem?
    open override var isHidden: Bool { didSet { superview?.setNeedsLayout() } }

    private var buttons: [UIButton] = []

    func configure(items: [UITabBarItem]?, titles: [String], selection: Int?, onSelect: @escaping (Int) -> Void) {
        self.items = items
        selectedItem = selection.flatMap { items?[$0] }
        backgroundColor = .systemBackground
        while buttons.count > titles.count {
            buttons.removeLast().removeFromSuperview()
        }
        while buttons.count < titles.count {
            let index = buttons.count
            let button = UIButton(type: .system)
            button.addAction(UIAction { _ in onSelect(index) }, for: .touchUpInside)
            addSubview(button)
            buttons.append(button)
        }
        for (index, button) in buttons.enumerated() {
            button.backgroundColor = selection == index ? .systemGray4 : .systemBackground
            button.setTitle(titles[index], for: .normal)
        }
        setNeedsLayout()
    }

    open override func layoutSubviews() {
        super.layoutSubviews()
        guard !buttons.isEmpty else { return }
        let width = bounds.width / CGFloat(buttons.count)
        for (index, button) in buttons.enumerated() {
            button.frame = CGRect(x: CGFloat(index) * width, y: 0, width: width, height: bounds.height)
        }
    }
}

open class UITabBarController: UIViewController {
    public let tabBar = UITabBar()
    open weak var delegate: (any UITabBarControllerDelegate)?
    private let contentView = UIView()
    private var tabs: [UIViewController]?
    private var selection: Int?
    private weak var displayed: UIViewController?

    open var viewControllers: [UIViewController]? {
        get { tabs }
        set { setViewControllers(newValue, animated: false) }
    }

    open var selectedIndex: Int {
        get { selection ?? 0 }
        set {
            guard tabs?.indices.contains(newValue) == true else { return }
            select(newValue)
        }
    }

    open var selectedViewController: UIViewController? {
        get { selection.flatMap { tabs?[$0] } }
        set {
            guard let newValue else { select(nil); return }
            if let index = tabs?.firstIndex(of: newValue) { select(index) }
        }
    }

    open override func loadView() {
        view = UIView()
        view.addSubview(contentView)
        view.addSubview(tabBar)
        updateTabBar()
        showSelection()
    }

    open override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let height: CGFloat = tabBar.isHidden ? 0 : min(49, view.bounds.height)
        let contentHeight = view.bounds.height - height
        contentView.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: contentHeight)
        tabBar.frame = CGRect(x: 0, y: contentHeight, width: view.bounds.width, height: height)
        displayed?.viewIfLoaded?.frame = contentView.bounds
    }

    open func setViewControllers(_ viewControllers: [UIViewController]?, animated: Bool) {
        let next = viewControllers ?? []
        guard tabs != viewControllers, Set(next).count == next.count,
              next.allSatisfy({ !isContained(in: $0) && ($0.parent == nil || $0.parent === self) }) else { return }
        let previous = selectedViewController
        let removed = (tabs ?? []).filter { !next.contains($0) }
        tabs = viewControllers
        selection = previous.flatMap { next.firstIndex(of: $0) } ?? (next.isEmpty ? nil : 0)
        for controller in removed where controller.parent === self {
            controller.willMove(toParent: nil)
            controller.viewIfLoaded?.removeFromSuperview()
            controller.removeFromParent()
        }
        for controller in next where controller.parent !== self {
            addChild(controller)
            if controller.parent === self { controller.didMove(toParent: self) }
        }
        updateTabBar()
        showSelection()
    }

    func updateTabBar() {
        guard isViewLoaded else { return }
        let items = tabs?.map(\.tabBarItem)
        let titles = (tabs ?? []).enumerated().map { index, controller in
            controller.tabBarItem.title ?? controller.title ?? "Tab \(index + 1)"
        }
        tabBar.configure(items: items, titles: titles, selection: selection) { [weak self] index in
            guard let self, let tabs, tabs.indices.contains(index) else { return }
            let controller = tabs[index]
            let delegate = self.delegate
            guard delegate?.tabBarController(self, shouldSelect: controller) != false,
                  self.tabs?.indices.contains(index) == true, self.tabs?[index] === controller else { return }
            select(index)
            delegate?.tabBarController(self, didSelect: controller)
        }
    }

    private func select(_ index: Int?) {
        guard selection != index else { return }
        selection = index
        updateTabBar()
        showSelection()
    }

    private func showSelection() {
        guard isViewLoaded else { return }
        let next = selectedViewController
        guard displayed !== next else { return }
        displayed?.viewIfLoaded?.removeFromSuperview()
        displayed = next
        if let next {
            let child: UIView = next.view
            child.frame = contentView.bounds
            contentView.addSubview(child)
        }
        viewIfLoaded?.setNeedsLayout()
    }
}
#endif
