import SwiftUI
import PreviewWidgets

@main
struct DependencyApp: App {
    var body: some Scene {
        WindowGroup("Xcode dependency preview") {
            DependencyScreen()
        }
    }
}

struct DependencyScreen: View {
    @State private var score = 0

    var body: some View {
        VStack(spacing: 12) {
            ScoreCaption(score: score)
            Button(ScoreCaption.nextTitle(after: score)) {
                score += 1
            }
        }
    }
}
