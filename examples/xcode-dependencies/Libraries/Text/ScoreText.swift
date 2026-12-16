public enum ScoreText {
    public static func current(_ score: Int) -> String {
        "Score " + String(score)
    }

    public static func next(after score: Int) -> String {
        "Advance to " + String(score + 1)
    }
}
