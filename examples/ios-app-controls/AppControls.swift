import SwiftUI

@main
struct AppControls: App {
    var body: some Scene {
        WindowGroup("Field notes") { NotesWorkspace() }
    }
}

private enum WorkspaceTab: Hashable {
    case draft, organizer
}

private struct NotesWorkspace: View {
    @State private var tab = WorkspaceTab.draft

    var body: some View {
        VStack(spacing: 10) {
            Button("Open organizer") { tab = .organizer }
            TabView(selection: $tab) {
                DraftPane()
                    .tabItem { Label("Draft", systemImage: "square.and.pencil") }
                    .tag(WorkspaceTab.draft)
                NavigationStack { OrganizerPane() }
                    .tabItem { Text("Organizer") }
                    .tag(WorkspaceTab.organizer)
            }
        }
        .padding(12)
    }
}

private enum Priority: String, CaseIterable {
    case today = "Today"
    case later = "Later"
}

private struct DraftPane: View {
    @State private var draft = "First line"
    @State private var priority = Priority.today
    @State private var locked = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextEditor(text: $draft)
                .accessibilityLabel("Draft text")
                .frame(height: 104)
                .disabled(locked)
            Picker("Priority", selection: $priority) {
                ForEach(Priority.allCases, id: \.self) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .disabled(locked)
            Text("Priority: \(priority.rawValue)")
            Button(locked ? "Unlock draft" : "Lock draft") { locked.toggle() }
        }
    }
}

private struct OrganizerPane: View {
    @State private var order = 0

    var body: some View {
        VStack(spacing: 8) {
            Picker("Order", selection: $order) {
                Text("Date").tag(0)
                Text("Title").tag(1)
            }
            .pickerStyle(.segmented)
            Text(order == 0 ? "By date" : "By title")
            NavigationLink("Open note detail") { NoteDetail() }
            TabView {
                Tab("Pinned", systemImage: "pin") { Text("Pinned notes") }
                Tab("Archive", systemImage: "archivebox") { Text("Archived notes") }
            }
            .frame(height: 100)
        }
    }
}

private struct NoteDetail: View {
    @State private var marks = 0

    var body: some View {
        VStack {
            Text("Marks: \(marks)")
            Button("Add mark") { marks += 1 }
        }
        .navigationTitle("Note detail")
    }
}
