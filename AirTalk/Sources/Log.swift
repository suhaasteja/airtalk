import Foundation
import os

/// App logging: Apple's unified log (cheap, viewable in Console.app) plus a small rolling file in the
/// app's Documents folder so a session can be reviewed afterwards with
/// `tools/pull_logs.sh` (no admin rights needed). The file is capped at ~2 MB.
///
/// Note: this debug build logs conversation text so problems can be diagnosed. It stays on the phone
/// unless you pull it.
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
        logger.notice("[\(category, privacy: .public)] \(message, privacy: .public)")
        #if DEBUG
        print("[\(category)] \(message)")
        #endif
        let line = "\(stamp.string(from: Date())) [\(category)] \(message)\n"
        queue.async { append(line) }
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
