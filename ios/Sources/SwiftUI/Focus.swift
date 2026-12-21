#if os(WASI)
import SwiftOpenUI

@MainActor
struct PreviewFocusBinding {
    let focused: Bool
    let update: @MainActor (Bool) -> Void

    init<Value>(_ state: FocusState<Value>, matching value: Value) {
        focused = state.wrappedValue == value
        update = { focused in
            if focused {
                state.storage.setValue(value)
            } else if state.wrappedValue == value {
                state.storage.setValue(state.storage.defaultValue)
            }
        }
    }
}

@MainActor
protocol PreviewFocusModifier {
    var focusContent: any View { get }
    var previewFocusBinding: PreviewFocusBinding { get }
}

extension FocusedView: PreviewFocusModifier {
    var focusContent: any View { content }
    var previewFocusBinding: PreviewFocusBinding { PreviewFocusBinding(focusState, matching: true) }
}

extension FocusedEqualsView: PreviewFocusModifier {
    var focusContent: any View { content }
    var previewFocusBinding: PreviewFocusBinding { PreviewFocusBinding(focusState, matching: .some(value)) }
}
#endif
