#if os(WASI)
import Foundation

// Swift recognizes the os module and looks for its log string section name.
let osLogStringSectionName = ".rodata.oslog"

public enum OSLogType: String, Sendable {
    case `default`, debug, info, error, fault
}

public struct Logger: Sendable {
    private let subsystem: String
    private let category: String

    public init(subsystem: String, category: String) {
        self.subsystem = subsystem
        self.category = category
    }

    public init() {
        self.init(subsystem: "", category: "")
    }

    public func log(_ message: OSLogMessage) { emit("default", message) }
    public func log(level: OSLogType, _ message: OSLogMessage) { emit(level.rawValue, message) }
    public func trace(_ message: OSLogMessage) { emit("trace", message) }
    public func debug(_ message: OSLogMessage) { emit("debug", message) }
    public func info(_ message: OSLogMessage) { emit("info", message) }
    public func notice(_ message: OSLogMessage) { emit("notice", message) }
    public func warning(_ message: OSLogMessage) { emit("warning", message) }
    public func error(_ message: OSLogMessage) { emit("error", message) }
    public func critical(_ message: OSLogMessage) { emit("critical", message) }
    public func fault(_ message: OSLogMessage) { emit("fault", message) }

    private func emit(_ level: String, _ message: OSLogMessage) {
        let entry = Entry(level: level, subsystem: subsystem, category: category, message: message.text)
        guard let payload = try? JSONEncoder().encode(entry) else { return }
        // Keep each log on one stderr line, even when the message contains newlines.
        var line = Data("PILOTCLAW_LOG ".utf8)
        line.append(payload)
        line.append(0x0A)
        try? FileHandle.standardError.write(contentsOf: line)
    }

    private struct Entry: Encodable {
        let level: String
        let subsystem: String
        let category: String
        let message: String
    }
}
#endif
