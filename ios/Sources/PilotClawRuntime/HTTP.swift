#if os(WASI)
import Foundation

struct HTTPRequest: Encodable {
    let id: UInt32
    let request: PreviewHTTP.Request
    let successOnly: Bool
    let streamsBody: Bool
}

@_extern(wasm, module: "pilotclaw_http", name: "acknowledge")
private func acknowledgeHTTPEvent(_ id: UInt32, _ sequence: UInt32)

@MainActor
package enum PreviewHTTP {
    package struct Request: Encodable, Sendable {
        let url: String
        let method: String?
        let headers: [String: String]?
        let body: Data?
        let requestTimeout: TimeInterval?
        let resourceTimeout: TimeInterval?
        let ephemeral: Bool

        package init(
            url: URL, method: String? = nil, headers: [String: String]? = nil, body: Data? = nil,
            requestTimeout: TimeInterval? = nil, resourceTimeout: TimeInterval? = nil, ephemeral: Bool = false
        ) {
            self.url = url.absoluteString
            self.method = method
            self.headers = headers
            self.body = body
            self.requestTimeout = requestTimeout
            self.resourceTimeout = resourceTimeout
            self.ephemeral = ephemeral
        }
    }

    package struct Response: Decodable, Sendable {
        package let url: URL
        package let statusCode: Int
        package let headers: [String: String]
    }

    package enum Event: Sendable {
        case response(Response)
        case data(Data)
    }

    package typealias Receive = @Sendable (Event, @escaping @Sendable () -> Void) -> Void

    private struct Reply {
        let data: Data
        let response: Response?
    }

    private struct Transfer {
        let request: HTTPRequest
        let receipt: CheckedContinuation<Reply, any Error>
        let receive: Receive?
    }

    private static let maxMetadataBytes = 64 * 1024
    private static let maxRequestBytes = 4 * 1024 * 1024
    private static let maxResponseBytes = 32 * 1024 * 1024
    private static let maxPendingRequests = 16
    private static var nextID: UInt32 = 1
    private static var transfers: [UInt32: Transfer] = [:]

    package static func data(from url: URL) async throws -> Data {
        try await transfer(Request(url: url), successOnly: true).data
    }

    package static func data(for request: Request) async throws -> (Data, Response) {
        let reply = try await transfer(request, successOnly: false)
        guard let response = reply.response else { throw URLError(.badServerResponse) }
        return (reply.data, response)
    }

    package static func stream(for request: Request, receive: @escaping Receive) async throws {
        _ = try await transfer(request, successOnly: false, receive: receive)
    }

    private static func transfer(_ request: Request, successOnly: Bool, receive: Receive? = nil) async throws -> Reply {
        try Task.checkCancellation()
        guard nextID < .max else { throw URLError(.resourceUnavailable) }
        if !successOnly {
            let pending = transfers.values.lazy.filter { !$0.request.successOnly }.prefix(maxPendingRequests).count
            guard pending < maxPendingRequests else { throw URLError(.resourceUnavailable) }
        }
        var metadataBytes = request.url.utf8.count + (request.method?.utf8.count ?? 0)
        for (name, value) in request.headers ?? [:] {
            metadataBytes += name.utf8.count + value.utf8.count + 4
            guard metadataBytes <= maxMetadataBytes else { throw URLError(.dataLengthExceedsMaximum) }
        }
        guard metadataBytes <= maxMetadataBytes, (request.body?.count ?? 0) <= maxRequestBytes else {
            throw URLError(.dataLengthExceedsMaximum)
        }

        let id = nextID
        nextID += 1
        let reply: Reply = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { receipt in
                if Task.isCancelled {
                    receipt.resume(throwing: CancellationError())
                } else {
                    transfers[id] = Transfer(
                        request: HTTPRequest(id: id, request: request, successOnly: successOnly,
                                             streamsBody: receive != nil),
                        receipt: receipt, receive: receive
                    )
                }
            }
        } onCancel: {
            Task { @MainActor in
                transfers.removeValue(forKey: id)?.receipt.resume(throwing: CancellationError())
            }
        }
        try Task.checkCancellation()
        return reply
    }

    static func requests() -> [HTTPRequest]? {
        guard !transfers.isEmpty else { return nil }
        return transfers.values.map(\.request).sorted { $0.id < $1.id }
    }

    fileprivate static func receive(_ id: UInt32, sequence: UInt32, isResponse: Bool, length: UInt32) {
        guard let transfer = transfers[id], let receive = transfer.receive else { return }
        do {
            let limit = isResponse ? maxMetadataBytes : maxResponseBytes
            guard length <= limit, let bytes = try readInput(length: Int(length)) else {
                throw URLError(.badServerResponse)
            }
            let event: Event = isResponse ? .response(try decodeResponse(bytes)) : .data(bytes)
            receive(event) {
                Task { @MainActor in
                    guard transfers[id] != nil else { return }
                    acknowledgeHTTPEvent(id, sequence)
                }
            }
        } catch {
            transfers.removeValue(forKey: id)
            transfer.receipt.resume(throwing: error)
        }
    }

    private static func decodeResponse(_ metadata: Data) throws -> Response {
        guard let response = try? JSONDecoder().decode(Response.self, from: metadata) else {
            throw URLError(.badServerResponse)
        }
        return response
    }

    fileprivate static func finish(_ id: UInt32, status: UInt32, metadataLength: UInt32, length: UInt32) {
        guard let transfer = transfers.removeValue(forKey: id) else { return }
        do {
            switch status {
            case 0:
                guard metadataLength <= maxMetadataBytes, length <= maxResponseBytes else {
                    throw URLError(.badServerResponse)
                }
                let response: Response?
                if transfer.request.successOnly || transfer.request.streamsBody {
                    response = nil
                } else {
                    guard let metadata = try readInput(length: Int(metadataLength)) else {
                        throw URLError(.badServerResponse)
                    }
                    response = try decodeResponse(metadata)
                }
                guard let bytes = try readInput(length: Int(length)) else { throw URLError(.badServerResponse) }
                transfer.receipt.resume(returning: Reply(data: bytes, response: response))
            case 2: throw URLError(.dataLengthExceedsMaximum)
            case 3: throw URLError(.unsupportedURL)
            case 4: throw URLError(.timedOut)
            default: throw URLError(.resourceUnavailable)
            }
        } catch {
            transfer.receipt.resume(throwing: error)
        }
    }
}

@c(pilotclaw_app_receive_http)
public func receivePreviewHTTP(_ id: UInt32, _ sequence: UInt32, _ isResponse: UInt32, _ length: UInt32) {
    MainActor.assumeIsolated {
        PreviewHTTP.receive(id, sequence: sequence, isResponse: isResponse != 0, length: length)
    }
}

@c(pilotclaw_app_resolve_http)
public func resolvePreviewHTTP(_ id: UInt32, _ status: UInt32, _ metadataLength: UInt32, _ length: UInt32) {
    MainActor.assumeIsolated {
        PreviewHTTP.finish(id, status: status, metadataLength: metadataLength, length: length)
    }
}
#endif
