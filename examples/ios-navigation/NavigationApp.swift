import SwiftUI

@main
struct NavigationApp: App {
    var body: some Scene {
        WindowGroup("Collection Navigation") { NavigationPreviewRoot() }
    }
}

private struct NavigationPreviewRoot: View {
    var body: some View { CollectionNavigation() }
}

private enum Route: Hashable {
    case item(Int)
    case notes(Int)
}

private final class CollectionRouter: ObservableObject {
    @Published var path: [Route] = []
}

private struct CollectionNavigation: View {
    @StateObject private var router = CollectionRouter()
    @State private var showLabels = false

    var body: some View {
        if showLabels {
            LabelNavigation { showLabels = false }
        } else {
            NavigationStack(path: $router.path) {
                CollectionHome(showLabels: { showLabels = true }) { item in
                    router.path.append(.item(item))
                }
                .navigationTitle("Library")
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .item(let number): ItemDetail(number: number)
                    case .notes(let number): ItemNotes(number: number)
                    }
                }
            }
        }
    }
}

private struct CollectionHome: View {
    @State private var name = ""
    let showLabels: () -> Void
    let open: (Int) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Collection name", text: $name)
                Button("Label navigation", action: showLabels)
                ForEach(1...16, id: \.self) { item in
                    Button("Open item \(item)") { open(item) }
                    if item == 10 {
                        NavigationLink("Open library help") {
                            Text("Browse your collection")
                                .navigationTitle("Library help")
                        }
                    }
                }
            }
            .padding(12)
        }
    }
}

private struct ItemDetail: View {
    @State private var marks = 0
    @State private var showsHelp = false
    @State private var selection: Int?
    let number: Int

    var body: some View {
        VStack(spacing: 12) {
            Button("Marks: \(marks)") { marks += 1 }
            NavigationLink("Open notes", value: Route.notes(number))
            NavigationLink {
                ItemTools(number: number, showsHelp: $showsHelp, selection: $selection)
            } label: {
                Text("Open item tools")
            }
        }
        .navigationTitle("Item \(number)")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showsHelp) {
            VStack(spacing: 12) {
                Button("Hide tool help") { showsHelp = false }
                Button("Select item from help") { selection = number }
            }
            .navigationTitle("Tool help")
        }
        .navigationDestination(item: $selection) { item in
            SelectionDetail(item: item, original: number, selection: $selection, showsHelp: $showsHelp)
        }
    }
}

private struct ItemTools: View {
    @Environment(\.dismiss) private var dismiss
    @State private var uses = 0
    let number: Int
    @Binding var showsHelp: Bool
    @Binding var selection: Int?

    var body: some View {
        VStack(spacing: 12) {
            Button("Tool uses: \(uses)") { uses += 1 }
            Button("Show tool help") { showsHelp = true }
            Button("Select item") { selection = number }
            Button("Close tools") { dismiss() }
        }
        .navigationTitle("Item tools")
    }
}

private struct SelectionDetail: View {
    @Environment(\.dismiss) private var dismiss
    @State private var checks = 0
    let item: Int
    let original: Int
    @Binding var selection: Int?
    @Binding var showsHelp: Bool

    var body: some View {
        VStack(spacing: 12) {
            Button("Checks: \(checks)") { checks += 1 }
            Button("Select next item") { selection = item + 1 }
            Button("Clear selection") { selection = nil }
            Button("Close selection") { dismiss() }
            if showsHelp { Button("Hide help behind selection") { showsHelp = false } }
            NavigationLink("Open notes from selection", value: Route.notes(original))
        }
        .navigationTitle("Selected item \(item)")
    }
}

private struct ItemNotes: View {
    @Environment(\.dismiss) private var dismiss
    let number: Int

    var body: some View {
        Button("Close notes") { dismiss() }
            .navigationTitle("Notes for item \(number)")
            .navigationBarBackButtonHidden()
    }
}

private struct LabelNavigation: View {
    @State private var path = NavigationPath()
    @State private var showsLocalLinks = false
    let close: () -> Void

    var body: some View {
        if showsLocalLinks {
            NavigationStack {
                NavigationLink("Open a flag", value: true)
                    .navigationTitle("Local links")
                    .navigationDestination(for: Bool.self) { flag in
                        Text(flag ? "Flag on" : "Flag off")
                            .navigationTitle("Flag")
                    }
            }
        } else {
            NavigationStack(path: $path) {
                VStack {
                    Button("Close labels", action: close)
                    Button("Open label path") {
                        path.append("Featured")
                        path.append(42)
                    }
                    Button("Show local links") { showsLocalLinks = true }
                }
                .navigationTitle("Labels")
                .navigationDestination(for: String.self) { name in
                    Text("Label: \(name)")
                        .navigationTitle(name)
                        .navigationDestination(for: Int.self) { count in
                            Text("Count: \(count)")
                                .navigationTitle("Label count")
                        }
                }
            }
        }
    }
}
