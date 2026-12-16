#if os(WASI)
import Foundation

struct HTTPRequest: Encodable {
    let id: UInt32
    let url: String
}

@MainActor
package enum PreviewHTTP {
    private struct Transfer {
        let url: String
        let receipt: CheckedContinuation<Data, any Error>
    }

    private static var nextID: UInt32 = 1
    private static var transfers: [UInt32: Transfer] = [:]

    package static func data(from url: URL) async throws -> Data {
        try Task.checkCancellation()
        guard nextID < .max else { throw URLError(.resourceUnavailable) }
        let id = nextID
        nextID += 1
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { receipt in
                if Task.isCancelled {
                    receipt.resume(throwing: CancellationError())
                } else {
                    transfers[id] = Transfer(url: url.absoluteString, receipt: receipt)
                }
            }
        } onCancel: {
            Task { @MainActor in
                transfers.removeValue(forKey: id)?.receipt.resume(throwing: CancellationError())
            }
        }
    }

    static func requests() -> [HTTPRequest]? {
        guard !transfers.isEmpty else { return nil }
        return transfers.keys.sorted().compactMap { id in
            transfers[id].map { HTTPRequest(id: id, url: $0.url) }
        }
    }

    fileprivate static func finish(_ id: UInt32, status: UInt32, length: UInt32) {
        guard let transfer = transfers.removeValue(forKey: id) else { return }
        do {
            switch status {
            case 0:
                guard length <= 32 * 1024 * 1024,
                      let bytes = try readInput(length: Int(length)) else {
                    throw URLError(.badServerResponse)
                }
                transfer.receipt.resume(returning: bytes)
            case 2: throw URLError(.dataLengthExceedsMaximum)
            case 3: throw URLError(.unsupportedURL)
            default: throw URLError(.resourceUnavailable)
            }
        } catch {
            transfer.receipt.resume(throwing: error)
        }
    }
}

@c(pilotclaw_app_resolve_http)
public func resolvePreviewHTTP(_ id: UInt32, _ status: UInt32, _ length: UInt32) {
    MainActor.assumeIsolated {
        PreviewHTTP.finish(id, status: status, length: length)
    }
}
#endif
