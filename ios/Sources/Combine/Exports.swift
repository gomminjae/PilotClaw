#if os(WASI)
@_exported import OpenCombine

public typealias ObservableObject = OpenCombine.ObservableObject
public typealias Published<Value> = OpenCombine.Published<Value>
#endif
