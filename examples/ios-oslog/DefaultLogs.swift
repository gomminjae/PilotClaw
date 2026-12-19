import OSLog

func writeDefaultLogs() {
    let logger = Logger()
    logger.log("default message")
    logger.log(level: .info, "explicit level")
    logger.error("error message")
    logger.critical("critical message")
    logger.fault("fault message")
}
