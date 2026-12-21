import SwiftUI

@main
struct NavigationChromeApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                LibraryView().tabItem { Text("Library") }
                WorkspaceView().tabItem { Text("Workspace") }
                ReadingView().tabItem { Text("Reading") }
            }
        }
    }
}

private enum Book: String, CaseIterable, Identifiable {
    case atlas = "Atlas"
    case botany = "Botany"
    case tides = "Tides"

    var id: Self { self }
}

private struct LibraryView: View {
    @State private var selected: Book?
    @State private var query = ""
    @State private var saved = 0
    @State private var descending = false
    @State private var visibility = NavigationSplitViewVisibility.automatic

    private var books: [Book] {
        let filtered = Book.allCases.filter { query.isEmpty || $0.rawValue.localizedCaseInsensitiveContains(query) }
        return descending ? Array(filtered.reversed()) : filtered
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $visibility) {
            List(selection: $selected) {
                ForEach(books) { book in NavigationLink(book.rawValue, value: book) }
            }
            .navigationTitle("Catalog")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(descending ? "Ascending" : "Descending") { descending.toggle() }
                }
            }
        } detail: {
            NavigationStack {
                VStack {
                    Text(selected.map { "Selected book: \($0.rawValue)" } ?? "Choose a book")
                    Text("Saved books: \(saved)")
                    NavigationLink("Open notes") { Text("Book notes").navigationTitle("Notes") }
                }
                .navigationTitle("Book")
                .toolbar {
                    ToolbarItem(placement: .principal) { Text("Book actions") }
                    ToolbarItemGroup(placement: .bottomBar) {
                        Button("Reset saved") { saved = 0 }
                        Button("Save book") { saved += 1 }
                            .disabled(selected == nil)
                    }
                }
            }
        }
        .searchable(text: $query, placement: .sidebar, prompt: "Find a book")
    }
}

private struct WorkspaceView: View {
    @State private var folder: String?
    @State private var document: String?
    @State private var column = NavigationSplitViewColumn.sidebar
    @State private var visibility = NavigationSplitViewVisibility.all
    @State private var visits = 0

    var body: some View {
        NavigationSplitView(columnVisibility: $visibility, preferredCompactColumn: $column) {
            List(["Projects", "Archive"], id: \.self, selection: $folder) { name in Text(name) }
                .navigationTitle("Folders")
        } content: {
            List(selection: $document) {
                Text(folder == "Archive" ? "Index" : "Outline").tag(folder == "Archive" ? "Index" : "Outline")
            }
            .navigationTitle("Documents")
        } detail: {
            Text(document.map { "Document: \($0)" } ?? "Choose a document")
                .navigationTitle("Workspace document")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Visits: \(visits)") { visits += 1 }
                    }
                    if visits > 0 {
                        ToolbarItem(placement: .bottomBar) {
                            Button("Show folders") { column = .sidebar }
                        }
                    }
                }
        }
    }
}

private struct ReadingView: View {
    @State private var query = ""
    @State private var reads = 0

    var body: some View {
        NavigationStack {
            VStack {
                Text("Reading query: \(query)")
                NavigationLink("Reading notes") {
                    Text("Reading notes page")
                        .toolbar {
                            ToolbarItem(placement: .navigationBarTrailing) {
                                Button("Mark read") { reads += 1 }
                            }
                        }
                }
            }
            .navigationTitle("Reading list")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Find reading"))
            .toolbar { Button("Read count: \(reads)") { reads += 1 } }
        }
    }
}
