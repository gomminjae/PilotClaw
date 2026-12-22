#if os(WASI)
import Foundation
import PilotClawRuntime

@MainActor
public protocol UISearchResultsUpdating: AnyObject {
    func updateSearchResults(for searchController: UISearchController)
}

open class UISearchController: UIViewController {
    private let resultsController: UIViewController?
    private let bar = UISearchBar()
    private let resultsHost = UIView()
    private var automaticallyShowsResults = true
    private var manuallyShowsResults = false

    open var searchResultsController: UIViewController? { resultsController }
    open var searchBar: UISearchBar { bar }
    open weak var searchResultsUpdater: (any UISearchResultsUpdating)?
    open var obscuresBackgroundDuringPresentation = false {
        didSet { bar.setNeedsLayout() }
    }
    open var isActive = false {
        didSet {
            if !isActive { bar.endPreviewEditing() }
            guard oldValue != isActive, resultsController != nil else { return }
            bar.setNeedsLayout()
            if isActive {
                updatePreviewResults()
            } else if bar.text?.isEmpty == false {
                bar.text = ""
            }
        }
    }
    open var automaticallyShowsSearchResultsController: Bool {
        get { automaticallyShowsResults }
        set {
            if automaticallyShowsResults, !newValue { manuallyShowsResults = showsSearchResultsController }
            automaticallyShowsResults = newValue
            bar.setNeedsLayout()
        }
    }
    open var showsSearchResultsController: Bool {
        get { automaticallyShowsResults ? bar.text?.isEmpty == false : manuallyShowsResults }
        set {
            manuallyShowsResults = newValue
            automaticallyShowsResults = false
            bar.setNeedsLayout()
        }
    }

    public init(searchResultsController: UIViewController?) {
        resultsController = searchResultsController
        super.init(nibName: nil, bundle: nil)
        bar.searchController = self
    }

    public override init(nibName nibNameOrNil: String?, bundle nibBundleOrNil: Bundle?) {
        resultsController = nil
        super.init(nibName: nibNameOrNil, bundle: nibBundleOrNil)
        bar.searchController = self
    }

    public required init?(coder: NSCoder) {
        resultsController = nil
        super.init(coder: coder)
        bar.searchController = self
    }

    fileprivate func updatePreviewResults() {
        bar.setNeedsLayout()
        searchResultsUpdater?.updateSearchResults(for: self)
    }

    fileprivate func beginPreviewEditing() {
        let updatesOnActivation = resultsController != nil && !isActive
        isActive = true
        if !updatesOnActivation { updatePreviewResults() }
    }

    func endPreviewNavigationSearch() {
        if resultsController != nil { isActive = false }
        bar.endPreviewEditing()
    }

    // The results remain contained for the life of the search controller, including when their view is hidden.
    func layoutPreviewPresentation(in frame: CGRect) -> Bool {
        guard let resultsController else { return false }
        let presentation: UIView = view
        presentation.frame = frame
        let needsContainment = resultsController.parent == nil
        if needsContainment { addChild(resultsController) }
        let showsResults = resultsController.parent === self && showsSearchResultsController
        resultsHost.isHidden = !showsResults
        resultsHost.frame = presentation.bounds
        presentation.backgroundColor = !showsResults && obscuresBackgroundDuringPresentation
            ? UIColor(red: 0, green: 0, blue: 0, alpha: 0.24) : nil
        if resultsHost.superview !== presentation {
            resultsHost.clipsToBounds = true
            presentation.addSubview(resultsHost)
        }
        if resultsController.parent === self {
            let results: UIView = resultsController.view
            results.frame = resultsHost.bounds
            if results.superview !== resultsHost { resultsHost.addSubview(results) }
            if needsContainment { resultsController.didMove(toParent: self) }
        }
        return showsResults
    }
}

open class UISearchBar: UIView {
    private let field = Field()
    private lazy var cancelButton: UIButton = {
        let button = UIButton(type: .system)
        button.setTitle("Cancel", for: .normal)
        button.addAction(UIAction { [weak self] _ in self?.searchController?.isActive = false }, for: .touchUpInside)
        addSubview(button)
        return button
    }()
    fileprivate weak var searchController: UISearchController?

    open var text: String? {
        get { field.text }
        set { field.text = newValue }
    }
    open var placeholder: String? {
        get { field.placeholder }
        set { field.placeholder = newValue }
    }
    open var isEnabled: Bool {
        get { field.isEnabled }
        set {
            field.isEnabled = newValue
            if !newValue { endPreviewEditing() }
        }
    }

    public required init() {
        super.init()
        addSubview(field)
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(field)
    }

    open override func layoutSubviews() {
        super.layoutSubviews()
        let inset = min(16, bounds.width / 2)
        let height = min(36, bounds.height)
        let showsCancel = searchController?.searchResultsController != nil && searchController?.isActive == true
        let cancelWidth = showsCancel ? min(70, bounds.width / 3) : 0
        if searchController?.searchResultsController != nil {
            cancelButton.isHidden = !showsCancel
            cancelButton.frame = CGRect(x: bounds.width - cancelWidth, y: 0, width: cancelWidth, height: height)
        }
        field.frame = CGRect(x: inset, y: 0, width: max(0, bounds.width - inset * 2 - cancelWidth), height: height)
    }

    func endPreviewEditing() { field.previewFocused = false }

    final class Field: UITextField {
        fileprivate var previewFocused = false
        private lazy var focusID = Preview.allocateViewID()
        private lazy var accessibilityID = Preview.allocateViewID()

        override var text: String? {
            didSet {
                if oldValue != text { (superview as? UISearchBar)?.searchController?.updatePreviewResults() }
            }
        }

        private func updateFocus(_ focused: Bool) {
            // A detached bar belongs to a covered navigation item. Keep its editing state for Back.
            guard let bar = superview as? UISearchBar, bar.superview != nil, previewFocused != focused else { return }
            previewFocused = focused
            if focused { bar.searchController?.beginPreviewEditing() }
        }

        func previewElement(id: UInt32, enabled: Bool, controls: inout [UInt32: Control]) -> Element {
            if enabled { controls[focusID] = .focus { [weak self] in self?.updateFocus($0) } }
            let focus = enabled ? InputFocus(id: focusID, focused: previewFocused, keepsFocusOnPointerTap: true) : nil
            let input = TextInputOptions(inputMode: "search", enterKeyHint: "search", submitAction: nil)
            let element = Element.textField(id: id, label: placeholder ?? "Search", value: text ?? "", enabled: enabled,
                                            accessibilityLabel: superview?.accessibilityLabel, input: input, inputFocus: focus)
            return .accessibility(id: accessibilityID, modifier: .searchField, child: element)
        }
    }
}
#endif
