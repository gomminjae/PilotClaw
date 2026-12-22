#if os(WASI)
import Foundation

@MainActor
open class UINavigationItem: NSObject {
    open var title: String? { didSet { owner?.navigationController?.updateNavigationBar() } }
    open var backButtonTitle: String? { didSet { owner?.navigationController?.updateNavigationBar() } }
    open var hidesBackButton = false { didSet { owner?.navigationController?.updateNavigationBar() } }
    open var searchController: UISearchController? {
        didSet {
            guard oldValue !== searchController else { return }
            oldValue?.searchBar.endPreviewEditing()
            owner?.navigationController?.updateNavigationBar()
        }
    }
    open var hidesSearchBarWhenScrolling = true
    weak var owner: UIViewController?

    public init(title: String) {
        self.title = title
        super.init()
    }

    open func setHidesBackButton(_ hidesBackButton: Bool, animated: Bool) {
        self.hidesBackButton = hidesBackButton
    }
}

open class UINavigationBar: UIView {
    open private(set) var items: [UINavigationItem]?
    open var topItem: UINavigationItem? { items?.last }
    open var backItem: UINavigationItem? { items?.dropLast().last }

    private let heading = UILabel()
    private let backButton = UIButton(type: .system)
    private var searchBar: UISearchBar?
    private let titleHeight: CGFloat = 44
    private let searchHeight: CGFloat = 44

    var preferredHeight: CGFloat { titleHeight + (searchBar == nil ? 0 : searchHeight) }

    func configure(_ items: [UINavigationItem], onBack: @escaping () -> Void) {
        if heading.superview == nil {
            backgroundColor = .systemBackground
            heading.font = .systemFont(ofSize: 17, weight: .semibold)
            addSubview(heading)
            backButton.addAction(UIAction { _ in onBack() }, for: .touchUpInside)
            addSubview(backButton)
        }
        let nextSearchBar = items.last?.searchController.flatMap {
            $0.searchResultsController == nil ? $0.searchBar : nil
        }
        if searchBar !== nextSearchBar {
            searchBar?.removeFromSuperview()
            searchBar = nextSearchBar
            if let searchBar { addSubview(searchBar) }
        }
        self.items = items
        heading.text = topItem?.title
        backButton.isHidden = backItem == nil || topItem?.hidesBackButton == true
        let backTitle = backItem?.backButtonTitle ?? backItem?.title
        backButton.setTitle(backTitle?.isEmpty == false ? backTitle : "Back", for: .normal)
        setNeedsLayout()
    }

    open override func layoutSubviews() {
        super.layoutSubviews()
        let height = min(titleHeight, bounds.height)
        let backWidth = backButton.isHidden ? 0 : min(96, bounds.width / 3)
        backButton.frame = CGRect(x: 0, y: 0, width: backWidth, height: height)
        heading.frame = CGRect(x: backWidth + 16, y: 0, width: max(0, bounds.width - backWidth - 24), height: height)
        searchBar?.frame = CGRect(x: 0, y: height, width: bounds.width, height: bounds.height - height)
    }

    func endSearchEditing() { searchBar?.endPreviewEditing() }
}

open class UINavigationController: UIViewController {
    public let navigationBar = UINavigationBar()
    private let contentView = UIView()
    private var stack: [UIViewController] = []
    private weak var displayedController: UIViewController?

    open var viewControllers: [UIViewController] {
        get { stack }
        set { setViewControllers(newValue, animated: false) }
    }
    open var topViewController: UIViewController? { stack.last }
    open var visibleViewController: UIViewController? { presentedViewController ?? topViewController }
    open var isNavigationBarHidden: Bool {
        get { navigationBar.isHidden }
        set { setNavigationBarHidden(newValue, animated: false) }
    }

    public convenience init(rootViewController: UIViewController) {
        self.init(nibName: nil, bundle: nil)
        setViewControllers([rootViewController], animated: false)
    }

    open override func loadView() {
        view = UIView()
        view.addSubview(contentView)
        view.addSubview(navigationBar)
        updateNavigationBar()
        showTopController()
    }

    open override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let barHeight: CGFloat = navigationBar.isHidden ? 0 : min(navigationBar.preferredHeight, view.bounds.height)
        navigationBar.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: barHeight)
        contentView.frame = CGRect(x: 0, y: barHeight, width: view.bounds.width, height: view.bounds.height - barHeight)
        displayedController?.viewIfLoaded?.frame = contentView.bounds
    }

    open func setNavigationBarHidden(_ hidden: Bool, animated: Bool) {
        if hidden { navigationBar.endSearchEditing() }
        navigationBar.isHidden = hidden
        viewIfLoaded?.setNeedsLayout()
    }

    open func setViewControllers(_ viewControllers: [UIViewController], animated: Bool) {
        guard stack != viewControllers, Set(viewControllers).count == viewControllers.count,
              viewControllers.allSatisfy({ !isContained(in: $0) && ($0.parent == nil || $0.parent === self) }) else { return }
        let removed = stack.filter { !viewControllers.contains($0) }
        stack = viewControllers
        for controller in removed where controller.parent === self {
            controller.navigationItem.searchController?.searchBar.endPreviewEditing()
            controller.willMove(toParent: nil)
            controller.viewIfLoaded?.removeFromSuperview()
            controller.removeFromParent()
        }
        for controller in viewControllers where controller.parent !== self {
            addChild(controller)
            if controller.parent === self { controller.didMove(toParent: self) }
        }
        guard isViewLoaded else { return }
        updateNavigationBar()
        showTopController()
    }

    open func pushViewController(_ viewController: UIViewController, animated: Bool) {
        setViewControllers(stack + [viewController], animated: animated)
    }

    @discardableResult
    open func popViewController(animated: Bool) -> UIViewController? {
        guard stack.count > 1, let top = topViewController else { return nil }
        setViewControllers(Array(stack.dropLast()), animated: animated)
        return top
    }

    @discardableResult
    open func popToRootViewController(animated: Bool) -> [UIViewController]? {
        guard let root = stack.first else { return nil }
        return popToViewController(root, animated: animated)
    }

    @discardableResult
    open func popToViewController(_ viewController: UIViewController, animated: Bool) -> [UIViewController]? {
        guard let index = stack.firstIndex(of: viewController), index < stack.count - 1 else { return nil }
        let popped = Array(stack[(index + 1)...])
        setViewControllers(Array(stack[...index]), animated: animated)
        return popped
    }

    func updateNavigationBar() {
        guard isViewLoaded else { return }
        navigationBar.configure(stack.map(\.navigationItem)) { [weak self] in
            self?.popViewController(animated: true)
        }
    }

    private func showTopController() {
        let top = topViewController
        guard displayedController !== top else { return }
        displayedController?.viewIfLoaded?.removeFromSuperview()
        displayedController = top
        if let top {
            let child: UIView = top.view
            child.frame = contentView.bounds
            contentView.addSubview(child)
        }
        viewIfLoaded?.setNeedsLayout()
    }
}
#endif
