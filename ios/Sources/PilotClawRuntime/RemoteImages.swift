#if os(WASI)
import Foundation

struct RemoteImageRequest: Encodable {
    let id: UInt32
    let url: String
    let scale: Double
}

@MainActor
package enum PreviewRemoteImages {
    package enum Phase {
        case empty
        case success(String)
        case failure(URLError)
    }

    private struct Key: Hashable {
        let url: String
        let scale: Double
    }

    private static var nextID: UInt32 = 1
    private static var ids: [Key: UInt32] = [:]
    private static var requests: [UInt32: RemoteImageRequest] = [:]
    private static var resolved: [UInt32: Phase] = [:]
    private static var sizes: [UInt32: [Double]] = [:]
    private static var changed: Set<UInt32> = []

    package static func phase(url: URL?, scale: Double) -> (Phase, changed: Bool) {
        guard let url else { return (.empty, false) }
        let key = Key(url: url.absoluteString, scale: scale.isFinite && scale > 0 ? scale : 1)
        let id: UInt32
        if let existing = ids[key] {
            id = existing
        } else {
            guard nextID < .max else { return (.failure(URLError(.resourceUnavailable)), false) }
            id = nextID
            nextID += 1
            ids[key] = id
        }
        requests[id] = RemoteImageRequest(id: id, url: key.url, scale: key.scale)
        return (resolved[id] ?? .empty, changed.contains(id))
    }

    static func beginFrame() {
        requests.removeAll(keepingCapacity: true)
    }

    static func finishFrame() -> [RemoteImageRequest]? {
        ids = ids.filter { requests[$0.value] != nil }
        resolved = resolved.filter { requests[$0.key] != nil }
        sizes = sizes.filter { requests[$0.key] != nil }
        changed.removeAll(keepingCapacity: true)
        return requests.isEmpty ? nil : requests.values.sorted { $0.id < $1.id }
    }

    static var layoutSizes: [String: [Double]] {
        Dictionary(uniqueKeysWithValues: sizes.map { ("pilotclaw:remote-image/\($0.key)", $0.value) })
    }

    fileprivate static func resolve(_ id: UInt32, status: UInt32, width: Double, height: Double) {
        guard requests[id] != nil, resolved[id] == nil else { return }
        switch status {
        case 0:
            resolved[id] = .success("pilotclaw:remote-image/\(id)")
            sizes[id] = [width, height]
        case 2: resolved[id] = .failure(URLError(.cannotDecodeContentData))
        case 3: resolved[id] = .failure(URLError(.unsupportedURL))
        default: resolved[id] = .failure(URLError(.resourceUnavailable))
        }
        changed.insert(id)
    }
}

@c(pilotclaw_app_resolve_image)
public func resolvePreviewImage(_ id: UInt32, _ status: UInt32, _ width: Double, _ height: Double) {
    MainActor.assumeIsolated {
        PreviewRemoteImages.resolve(id, status: status, width: width, height: height)
    }
}
#endif
