import Foundation
import Security
import SwiftUI

@main
struct KeychainApp: App {
    var body: some Scene {
        WindowGroup("Preview keychain") { KeychainPreview() }
    }
}

private struct KeychainPreview: View {
    @State private var report = "Ready"

    private let item = Item(service: "pilotclaw.fixture", account: "sample")
    private let otherAccount = Item(service: "pilotclaw.fixture", account: "neighbor")
    private let otherService = Item(service: "pilotclaw.other", account: "sample")

    var body: some View {
        VStack(spacing: 8) {
            Text(report)
            HStack(spacing: 8) {
                Button("Add item") { report = "Add \(item.add(Data([0, 255, 128])))" }
                Button("Read item") { report = "Read \(item.read())" }
            }
            HStack(spacing: 8) {
                Button("Update item") { report = "Update \(item.update(Data([254, 0])))" }
                Button("Delete item") { report = "Delete \(SecItemDelete(item.query as CFDictionary))" }
            }
            Button("Add neighbors") {
                let account = otherAccount.add(Data([17]))
                let service = otherService.add(Data([34]))
                report = "Added neighbors \(account) / \(service)"
            }
            Button("Read neighbors") { report = "Neighbors \(otherAccount.read()) / \(otherService.read())" }
            Button("Check rejected writes") { report = rejectedWrites() }
            Button("Update service") {
                var query = item.query
                query.removeValue(forKey: kSecAttrAccount as String)
                let update: [String: Any] = [kSecValueData as String: Data([51])]
                report = "Updated service \(SecItemUpdate(query as CFDictionary, update as CFDictionary))"
            }
        }
        .padding()
    }

    private func rejectedWrites() -> String {
        var invalid = item.query
        invalid[kSecAttrAccount as String] = 123
        let invalidStatus = SecItemDelete(invalid as CFDictionary)
        let collision: [String: Any] = [kSecAttrAccount as String: otherAccount.account,
                                       kSecValueData as String: Data([99])]
        let collisionStatus = SecItemUpdate(item.query as CFDictionary, collision as CFDictionary)
        return "Invalid \(invalidStatus), collision \(collisionStatus)"
    }
}

private struct Item {
    let service: String
    let account: String

    var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    func add(_ data: Data) -> OSStatus {
        SecItemAdd(query.merging(attributes(data)) { _, new in new } as CFDictionary, nil)
    }

    func update(_ data: Data) -> OSStatus {
        SecItemUpdate(query as CFDictionary, attributes(data) as CFDictionary)
    }

    func read() -> String {
        var search = query
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(search as CFDictionary, &result)
        guard status == errSecSuccess else { return String(status) }
        guard let data = result as? Data else { return "missing data" }
        return data.map { String($0) }.joined(separator: ",")
    }

    private func attributes(_ data: Data) -> [String: Any] {
        [kSecValueData as String: data,
         kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
    }
}
