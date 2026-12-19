#if os(WASI)
import Combine
import SwiftOpenUI
import UIKit

@MainActor
protocol PreviewAppDelegateAdaptor {
    var previewAppDelegate: any UIApplicationDelegate { get }
}

@MainActor @preconcurrency
@propertyWrapper
public struct UIApplicationDelegateAdaptor<DelegateType: UIApplicationDelegate>: PreviewAppDelegateAdaptor, Sendable {
    private let storage: Storage

    public init(_ delegateType: DelegateType.Type = DelegateType.self) {
        storage = Storage(delegateType.init())
    }

    @MainActor
    public var wrappedValue: DelegateType { storage.delegate }

    @MainActor
    var previewAppDelegate: any UIApplicationDelegate { wrappedValue }

    @MainActor
    private final class Storage {
        let delegate: DelegateType
        init(_ delegate: DelegateType) { self.delegate = delegate }
    }
}

extension UIApplicationDelegateAdaptor where DelegateType: Combine.ObservableObject {
    @MainActor
    public var projectedValue: Bindable<DelegateType> { Bindable(wrappedValue: wrappedValue) }
}
#endif
