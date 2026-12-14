import Foundation

/// Debug logging to stderr, enabled by --verbose.
enum Log {
    /// Set once at launch from the command line, before any logging.
    nonisolated(unsafe) static var verbose = false
    // Never pass note titles or content here.
    static func v(_ msg: @autoclosure () -> String) {
        if verbose { FileHandle.standardError.write(Data((msg() + "\n").utf8)) }
    }
}
