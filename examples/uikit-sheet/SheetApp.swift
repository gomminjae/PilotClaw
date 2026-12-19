import UIKit

@main
final class SheetApp: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SheetScene.self
        return configuration
    }
}

final class SheetScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        let root = SheetRootController()
        self.window = window
        window.rootViewController = root
        window.makeKeyAndVisible()
        #if !os(WASI)
        if ProcessInfo.processInfo.arguments.contains("--verify-sheet") {
            Task { await root.verifyOnSimulator() }
        }
        #endif
    }
}

private final class SheetRootController: UIViewController {
    private let status = UILabel()
    private var presentedSheet: PanelController?
    private var sheetAppearances = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        status.frame = CGRect(x: 24, y: 82, width: 290, height: 28)
        view.addSubview(status)
        addButton("Present page sheet", y: 124) { [weak self] in self?.show(.pageSheet) }
        addButton("Present form sheet", y: 172) { [weak self] in self?.show(.formSheet) }
        addButton("Present automatic sheet", y: 220) { [weak self] in self?.show(.automatic) }
    }

    private func addButton(_ title: String, y: CGFloat, action: @escaping () -> Void) {
        let button = makeButton(title, action: action)
        button.frame = CGRect(x: 24, y: y, width: 240, height: 42)
        view.addSubview(button)
    }

    private func show(_ style: UIModalPresentationStyle, completion: (() -> Void)? = nil) {
        let panel = PanelController()
        panel.modalPresentationStyle = style
        panel.preferredContentSize = CGSize(width: 460, height: 300)
        panel.configureDetents()
        panel.onDismiss = { [weak self, weak panel] in
            guard let self, let panel else { return }
            precondition(panel.appearances == 1 && panel.disappearances == 1)
            precondition(self.presentedViewController == nil && panel.presentingViewController == nil)
            precondition(panel.activePresentationController == nil)
            self.status.text = "Dismissed sheet \(self.sheetAppearances)"
            self.presentedSheet = nil
        }
        presentedSheet = panel
        present(panel, animated: false) { [weak self, weak panel] in
            guard let self, let panel else { return }
            precondition(panel.sheetPresentationController === panel.preparedSheet)
            precondition(panel.sheetPresentationController === panel.activePresentationController)
            precondition(panel.sheetPresentationController === panel.presentationController)
            precondition(panel.sheetPresentationController?.selectedDetentIdentifier == nil)
            precondition(panel.presentingViewController === self && panel.appearances == 1)
            precondition(panel.sheetPresentationController?.prefersPageSizing == (style == .pageSheet))
            self.sheetAppearances += 1
            completion?()
        }
    }

    #if !os(WASI)
    func verifyOnSimulator() async {
        do {
            try await Task.sleep(for: .seconds(1))
            for style: UIModalPresentationStyle in [.pageSheet, .formSheet, .automatic] {
                await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                    show(style) { done.resume() }
                }
                guard let panel = presentedSheet, let sheet = panel.sheetPresentationController else {
                    preconditionFailure("Expected an active sheet")
                }
                let initial = panel.view.bounds.height
                panel.select(.medium)
                try await Task.sleep(for: .milliseconds(300))
                let medium = panel.view.bounds.height
                panel.select(.large)
                try await Task.sleep(for: .milliseconds(300))
                precondition(panel.view.bounds.height > medium && medium > initial)
                panel.select(.init(rawValue: "unavailable"))
                try await Task.sleep(for: .milliseconds(300))
                precondition(abs(panel.view.bounds.height - initial) < 1)
                panel.select(PanelController.fixed)
                panel.growFixedDetent()
                try await Task.sleep(for: .milliseconds(500))
                precondition(abs(panel.view.bounds.height - initial - 36) < 1)
                precondition(panel.sheetPresentationController === sheet)
                await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                    panel.close { done.resume() }
                }
                precondition(panel.sheetPresentationController !== sheet && sheet.containerView == nil)
                precondition(panel.sheetPresentationController?.detents.map(\.identifier) == [.large])
            }
            precondition(status.text == "Dismissed sheet 3")
            FileHandle.standardError.write(Data("NATIVE SHEET FIXTURE PASSED\n".utf8))
        } catch {
            preconditionFailure("Sheet verification failed: \(error)")
        }
    }
    #endif
}

private final class PanelController: UIViewController {
    typealias Identifier = UISheetPresentationController.Detent.Identifier

    static let fixed = Identifier(rawValue: "fixed")
    private static let fraction = Identifier(rawValue: "fraction")
    private static let inactive = Identifier(rawValue: "inactive")
    private static let capped = Identifier(rawValue: "capped")

    private let geometry = UILabel()
    private let selection = UILabel()
    private var buttons: [UIButton] = []
    private var fixedHeight: CGFloat = 168
    private(set) weak var preparedSheet: UISheetPresentationController?
    private(set) var appearances = 0
    private(set) var disappearances = 0
    var onDismiss: (() -> Void)?

    func configureDetents() {
        guard let sheet = sheetPresentationController else { preconditionFailure("Expected a sheet controller") }
        preparedSheet = sheet
        precondition(sheet === presentationController && activePresentationController == nil && sheet.containerView == nil)
        precondition(sheet.detents.map(\.identifier) == [.large] && sheet.selectedDetentIdentifier == nil)
        sheet.detents = [
            .custom(identifier: Self.inactive) { _ in nil },
            .custom(identifier: Self.fixed) { [weak self] _ in self?.fixedHeight },
            .custom(identifier: Self.fraction) { $0.maximumDetentValue * 0.4 },
            .medium(),
            .large(),
            .custom(identifier: Self.capped) { $0.maximumDetentValue + 200 }
        ]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.addSubview(geometry)
        view.addSubview(selection)
        buttons = [
            makeButton("Medium") { [weak self] in self?.select(.medium) },
            makeButton("Large") { [weak self] in self?.select(.large) },
            makeButton("Fraction") { [weak self] in self?.select(Self.fraction) },
            makeButton("Fixed") { [weak self] in self?.select(Self.fixed) },
            makeButton("Grow fixed") { [weak self] in self?.growFixedDetent() },
            makeButton("Inactive") { [weak self] in self?.select(Self.inactive) },
            makeButton("Unknown") { [weak self] in self?.select(.init(rawValue: "unavailable")) },
            makeButton("Capped") { [weak self] in self?.select(Self.capped) },
            makeButton("Dismiss sheet") { [weak self] in self?.close() }
        ]
        for button in buttons { view.addSubview(button) }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = view.bounds.width
        geometry.frame = CGRect(x: 16, y: 8, width: max(0, width - 32), height: 24)
        selection.frame = CGRect(x: 16, y: 32, width: max(0, width - 32), height: 24)
        let column = max(0, (width - 24) / 3)
        for (index, button) in buttons.enumerated() {
            button.frame = CGRect(x: 12 + CGFloat(index % 3) * column, y: 56 + CGFloat(index / 3) * 33,
                                  width: column, height: 32)
        }
        geometry.text = "Panel \(Int(width.rounded())) x \(Int(view.bounds.height.rounded()))"
        selection.text = "Selection \(sheetPresentationController?.selectedDetentIdentifier?.rawValue ?? "nil")"
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        appearances += 1
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        disappearances += 1
    }

    func select(_ identifier: Identifier) {
        sheetPresentationController?.selectedDetentIdentifier = identifier
        view.setNeedsLayout()
    }

    func growFixedDetent() {
        guard let sheet = sheetPresentationController else { return }
        sheet.animateChanges {
            fixedHeight += 36
            sheet.selectedDetentIdentifier = Self.fixed
            sheet.invalidateDetents()
        }
        view.setNeedsLayout()
    }

    func close(completion: (() -> Void)? = nil) {
        let onDismiss = onDismiss
        dismiss(animated: false) {
            onDismiss?()
            completion?()
        }
    }
}

@MainActor
private func makeButton(_ title: String, action: @escaping () -> Void) -> UIButton {
    let button = UIButton(type: .system)
    button.setTitle(title, for: .normal)
    button.addAction(UIAction { _ in action() }, for: .touchUpInside)
    return button
}
