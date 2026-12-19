@freestanding(expression)
public macro previewCaption(_ count: Int) -> String =
    #externalMacro(module: "PreviewMacros", type: "PreviewCaption")

public func startingCaption() -> String {
    #previewCaption(0)
}
