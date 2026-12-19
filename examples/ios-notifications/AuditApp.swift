import SwiftUI

@main
struct NotificationAuditApp: App {
    var body: some Scene {
        WindowGroup { AuditScreen() }
    }
}

@MainActor
private struct AuditScreen {
    @State private var messages: [String] = []
    @State private var legacyResult = "Not checked"
    @State private var queueResult = "Queue not checked"

    nonisolated init() {}

    var body: some View {
        VStack {
            Text(messages.isEmpty ? "No deliveries" : messages.joined(separator: " | "))
            Text(legacyResult)
            Text(queueResult)
            Button("Send unrelated events") {
                AuditNotification.sendUnrelated()
            }
            Button("Send matching event") {
                AuditNotification.send("Payload")
            }
            Button("Send object payload") {
                AuditNotification.sendObjectPayload()
            }
            Button("Verify legacy observer") {
                legacyResult = AuditNotification.verify()
            }
            Button("Verify operation queues") {
                Task {
                    queueResult = await AuditNotification.verifyQueues() ? "Queue semantics passed" : "Queue semantics failed"
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AuditNotification.objectPayloadName)) {
            if let message = $0.object as? String {
                messages.append(message)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AuditNotification.name, object: AuditNotification.source)) {
            if let message = $0.userInfo?["message"] as? String {
                messages.append(message)
            }
        }
    }
}

#if os(WASI)
extension AuditScreen: @preconcurrency View {}
#else
extension AuditScreen: View {}
#endif
