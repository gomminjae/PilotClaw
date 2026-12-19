#if os(WASI)
import Foundation
import Synchronization

// The WASI SDK cannot bridge Swift dictionaries to CoreFoundation.CFDictionary.
public typealias CFDictionary = [String: Any]
public typealias OSStatus = Int32

public nonisolated let errSecSuccess: OSStatus = 0
public nonisolated let errSecParam: OSStatus = -50
public nonisolated let errSecDuplicateItem: OSStatus = -25299
public nonisolated let errSecItemNotFound: OSStatus = -25300

public nonisolated let kSecClass = "kSecClass"
public nonisolated let kSecClassGenericPassword = "kSecClassGenericPassword"
public nonisolated let kSecAttrService = "kSecAttrService"
public nonisolated let kSecAttrAccount = "kSecAttrAccount"
public nonisolated let kSecAttrAccessible = "kSecAttrAccessible"
public nonisolated let kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly = "kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly"
public nonisolated let kSecValueData = "kSecValueData"
public nonisolated let kSecReturnData = "kSecReturnData"
public nonisolated let kSecMatchLimit = "kSecMatchLimit"
public nonisolated let kSecMatchLimitOne = "kSecMatchLimitOne"
public nonisolated let kSecMatchLimitAll = "kSecMatchLimitAll"

private struct ItemKey: Hashable {
    var service: String
    var account: String
}

private struct PasswordItem {
    var key: ItemKey
    var accessibility: String?
    var data: Data
}

// Each guest instance has its own Swift globals, including this store.
private let items = Mutex<[PasswordItem]>([])

private struct ItemAttributes {
    static let keys: Set<String> = [kSecAttrService, kSecAttrAccount, kSecAttrAccessible]

    let service: String?
    let account: String?
    let accessibility: String?

    init?(_ dictionary: CFDictionary) {
        service = dictionary[kSecAttrService] as? String
        account = dictionary[kSecAttrAccount] as? String
        accessibility = dictionary[kSecAttrAccessible] as? String
        guard dictionary[kSecAttrService] == nil || service != nil,
              dictionary[kSecAttrAccount] == nil || account != nil,
              dictionary[kSecAttrAccessible] == nil
                  || accessibility == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly else { return nil }
    }

    func matches(_ item: PasswordItem) -> Bool {
        (service == nil || service == item.key.service)
            && (account == nil || account == item.key.account)
            && (accessibility == nil || accessibility == item.accessibility)
    }
}

private struct ItemQuery {
    static let keys = ItemAttributes.keys.union([kSecClass, kSecMatchLimit])

    let attributes: ItemAttributes
    let limit: String?

    init?(_ dictionary: CFDictionary) {
        guard dictionary[kSecClass] as? String == kSecClassGenericPassword,
              let attributes = ItemAttributes(dictionary) else { return nil }
        self.attributes = attributes
        limit = dictionary[kSecMatchLimit] as? String
        guard dictionary[kSecMatchLimit] == nil || limit == kSecMatchLimitOne
                || limit == kSecMatchLimitAll else { return nil }
    }

    func matchingIndices(in entries: [PasswordItem]) -> [Int] {
        let matches = entries.indices.lazy.filter { attributes.matches(entries[$0]) }
        return limit == kSecMatchLimitOne ? Array(matches.prefix(1)) : Array(matches)
    }
}

private let addKeys = ItemAttributes.keys.union([kSecClass, kSecValueData, kSecReturnData])
private let copyKeys = ItemQuery.keys.union([kSecReturnData])
private let updateKeys = ItemAttributes.keys.union([kSecValueData])

public func SecItemAdd(_ attributes: CFDictionary, _ result: UnsafeMutablePointer<AnyObject?>?) -> OSStatus {
    result?.pointee = nil
    let returnData = attributes[kSecReturnData] as? Bool
    guard attributes.keys.allSatisfy(addKeys.contains),
          attributes[kSecClass] as? String == kSecClassGenericPassword,
          let fields = ItemAttributes(attributes),
          let data = attributes[kSecValueData] as? Data,
          attributes[kSecReturnData] == nil || returnData != nil else { return errSecParam }

    let key = ItemKey(service: fields.service ?? "", account: fields.account ?? "")
    let status = items.withLock { entries -> OSStatus in
        guard !entries.contains(where: { $0.key == key }) else { return errSecDuplicateItem }
        entries.append(PasswordItem(key: key, accessibility: fields.accessibility, data: data))
        return errSecSuccess
    }
    if status == errSecSuccess && returnData == true {
        result?.pointee = data as AnyObject
    }
    return status
}

public func SecItemCopyMatching(_ query: CFDictionary, _ result: UnsafeMutablePointer<AnyObject?>?) -> OSStatus {
    result?.pointee = nil
    let returnData = query[kSecReturnData] as? Bool
    guard query.keys.allSatisfy(copyKeys.contains),
          let search = ItemQuery(query),
          query[kSecReturnData] == nil || returnData != nil,
          returnData != true || search.limit != kSecMatchLimitAll else { return errSecParam }

    guard let data = items.withLock({ entries in
        entries.first(where: search.attributes.matches)?.data
    }) else { return errSecItemNotFound }
    if returnData == true {
        result?.pointee = data as AnyObject
    }
    return errSecSuccess
}

public func SecItemUpdate(_ query: CFDictionary, _ attributesToUpdate: CFDictionary) -> OSStatus {
    let data = attributesToUpdate[kSecValueData] as? Data
    guard query.keys.allSatisfy(ItemQuery.keys.contains),
          let search = ItemQuery(query),
          !attributesToUpdate.isEmpty,
          attributesToUpdate.keys.allSatisfy(updateKeys.contains),
          let fields = ItemAttributes(attributesToUpdate),
          attributesToUpdate[kSecValueData] == nil || data != nil else { return errSecParam }

    return items.withLock { entries in
        let matches = search.matchingIndices(in: entries)
        guard !matches.isEmpty else { return errSecItemNotFound }
        var updated = entries
        for index in matches {
            if let service = fields.service { updated[index].key.service = service }
            if let account = fields.account { updated[index].key.account = account }
            if let accessibility = fields.accessibility { updated[index].accessibility = accessibility }
            if let data { updated[index].data = data }
        }
        guard Set(updated.map(\.key)).count == updated.count else { return errSecDuplicateItem }
        entries = updated
        return errSecSuccess
    }
}

public func SecItemDelete(_ query: CFDictionary) -> OSStatus {
    guard query.keys.allSatisfy(ItemQuery.keys.contains),
          let search = ItemQuery(query) else { return errSecParam }

    return items.withLock { entries in
        let matches = search.matchingIndices(in: entries)
        guard !matches.isEmpty else { return errSecItemNotFound }
        for index in matches.reversed() {
            entries.remove(at: index)
        }
        return errSecSuccess
    }
}
#endif
