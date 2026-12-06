import OSLog
import VHSpacesCore

// Stub entry point. The menu bar app replaces this in #4.
let logger = Logger(subsystem: VHSpacesInfo.bundleIdentifier, category: "app")
logger.info("\(VHSpacesInfo.versionLine, privacy: .public) starting (stub)")
print(VHSpacesInfo.versionLine)
