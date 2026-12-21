#if os(WASI)
import SwiftOpenUI
import UIKit

public struct SubmitLabel: Sendable {
    let enterKeyHint: String

    public static let `return` = Self(enterKeyHint: "enter")
    public static let done = Self(enterKeyHint: "done")
    public static let go = Self(enterKeyHint: "go")
    public static let send = Self(enterKeyHint: "send")
    public static let search = Self(enterKeyHint: "search")
    public static let join = Self.go
    public static let route = Self.go
    public static let next = Self(enterKeyHint: "next")
    public static let `continue` = Self.next
}

private struct InputModeKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

private struct EnterKeyHintKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

extension EnvironmentValues {
    var previewInputMode: String? {
        get { self[InputModeKey.self] }
        set { self[InputModeKey.self] = newValue }
    }

    var previewEnterKeyHint: String? {
        get { self[EnterKeyHintKey.self] }
        set { self[EnterKeyHintKey.self] = newValue }
    }
}

extension View {
    public func keyboardType(_ type: UIKeyboardType) -> some View {
        let mode: String? = switch type {
        case .emailAddress: "email"
        case .URL: "url"
        case .numberPad, .asciiCapableNumberPad: "numeric"
        case .decimalPad: "decimal"
        case .phonePad: "tel"
        case .webSearch: "search"
        case .default, .asciiCapable, .namePhonePad, .numbersAndPunctuation, .twitter: nil
        }
        return environment(\.previewInputMode, mode)
    }

    public func submitLabel(_ label: SubmitLabel) -> some View {
        environment(\.previewEnterKeyHint, label.enterKeyHint)
    }

    public func submitScope(_ isBlocking: Bool = true) -> some View {
        SubmitScopeView(content: self, isBlocking: isBlocking)
    }
}

extension OnSubmitView: PreviewEnvironmentModifier {
    var environmentContent: any View { content }

    func applying(to environment: EnvironmentValues) -> EnvironmentValues {
        guard triggers == .text else { return environment }
        let inherited = environment.submitAction
        let submit = SubmitAction {
            inherited?()
            action()
        }
        return environment.setting(\.submitAction, to: submit)
    }
}

private struct SubmitScopeView<Content: View>: View, PreviewEnvironmentModifier {
    let content: Content
    let isBlocking: Bool

    var body: Never { fatalError("SubmitScopeView is a primitive view") }
    var environmentContent: any View { content }

    func applying(to environment: EnvironmentValues) -> EnvironmentValues {
        isBlocking ? environment.setting(\.submitAction, to: nil) : environment
    }
}
#endif
