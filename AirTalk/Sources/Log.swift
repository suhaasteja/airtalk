import Foundation
import os

/// App logging. Debug builds write everything, conversation text included, to Apple's unified log
/// (viewable in Console.app) and to a small rolling file in the app's Documents folder, so a session
/// can be reviewed afterwards with `tools/pull_logs.sh`; the file is capped at ~2 MB and stays on the
/// phone unless pulled. Release builds keep no file and mark messages private in the unified log.
enum Log {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "AirTalk", category: "app")
    private static let queue = DispatchQueue(label: "airtalk.log")
    private static let maxBytes: UInt64 = 2_000_000
    private static let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("airtalk.log")
    nonisolated(unsafe) private static var handle: FileHandle?
    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    static func info(_ category: String, _ message: String) {
        #if DEBUG
        logger.notice("[\(category, privacy: .public)] \(message, privacy: .public)")
        print("[\(category)] \(message)")
        let line = "\(stamp.string(from: Date())) [\(category)] \(message)\n"
        queue.async { append(line) }
        #else
        logger.notice("[\(category, privacy: .public)] \(message, privacy: .private)")
        #endif
    }

    /// Marks the start of a session in the file.
    static func session(_ title: String) { info("session", "──── \(title) ────") }

    private static func append(_ line: String) {
        if handle == nil {
            let fm = FileManager.default
            // Roll over: keep one previous file.
            if let size = try? fm.attributesOfItem(atPath: url.path)[.size] as? UInt64, size > maxBytes {
                let old = url.deletingLastPathComponent().appendingPathComponent("airtalk.previous.log")
                try? fm.removeItem(at: old)
                try? fm.moveItem(at: url, to: old)
            }
            if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
            handle = try? FileHandle(forWritingTo: url)
            _ = try? handle?.seekToEnd()
        }
        handle?.write(Data(line.utf8))
    }
}
