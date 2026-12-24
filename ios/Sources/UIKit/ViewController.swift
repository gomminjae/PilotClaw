#if os(WASI)
import Foundation

open class UIViewController: UIResponder, Hashable {
    open var title: String? {
        didSet {
            navigationItem.title = title
            tabBarController?.updateTabBar()
        }
    }
    private lazy var item: UINavigationItem = {
        let item = UINavigationItem(title: title ?? "")
        item.owner = self
        return item
    }()

    open var navigationItem: UINavigationItem { item }
    open var navigationController: UINavigationController? {
        (parent as? UINavigationController) ?? parent?.navigationController
    }
    open lazy var tabBarItem: UITabBarItem = {
        let item = UITabBarItem(title: nil, image: nil, tag: 0)
        item.owner = self
        return item
    }() {
        didSet {
            if oldValue.owner === self { oldValue.owner = nil }
            tabBarItem.owner = self
            tabBarController?.updateTabBar()
        }
    }
    open var tabBarController: UITabBarController? {
        (parent as? UITabBarController) ?? parent?.tabBarController
    }
    open var preferredContentSize = CGSize.zero {
        didSet { incomingPresentation?.hostWindow?.setNeedsLayout() }
    }
    private var loadedView: UIView?

    open var view: UIView! {
        get {
            loadViewIfNeeded()
            return loadedView
        }
        set {
            if loadedView?.owningViewController === self { loadedView?.owningViewController = nil }
            loadedView = newValue
            loadedView?.owningViewController = self
        }
    }

    open var viewIfLoaded: UIView? { loadedView }
    open var isViewLoaded: Bool { loadedView != nil }

    public override convenience init() { self.init(nibName: nil, bundle: nil) }

    public init(nibName nibNameOrNil: String?, bundle nibBundleOrNil: Bundle?) {
        super.init()
    }

    public required init?(coder: NSCoder) {
        super.init()
    }

    public nonisolated static func == (lhs: UIViewController, rhs: UIViewController) -> Bool { lhs === rhs }

    public nonisolated func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(self))
    }

    open func loadView() { view = UIView() }

    open func loadViewIfNeeded() {
        guard loadedView == nil else { return }
        loadView()
        if loadedView == nil { view = UIView() }
        viewDidLoad()
    }

    open func viewDidLoad() {}
    open func viewWillLayoutSubviews() {}
    open func viewDidLayoutSubviews() {}
    open func viewWillAppear(_ animated: Bool) {}
    open func viewDidAppear(_ animated: Bool) {}
    open func viewWillDisappear(_ animated: Bool) {}
    open func viewDidDisappear(_ animated: Bool) {}

    open private(set) weak var parent: UIViewController?
    open private(set) var children: [UIViewController] = []
    open private(set) var isMovingToParent = false
    open private(set) var isMovingFromParent = false

    open func addChild(_ childController: UIViewController) {
        guard childController.parent !== self, !isContained(in: childController),
              !childController.isMovingToParent, !childController.isMovingFromParent else { return }
        childController.removeFromParent()
        childController.parent = self
        childController.isMovingToParent = true
        childController.willMove(toParent: self)
        if childController.parent === self { children.append(childController) }
        childController.isMovingToParent = false
    }

    open func removeFromParent() {
        guard let parent, !isMovingFromParent else { return }
        isMovingFromParent = true
        parent.children.removeAll { $0 === self }
        self.parent = nil
        didMove(toParent: nil)
        isMovingFromParent = false
        notifyNavigationDismissal()
    }

    open func willMove(toParent parent: UIViewController?) {}
    open func didMove(toParent parent: UIViewController?) {}

    func isContained(in ancestor: UIViewController) -> Bool {
        self === ancestor || parent?.isContained(in: ancestor) == true
    }

    open var shouldAutomaticallyForwardAppearanceMethods: Bool { true }

    // The UIKitNavigationShim module uses these callbacks to drive presentation
    // from Swift state. The browser runtime owns the corresponding transitions.
    public var _UIKitNavigation_hasViewAppeared = false
    public var _UIKitNavigation_onViewAppear: [() -> Void] = []
    public var _UIKitNavigation_onDismiss: (() -> Void)?

    private struct AppearanceTransition {
        let appearing: Bool
        let animated: Bool
        var depth: Int
    }

    private var hasAppeared = false
    private var appearance: AppearanceTransition?
    private var forwardedAppearance: [UIViewController] = []
    var wantsAppearance: Bool { appearance?.appearing ?? hasAppeared }

    open func beginAppearanceTransition(_ isAppearing: Bool, animated: Bool) {
        let previous = appearance
        appearance = AppearanceTransition(appearing: isAppearing, animated: animated, depth: (previous?.depth ?? 0) + 1)
        guard previous?.appearing != isAppearing else { return }
        if isAppearing {
            loadViewIfNeeded()
            viewWillAppear(animated)
        } else {
            viewWillDisappear(animated)
        }
        guard shouldAutomaticallyForwardAppearanceMethods, let view = viewIfLoaded else { return }
        for child in children where child.viewIfLoaded?.isDescendant(of: view) == true {
            if child.beginHostedAppearance(isAppearing, animated: animated) {
                forwardedAppearance.append(child)
            }
        }
    }

    open func endAppearanceTransition() {
        guard var transition = appearance else { return }
        transition.depth -= 1
        if transition.depth > 0 {
            appearance = transition
            return
        }
        let children = forwardedAppearance
        forwardedAppearance.removeAll()
        appearance = nil
        hasAppeared = transition.appearing
        if transition.appearing {
            viewDidAppear(transition.animated)
            if !_UIKitNavigation_hasViewAppeared {
                _UIKitNavigation_hasViewAppeared = true
                let callbacks = _UIKitNavigation_onViewAppear
                _UIKitNavigation_onViewAppear.removeAll()
                for callback in callbacks { callback() }
            }
        } else {
            viewDidDisappear(transition.animated)
            if isBeingDismissed { notifyNavigationDismissal() }
        }
        for child in children { child.endAppearanceTransition() }
    }

    private func notifyNavigationDismissal() {
        let callback = _UIKitNavigation_onDismiss
        _UIKitNavigation_onDismiss = nil
        callback?()
    }

    @discardableResult
    func beginHostedAppearance(_ appearing: Bool, animated: Bool = false) -> Bool {
        guard wantsAppearance != appearing else { return false }
        // A change of direction replaces a pending automatic transition.
        let previousDepth = appearance?.depth
        beginAppearanceTransition(appearing, animated: animated)
        if let previousDepth { appearance?.depth = previousDepth }
        return true
    }

    weak var previewRootWindow: UIWindow?
    weak var incomingPresentation: UIPresentationController?
    weak var outgoingPresentation: UIPresentationController?
    private weak var preparedPresentation: UIPresentationController?
    private var preparedSheet: UISheetPresentationController?

    open var modalPresentationStyle: UIModalPresentationStyle {
        get { preferredPresentationStyle == .automatic ? .formSheet : preferredPresentationStyle }
        set {
            preferredPresentationStyle = newValue
            preparedPresentation = nil
            if modalPresentationStyle.usesSheetController { preparedSheet?.style = modalPresentationStyle }
        }
    }

    private var preferredPresentationStyle: UIModalPresentationStyle = .automatic

    open var presentedViewController: UIViewController? {
        outgoingPresentation?.presentedViewController ?? parent?.presentedViewController
    }

    open var presentingViewController: UIViewController? {
        incomingPresentation?.presenter ?? parent?.presentingViewController
    }

    open var isBeingPresented: Bool { incomingPresentation?.isPresenting == true }
    open internal(set) var isBeingDismissed = false

    open var presentationController: UIPresentationController? {
        if let incomingPresentation { return incomingPresentation }
        if let preparedSheet { return preparedSheet }
        if modalPresentationStyle.usesSheetController {
            let sheet = UISheetPresentationController(preparing: self)
            preparedSheet = sheet
            return sheet
        }
        if let preparedPresentation { return preparedPresentation }
        let presentation = UIPresentationController(presentedViewController: self, presenting: nil)
        preparedPresentation = presentation
        return presentation
    }

    open var sheetPresentationController: UISheetPresentationController? {
        presentationController as? UISheetPresentationController
    }

    open var activePresentationController: UIPresentationController? { incomingPresentation }

    func presentationControllerForPresenting() -> UIPresentationController? {
        if !modalPresentationStyle.usesSheetController { preparedSheet = nil }
        return presentationController
    }

    func beginPresentation(using presentation: UIPresentationController) {
        if presentation === preparedSheet { presentation.retainPresentedController(self) }
        incomingPresentation = presentation
        preparedSheet = nil
    }

    func clearPresentation() {
        incomingPresentation = nil
        preparedPresentation = nil
        preparedSheet = nil
    }

    open func present(_ viewControllerToPresent: UIViewController, animated: Bool, completion: (() -> Void)? = nil) {
        let window = viewIfLoaded?.window ?? previewRootWindow
        window?.schedulePresentation(from: self, of: viewControllerToPresent, animated: animated, completion: completion)
    }

    open func dismiss(animated: Bool, completion: (() -> Void)? = nil) {
        if let presentation = outgoingPresentation ?? incomingPresentation {
            presentation.hostWindow?.scheduleDismissal(of: presentation, animated: animated, completion: completion)
        } else {
            parent?.dismiss(animated: animated, completion: completion)
        }
    }
}
#endif
