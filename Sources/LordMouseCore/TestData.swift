import Foundation

/// Where a test keeps its history, screen memory, agent socket and phone pairing, away from the person's own.
/// Nil in the app people use, whatever its environment says.
enum TestData {
    /// The copy to try beside the real one. It saves API keys under its own name and never sends usage numbers.
    #if TESTCOPY
    static let isCopy = true
    #elseif DEBUG
    static let isCopy = starts      // a throwaway one, that lives for a few seconds
    #else
    static let isCopy = false
    #endif

    #if DEBUG
    /// The check of a first start from nothing.
    static let starts = ProcessInfo.processInfo.environment["LORDMOUSE_FIRSTSTART"] != nil
    #endif

    static var folder: URL? {
        #if DEBUG
        return ProcessInfo.processInfo.environment["LORDMOUSE_TESTDATA"].map { URL(fileURLWithPath: $0) }
        #elseif TESTCOPY      // a finished app to try beside the real one: TESTCOPY=1 scripts/build-app.sh
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LordMouse Test")
        #else
        return nil
        #endif
    }
}
