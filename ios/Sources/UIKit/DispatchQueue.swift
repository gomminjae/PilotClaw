#if os(WASI) && !canImport(Dispatch)
public struct DispatchQueue: Sendable {
    public static let main = DispatchQueue()
    private init() {}

    public func async(execute work: @escaping @MainActor @Sendable () -> Void) {
        Task { @MainActor in work() }
    }
}
#endif
