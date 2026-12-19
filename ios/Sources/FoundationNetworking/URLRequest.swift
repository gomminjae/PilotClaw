#if os(WASI)
import Foundation

public struct URLRequest: Sendable {
    public var url: URL?
    public var httpBody: Data?

    private var method = "GET"

    public var httpMethod: String? {
        get { method }
        set {
            guard let newValue else {
                method = "GET"
                return
            }
            let uppercased = newValue.uppercased()
            switch uppercased {
            case "GET", "HEAD", "POST", "PUT", "PATCH", "DELETE", "CONNECT":
                method = uppercased
            default:
                method = newValue
            }
        }
    }

    var explicitTimeout: TimeInterval?

    public var timeoutInterval: TimeInterval {
        get { explicitTimeout ?? 60 }
        set { explicitTimeout = newValue }
    }

    private var headers: [String: String]?

    public var allHTTPHeaderFields: [String: String]? {
        get { headers }
        set {
            guard let newValue else { return }
            if headers == nil { headers = [:] }
            for (name, value) in newValue {
                setValue(value, forHTTPHeaderField: name)
            }
        }
    }

    public init(url: URL) {
        self.url = url
    }

    public init(url: URL, timeoutInterval: TimeInterval) {
        self.init(url: url)
        self.timeoutInterval = timeoutInterval
    }

    public func value(forHTTPHeaderField field: String) -> String? {
        guard let name = headerName(matching: field) else { return nil }
        return headers?[name]
    }

    public mutating func setValue(_ value: String?, forHTTPHeaderField field: String) {
        if headers == nil { headers = [:] }
        if let name = headerName(matching: field) { headers?.removeValue(forKey: name) }
        headers?[field] = value
    }

    public mutating func addValue(_ value: String, forHTTPHeaderField field: String) {
        let name = headerName(matching: field) ?? field
        let combined = headers?[name].map { $0 + "," + value } ?? value
        setValue(combined, forHTTPHeaderField: name)
    }

    private func headerName(matching field: String) -> String? {
        headers?.keys.first { $0.caseInsensitiveCompare(field) == .orderedSame }
    }
}
#endif
