import Combine
import SwiftUI
import UIKit

@main
struct ObservableApp: App {
    @UIApplicationDelegateAdaptor(LaunchDelegate.self) private var launchDelegate

    var body: some Scene {
        let adaptor = _launchDelegate
        let launchedBeforeBody = MainActor.assumeIsolated { adaptor.wrappedValue.events == ["will", "did"] }
        WindowGroup { ModelHost(launchedBeforeBody: launchedBeforeBody) }
    }
}

private final class LaunchDelegate: UIResponder, UIApplicationDelegate, Combine.ObservableObject {
    @Published private(set) var events: [String] = []

    func application(
        _ application: UIApplication,
        willFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        events.append("will")
        return true
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        events.append("did")
        return false
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        events.append("scene")
        return UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
    }
}

@MainActor
private final class BookModel: Combine.ObservableObject {
    private static var created = 0
    let instance: Int
    @Published var page: Int
    @Published private(set) var lastPublishedPage: Int
    private var pageSubscription: AnyCancellable?

    init(page: Int) {
        Self.created += 1
        instance = Self.created
        self.page = page
        lastPublishedPage = page
        pageSubscription = $page.removeDuplicates().sink { [weak self] page in
            self?.lastPublishedPage = page
        }
    }

    func advance() {
        Task {
            do {
                try await Task.sleep(for: .milliseconds(20))
                page += 1
            } catch { return }
        }
    }
}

private struct ModelHost: View {
    let launchedBeforeBody: Bool
    @EnvironmentObject private var launchDelegate: LaunchDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var phaseChanges = 0
    @State private var seed = 1
    @State private var identity = 0

    var body: some View {
        let delegate = launchDelegate
        let events = MainActor.assumeIsolated { delegate.events.joined(separator: ", ") }
        let phase = String(describing: scenePhase)
        return VStack {
            Text(launchedBeforeBody ? "Launched before scene" : "Unexpected launch order")
            Text(events)
            Text("Scene \(phase), changes \(phaseChanges)")
            Button("Change initializer argument") { seed += 10 }
            Button("Replace model") { identity += 1 }
            BookScreen(startPage: seed).id(identity)
        }
        .onChange(of: scenePhase) { _ in phaseChanges += 1 }
    }
}

private struct BookScreen: View {
    @StateObject private var model: BookModel

    init(startPage: Int) {
        _model = StateObject(wrappedValue: MainActor.assumeIsolated { BookModel(page: startPage) })
    }

    var body: some View {
        BookControls(model: model).environmentObject(model)
    }
}

private struct BookControls: View {
    @ObservedObject var model: BookModel
    @EnvironmentObject private var environmentModel: BookModel

    var body: some View {
        let model = self.model
        let sharedModel = environmentModel
        let page = MainActor.assumeIsolated { model.page }
        let published = MainActor.assumeIsolated { sharedModel.lastPublishedPage }
        return VStack {
            Text("Model \(model.instance)")
            Text("Page \(page)")
            Text("Published \(published)")
            Button("Advance page") {
                MainActor.assumeIsolated { sharedModel.advance() }
            }
        }
    }
}
