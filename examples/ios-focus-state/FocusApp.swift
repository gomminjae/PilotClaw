import SwiftUI

@main
struct FocusApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                FocusForm().tabItem { Text("Form") }
                NavigationStack {
                    List {
                        NavigationLink("Open record", value: 1)
                    }
                    .navigationDestination(for: Int.self) { _ in RecordView() }
                }
                .tabItem { Text("Records") }
            }
        }
    }
}

private struct FocusForm: View {
    private enum Field: String, Hashable { case title, notes }

    @State private var flagText = ""
    @State private var title = ""
    @State private var notes = ""
    @State private var plain = ""
    @State private var titleDisabled = false
    @State private var focusRequest = 0
    @FocusState private var flag: Bool
    @FocusState private var field: Field?

    var body: some View {
        VStack(spacing: 4) {
            TextField("Flag field", text: $flagText).focused($flag)
            TextField("Title field", text: $title)
                .disabled(titleDisabled)
                .focused($field, equals: .title)
            TextEditor(text: $notes)
                .frame(height: 64)
                .accessibilityLabel("Notes field")
                .focused($field, equals: .notes)
            TextField("Unbound field", text: $plain)

            Text(flag ? "Flag active" : "Flag inactive")
            Text("Field: \(field?.rawValue ?? "none")")

            HStack {
                Button("Focus flag") { flag = true }
                Button("Clear flag") { flag = false }
            }
            HStack {
                Button("Focus title") { field = .title }
                Button("Clear field") { field = nil }
            }
            HStack {
                Button("Toggle title availability") { titleDisabled.toggle() }
                Button("Focus notes later") { focusRequest += 1 }
            }
        }
        .padding()
        .task(id: focusRequest) {
            guard focusRequest > 0 else { return }
            do {
                try await Task.sleep(for: .milliseconds(750))
                field = .notes
            } catch { return }
        }
    }
}

private struct RecordView: View {
    @State private var marks = 0

    var body: some View {
        Button("Marks: \(marks)") { marks += 1 }
    }
}
