import Foundation
import SwiftUI

@main
struct FoundationApp: App {
    var body: some Scene {
        WindowGroup { DecodedMessageView() }
    }
}

private struct DecodedMessageView: View {
    private struct Message: Decodable {
        let title: String
    }

    var body: some View {
        let data = Data(#"{"title":"Hello, Foundation"}"#.utf8)
        let message = try! JSONDecoder().decode(Message.self, from: data)
        precondition(message.title == "Hello, Foundation")
        return Text(message.title)
    }
}
