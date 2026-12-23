import UIKit

@main
final class ViewDropApp: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 440))
        window.rootViewController = DropScreen()
        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}

private final class DropScreen: UIViewController, UIDragInteractionDelegate, UIDropInteractionDelegate {
    private let notice = UILabel(frame: CGRect(x: 25, y: 18, width: 340, height: 34))
    private let source = UIView(frame: CGRect(x: 25, y: 76, width: 150, height: 70))
    private let copy = UIView(frame: CGRect(x: 213, y: 76, width: 152, height: 70))
    private let move = UIView(frame: CGRect(x: 213, y: 176, width: 152, height: 70))
    private let blocked = UIView(frame: CGRect(x: 213, y: 276, width: 152, height: 70))
    private let result = UILabel(frame: CGRect(x: 25, y: 367, width: 340, height: 34))
    private let neutral = UIColor(red: 0.88, green: 0.9, blue: 0.94, alpha: 1)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        notice.text = "Ready"
        result.text = "No drops"
        [notice, result].forEach(view.addSubview)
        for (card, title) in [(source, "Task"), (copy, "Copy here"), (move, "Move here"), (blocked, "Reject here")] {
            card.backgroundColor = neutral
            let label = UILabel(frame: CGRect(x: 10, y: 16, width: 132, height: 38))
            label.text = title
            card.addSubview(label)
            view.addSubview(card)
        }
        let drag = UIDragInteraction(delegate: self)
        drag.isEnabled = true
        source.addInteraction(drag)
        for target in [copy, move, blocked] { target.addInteraction(UIDropInteraction(delegate: self)) }
    }

    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: any UIDragSession) -> [UIDragItem] {
        let item = UIDragItem(itemProvider: NSItemProvider(object: "Task" as NSString))
        item.localObject = 7
        return [item]
    }

    func dragInteraction(_ interaction: UIDragInteraction, sessionWillBegin session: any UIDragSession) {
        notice.text = "Dragging"
    }

    func dragInteraction(_ interaction: UIDragInteraction, session: any UIDragSession, didEndWith operation: UIDropOperation) {
        switch operation {
        case .copy: notice.text = "Copied"
        case .move:
            notice.text = "Moved"
            source.removeFromSuperview()
        default: notice.text = "Cancelled"
        }
    }

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool {
        session.localDragSession != nil && session.canLoadObjects(ofClass: NSString.self)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: any UIDropSession) {
        interaction.view?.backgroundColor = UIColor(red: 0.43, green: 0.67, blue: 0.98, alpha: 1)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession) -> UIDropProposal {
        guard let target = interaction.view, target.bounds.contains(session.location(in: target)),
              target !== blocked else { return UIDropProposal(operation: .forbidden) }
        return UIDropProposal(operation: target === move && session.allowsMoveOperation ? .move : .copy)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: any UIDropSession) {
        interaction.view?.backgroundColor = neutral
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: any UIDropSession) {
        interaction.view?.backgroundColor = neutral
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {
        let kind = interaction.view === move ? "Moved" : "Copied"
        let identifier = session.items.first?.localObject as? Int
        _ = session.loadObjects(ofClass: NSString.self) { [weak self] objects in
            guard let title = objects.first, let identifier else { return }
            self?.result.text = "\(kind) \(title) \(identifier)"
        }
    }
}
