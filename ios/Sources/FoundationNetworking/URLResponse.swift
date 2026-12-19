#if os(WASI)
import Foundation

public class URLResponse: @unchecked Sendable {
    public let url: URL?
    public let mimeType: String?
    public let expectedContentLength: Int64
    public let textEncodingName: String?

    fileprivate init(url: URL, contentType: String?, contentLength: String?) {
        self.url = url
        let type = contentType?.split(separator: ";", omittingEmptySubsequences: false) ?? []
        let mime = type.first?.trimmingCharacters(in: .whitespaces).lowercased()
        mimeType = mime?.isEmpty == false ? mime : nil
        textEncodingName = type.dropFirst().reversed().lazy.compactMap { parameter -> String? in
            let parts = parameter.split(separator: "=", maxSplits: 1)
            guard parts.count == 2,
                  parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "charset" else { return nil }
            let value = parts[1].trimmingCharacters(in: .whitespaces).lowercased()
            return value.isEmpty ? nil : value
        }.first
        let length = contentLength.flatMap(Int64.init) ?? -1
        expectedContentLength = max(-1, length)
    }
}

public final class HTTPURLResponse: URLResponse, @unchecked Sendable {
    public let statusCode: Int
    private let headers: [String: String]

    public var allHeaderFields: [AnyHashable: Any] {
        Dictionary(uniqueKeysWithValues: headers.map { (AnyHashable($0.key), $0.value as Any) })
    }

    init(url: URL, statusCode: Int, headers: [String: String]) {
        self.statusCode = statusCode
        self.headers = headers
        super.init(url: url, contentType: headers["content-type"], contentLength: headers["content-length"])
    }

    public func value(forHTTPHeaderField field: String) -> String? {
        headers[field.lowercased()]
    }
}
#endif
