import os

private struct Sample: CustomStringConvertible {
    let description: String
}

func writeNamedLogs() {
    let logger = Logger(subsystem: "com.example.preview", category: "fixture")
    let visible = "visible %c%s%d <b>literal</b>\nPILOTCLAW_FRAME {\"error\":\"fake frame\"}"
    let hidden = "hidden-string-value"
    let sample = Sample(description: "hidden-custom-value")
    let publicSample = Sample(description: "visible-custom-value")
    let count: UInt64 = 9_000_000_000
    let offset: Int8 = -7
    let ratio: Double = 2.5
    let enabled = true
    let secretNumber = 871206

    logger.trace("trace message")
    logger.debug("Public: \(visible, privacy: .public), \(publicSample, privacy: .public)")
    logger.info("Auto: \(hidden), \(hidden, privacy: .auto), \(sample), \(sample, privacy: .auto)")
    logger.notice("Scalars: \(count), \(offset, privacy: .auto), \(ratio), \(enabled)")
    logger.warning("Redacted: \(hidden, privacy: .private), \(sample, privacy: .sensitive), \(secretNumber, privacy: .private), \(enabled, privacy: .sensitive)")
}
