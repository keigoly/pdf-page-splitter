import Foundation

/// 追跡用のログ (1 行 1 JSON)。場所は ~/Library/Logs/PdfPageSplitter/split.jsonl。
/// 環境変数 PDF_PAGE_SPLITTER_LOG_DIR で置き場を変えられる (テスト用)。
/// 項目は Windows 版と同じ: ts / requestId / phase / ok / ms / file / pages / output / error。
public enum JsonlLog {
    private static let gate = NSLock()
    private static let maxBytes: UInt64 = 2 * 1024 * 1024

    public static var directory: URL {
        if let custom = ProcessInfo.processInfo.environment["PDF_PAGE_SPLITTER_LOG_DIR"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library", isDirectory: true)
        return library.appendingPathComponent("Logs/PdfPageSplitter", isDirectory: true)
    }

    public static var file: URL { directory.appendingPathComponent("split.jsonl") }

    public static func write(
        _ requestId: String, _ phase: String, ok: Bool, ms: Int,
        file path: String? = nil, pages: Int? = nil, output: String? = nil, error: String? = nil
    ) {
        var fields = [
            "\"ts\":" + quote(timestamp()),
            "\"requestId\":" + quote(requestId),
            "\"phase\":" + quote(phase),
            "\"ok\":" + (ok ? "true" : "false"),
            "\"ms\":\(ms)",
        ]
        if let path { fields.append("\"file\":" + quote(path)) }
        if let pages { fields.append("\"pages\":\(pages)") }
        if let output { fields.append("\"output\":" + quote(output)) }
        if let error { fields.append("\"error\":" + quote(error)) }
        let line = "{" + fields.joined(separator: ",") + "}\n"

        gate.lock()
        defer { gate.unlock() }
        // ログが書けなくても分割そのものは止めない
        let files = FileManager.default
        do {
            try files.createDirectory(at: directory, withIntermediateDirectories: true)
            let target = file
            if let size = (try? files.attributesOfItem(atPath: target.path))?[.size] as? UInt64, size > maxBytes {
                let old = directory.appendingPathComponent("split.1.jsonl")
                try? files.removeItem(at: old)
                try files.moveItem(at: target, to: old)
            }
            if !files.fileExists(atPath: target.path) {
                files.createFile(atPath: target.path, contents: nil)
            }
            let handle = try FileHandle(forWritingTo: target)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(line.utf8))
        } catch {
        }
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSxxx"
        return formatter.string(from: Date())
    }

    /// JSON の文字列 (日本語はそのまま・制御文字と " \ だけ逃がす)。
    static func quote(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }
}

/// 分割 1 件をログ付きで実行する。画面とコマンド行の両方がここを通る。
public enum SplitJob {
    public static func newRequestId() -> String { PdfSplitter.shortId() }

    public static func run(
        _ requestId: String,
        _ url: URL,
        options: SplitOptions = SplitOptions(),
        progress: ((_ done: Int, _ total: Int) -> Void)? = nil,
        isCanceled: (() -> Bool)? = nil
    ) throws -> SplitResult {
        let started = Date()
        func elapsed() -> Int { Int(Date().timeIntervalSince(started) * 1000) }
        JsonlLog.write(requestId, "split.start", ok: true, ms: 0, file: url.path)
        do {
            let result = try PdfSplitter.split(url, options: options, progress: progress, isCanceled: isCanceled)
            JsonlLog.write(requestId, "split.done", ok: true, ms: elapsed(),
                           file: url.path, pages: result.pageCount, output: result.outputDirectory.path)
            return result
        } catch SplitError.canceled {
            JsonlLog.write(requestId, "split.canceled", ok: false, ms: elapsed(), file: url.path, error: "canceled")
            throw SplitError.canceled
        } catch SplitError.passwordRequired(let wrong) {
            JsonlLog.write(requestId, "split.password", ok: false, ms: elapsed(), file: url.path,
                           error: wrong ? "wrong password" : "password required")
            throw SplitError.passwordRequired(wrong: wrong)
        } catch {
            let reason = (error as? SplitError)?.message ?? error.localizedDescription
            JsonlLog.write(requestId, "split.failed", ok: false, ms: elapsed(), file: url.path, error: reason)
            throw error
        }
    }
}
