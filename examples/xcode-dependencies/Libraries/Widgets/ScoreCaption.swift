import SwiftUI
import ScoreValues

public struct ScoreCaption: View {
    private let score: Int

    public init(score: Int) {
        self.score = score
    }

    public var body: some View {
        Text(ScoreText.current(score))
    }

    public static func nextTitle(after score: Int) -> String {
        ScoreText.next(after: score)
    }
}
