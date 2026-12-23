#if os(WASI)
import Foundation

public protocol NSItemProviderReading: AnyObject {}
public protocol NSItemProviderWriting: AnyObject {}

extension NSString: NSItemProviderReading, NSItemProviderWriting {}
extension NSURL: NSItemProviderReading, NSItemProviderWriting {}

public enum NSItemProviderRepresentationVisibility: Int, Sendable {
    case all = 0, team = 1, group = 2, ownProcess = 3
}

@MainActor
open class Progress: NSObject {
    open var totalUnitCount: Int64
    open var completedUnitCount: Int64 = 0
    open private(set) var isCancelled = false
    open var isFinished: Bool { completedUnitCount >= totalUnitCount }
    open var fractionCompleted: Double {
        totalUnitCount > 0 ? min(1, max(0, Double(completedUnitCount) / Double(totalUnitCount))) : 0
    }

    public init(totalUnitCount: Int64) {
        self.totalUnitCount = totalUnitCount
        super.init()
    }

    open func cancel() { isCancelled = true }
}

@MainActor
open class NSItemProvider: NSObject {
    private struct Representation {
        let type: String
        let load: @MainActor (@escaping @MainActor (Data?, (any Error)?) -> Void) -> Progress?
    }

    private var object: (any NSItemProviderWriting)?
    private var representations: [Representation] = []
    open var suggestedName: String?
    open var registeredTypeIdentifiers: [String] { representations.map(\.type) }

    public override init() { super.init() }

    public convenience init(object: any NSItemProviderWriting) {
        self.init()
        self.object = object
        if let string = object as? NSString {
            let data = Data((string as String).utf8)
            registerDataRepresentation(forTypeIdentifier: "public.utf8-plain-text", visibility: .all) { completion in
                completion(data, nil)
                return nil
            }
        } else if let url = object as? NSURL {
            let data = Data(url.absoluteString.utf8)
            registerDataRepresentation(forTypeIdentifier: "public.url", visibility: .all) { completion in
                completion(data, nil)
                return nil
            }
        }
    }

    open func registerDataRepresentation(forTypeIdentifier typeIdentifier: String,
                                         visibility: NSItemProviderRepresentationVisibility,
                                         loadHandler: @escaping @MainActor (@escaping @MainActor (Data?, (any Error)?) -> Void) -> Progress?) {
        representations.append(Representation(type: typeIdentifier, load: loadHandler))
    }

    private func representation(for type: String) -> Representation? {
        representations.first { record in
            record.type == type || (record.type == "public.utf8-plain-text" && ["public.plain-text", "public.text"].contains(type))
                || type == "public.data"
        }
    }

    open func hasItemConformingToTypeIdentifier(_ typeIdentifier: String) -> Bool {
        representation(for: typeIdentifier) != nil
    }

    open func canLoadObject(ofClass aClass: any NSItemProviderReading.Type) -> Bool {
        (aClass == NSString.self && hasItemConformingToTypeIdentifier("public.plain-text"))
            || (aClass == NSURL.self && hasItemConformingToTypeIdentifier("public.url"))
    }

    @discardableResult
    open func loadDataRepresentation(forTypeIdentifier typeIdentifier: String,
                                     completionHandler: @escaping @MainActor (Data?, (any Error)?) -> Void) -> Progress {
        if let record = representation(for: typeIdentifier) {
            return record.load(completionHandler) ?? completedProgress()
        }
        completionHandler(nil, CocoaError(.fileReadUnsupportedScheme))
        return completedProgress()
    }

    @discardableResult
    public func loadObject<T: NSItemProviderReading>(ofClass: T.Type,
                                                    completionHandler: @escaping @MainActor (T?, (any Error)?) -> Void) -> Progress {
        if let value = object as? T {
            completionHandler(value, nil)
            return completedProgress()
        }
        let identifier = ofClass == NSURL.self ? "public.url" : "public.plain-text"
        guard canLoadObject(ofClass: ofClass) else {
            completionHandler(nil, CocoaError(.fileReadUnsupportedScheme))
            return completedProgress()
        }
        return loadDataRepresentation(forTypeIdentifier: identifier) { data, error in
            let text = data.flatMap { String(data: $0, encoding: .utf8) }
            let value: T?
            if ofClass == NSURL.self {
                value = text.flatMap { NSURL(string: $0) } as? T
            } else {
                value = text.map { $0 as NSString } as? T
            }
            completionHandler(value, error ?? (value == nil ? CocoaError(.fileReadCorruptFile) : nil))
        }
    }
}

@MainActor
func completedProgress() -> Progress {
    let progress = Progress(totalUnitCount: 1)
    progress.completedUnitCount = 1
    return progress
}
#endif
