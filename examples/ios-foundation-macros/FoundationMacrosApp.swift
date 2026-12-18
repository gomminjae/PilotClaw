import Foundation
import SwiftUI

@main
struct FoundationMacrosApp: App {
    var body: some Scene {
        WindowGroup { FilterView() }
    }
}

private struct FilterView: View {
    private struct Entry {
        let title: String
        let category: String
        let isVisible: Bool
    }

    private let entries = [
        Entry(title: "Find", category: "primary", isVisible: true),
        Entry(title: "Hidden", category: "primary", isVisible: false),
        Entry(title: "Other", category: "secondary", isVisible: true),
    ]

    @State private var showOther = false

    var body: some View {
        let category = showOther ? "secondary" : "primary"
        let predicate = #Predicate<Entry> { $0.isVisible && $0.category == category }
        let title = #Expression<Entry, String> { $0.title }
        let matches = try! entries.filter { try predicate.evaluate($0) }
            .map { try title.evaluate($0) }

        VStack {
            Text(matches.joined(separator: ", "))
            Button("Change filter") { showOther.toggle() }
        }
    }
}
