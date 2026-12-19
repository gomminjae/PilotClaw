import Observation
import SwiftUI

@main
struct ObservationApp: App {
    var body: some Scene {
        WindowGroup("Reading progress") { ReadingPreview() }
    }
}

@Observable
private final class ReadingModel {
    var title: String
    var page: Int

    init(title: String, page: Int) {
        self.title = title
        self.page = page
    }
}

private struct ReadingPreview: View {
    @State private var main = ReadingModel(title: "Field notes", page: 1)
    @State private var seed = 10
    @State private var showsDraft = true
    @State private var previousDraft: ReadingModel?
    @State private var previousDraftPage: Int?

    var body: some View {
        VStack {
            Text("Reading progress")
            ReadingEditor()
            if showsDraft {
                DraftReader(seed: seed, previousDraft: $previousDraft)
            }
            ReadingStatus(shelf: "Library")
            HStack {
                Button("Change draft seed") { seed += 10 }
                Button(showsDraft ? "Hide draft" : "Show draft") { showsDraft.toggle() }
            }
            Button("Advance previous draft") {
                guard let previousDraft else { return }
                previousDraft.page += 1
                previousDraftPage = previousDraft.page
            }
            if let previousDraftPage {
                Text("Previous draft: page \(previousDraftPage)")
            }
        }
        .padding()
        .environment(main)
    }
}

private struct DraftReader: View {
    @State private var draft: ReadingModel
    @Binding private var previousDraft: ReadingModel?

    init(seed: Int, previousDraft: Binding<ReadingModel?>) {
        _draft = State(wrappedValue: ReadingModel(title: "Draft", page: seed))
        _previousDraft = previousDraft
    }

    var body: some View {
        VStack {
            ReadingStatus(shelf: "Draft")
            HStack {
                Button("Advance draft") {
                    previousDraft = draft
                    draft.page += 1
                }
                Button("Replace draft") {
                    draft = ReadingModel(title: "New draft", page: 30)
                }
            }
        }
        .environment(draft)
    }
}

private struct ReadingStatus: View {
    let shelf: String
    @Environment(ReadingModel.self) private var book

    var body: some View {
        Text("\(shelf): \(book.title), page \(book.page)")
    }
}

private struct ReadingEditor {
    @Environment(ReadingModel.self) private var book

    @MainActor var body: some View {
        @Bindable var book = book
        return VStack {
            TextField("Library title", text: $book.title)
            Button("Advance library") { book.page += 1 }
            Button("Read two later") {
                Task {
                    do {
                        try await Task.sleep(for: .milliseconds(120))
                        book.page += 1
                        try await Task.sleep(for: .milliseconds(350))
                        book.page += 1
                    } catch { return }
                }
            }
        }
    }
}

#if os(WASI)
extension ReadingEditor: @preconcurrency View {}
#else
extension ReadingEditor: View {}
#endif
