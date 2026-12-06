import Foundation
import PDFKit

/// 分割の指定。
public struct SplitOptions: Sendable {
    /// 出力フォルダーを作る場所。nil なら元の PDF と同じ場所。
    public var outputRoot: URL?
    /// 開くのにパスワードが要る PDF 用。
    public var password: String?

    public init(outputRoot: URL? = nil, password: String? = nil) {
        self.outputRoot = outputRoot
        self.password = password
    }
}

/// 分割の結果。
public struct SplitResult: Sendable {
    public let input: URL
    public let outputDirectory: URL
    public let pageCount: Int
    public let files: [URL]
    public let elapsedMs: Int
}

/// 分割できなかったとき (利用者に見せてよい文面を持つ)。
public enum SplitError: Error, Equatable, Sendable {
    /// 分割できない。
    case failed(String)
    /// 開くのにパスワードが要る。wrong = 渡したパスワードが違った。
    case passwordRequired(wrong: Bool)
    /// 途中で中止した。
    case canceled

    public var message: String {
        switch self {
        case .failed(let text): return text
        case .passwordRequired(let wrong): return wrong ? "パスワードが違います。" : "この PDF を開くにはパスワードが必要です。"
        case .canceled: return "中止しました。"
        }
    }
}

/// PDF を 1 ページずつ別のファイルに分ける。規則は Windows 版 (src/PdfPageSplitter.Core/PdfSplitter.cs) と同じ。
public enum PdfSplitter {
    /// 出力フォルダー名の末尾。「資料.pdf」→「資料_pages」。
    public static let folderSuffix = "_pages"

    /// ページ数を返す。
    public static func pageCount(of url: URL, password: String? = nil) throws -> Int {
        try open(url.standardizedFileURL, password: password).pageCount
    }

    /// url を 1 ページずつに分け、「<元の名前>_pages」フォルダーへ「<元の名前>_p001.pdf」の形で保存する。
    /// 既にあるフォルダーは上書きせず「_pages (2)」のように別名にする。
    /// 途中で失敗・中止したときは、書きかけのフォルダーを残さない (全部できるか、何も残らないか)。
    public static func split(
        _ url: URL,
        options: SplitOptions = SplitOptions(),
        progress: ((_ done: Int, _ total: Int) -> Void)? = nil,
        isCanceled: (() -> Bool)? = nil
    ) throws -> SplitResult {
        let started = Date()
        let input = url.standardizedFileURL
        let document = try open(input, password: options.password)
        let total = document.pageCount

        let stem = input.deletingPathExtension().lastPathComponent
        let root = options.outputRoot?.standardizedFileURL ?? input.deletingLastPathComponent()
        let files = FileManager.default

        let finalDirectory: URL
        let partialDirectory: URL
        do {
            try files.createDirectory(at: root, withIntermediateDirectories: true)
            finalDirectory = uniqueDirectory(root.appendingPathComponent(stem + folderSuffix, isDirectory: true))
            partialDirectory = root.appendingPathComponent(
                finalDirectory.lastPathComponent + ".partial-" + shortId(), isDirectory: true)
            try files.createDirectory(at: partialDirectory, withIntermediateDirectories: false)
        } catch {
            throw SplitError.failed("保存先を作れませんでした: \(error.localizedDescription)")
        }

        let digits = max(3, String(total).count)
        var names: [String] = []
        names.reserveCapacity(total)
        var current = 0
        do {
            for index in 0..<total {
                if isCanceled?() == true { throw SplitError.canceled }
                current = index + 1
                let name = stem + "_p" + String(format: "%0\(digits)d", current) + ".pdf"
                try autoreleasepool {
                    try writePage(of: document, at: index, to: partialDirectory.appendingPathComponent(name))
                }
                names.append(name)
                progress?(current, total)
            }
            try files.moveItem(at: partialDirectory, to: finalDirectory)
        } catch SplitError.canceled {
            try? files.removeItem(at: partialDirectory)
            throw SplitError.canceled
        } catch {
            try? files.removeItem(at: partialDirectory)
            let reason = (error as? SplitError)?.message ?? error.localizedDescription
            throw SplitError.failed("\(current) ページ目の書き出しに失敗しました: \(reason)")
        }

        return SplitResult(
            input: input,
            outputDirectory: finalDirectory,
            pageCount: total,
            files: names.map { finalDirectory.appendingPathComponent($0) },
            elapsedMs: Int(Date().timeIntervalSince(started) * 1000))
    }

    /// 1 ページを書き出し、書いたものを開き直して確かめる (壊れた PDF を黙って作らない)。
    private static func writePage(of document: PDFDocument, at index: Int, to destination: URL) throws {
        guard let page = document.page(at: index), let copy = page.copy() as? PDFPage else {
            throw SplitError.failed("ページを読み出せませんでした。")
        }
        let single = PDFDocument()
        single.insert(copy, at: 0)
        guard single.write(to: destination) else {
            throw SplitError.failed("ファイルを書けませんでした。")
        }
        guard let written = PDFDocument(url: destination), !written.isLocked, written.pageCount == 1 else {
            throw SplitError.failed("書き出したファイルを開き直せませんでした。")
        }
    }

    private static func open(_ url: URL, password: String?) throws -> PDFDocument {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            throw SplitError.failed("ファイルが見つかりません: \(url.path)")
        }
        guard FileManager.default.isReadableFile(atPath: url.path) else {
            throw SplitError.failed("ファイルを読めませんでした: \(url.path)")
        }
        guard let document = PDFDocument(url: url) else {
            throw SplitError.failed("PDF として開けませんでした。")
        }
        if document.isLocked {
            guard let password, !password.isEmpty else { throw SplitError.passwordRequired(wrong: false) }
            guard document.unlock(withPassword: password), !document.isLocked else {
                throw SplitError.passwordRequired(wrong: true)
            }
        }
        guard document.pageCount > 0 else {
            throw SplitError.failed("この PDF にはページがありません。")
        }
        return document
    }

    /// url が空いていればそのまま、あれば「名前 (2)」「名前 (3)」… の最初に空いている名前。
    private static func uniqueDirectory(_ url: URL) -> URL {
        let files = FileManager.default
        if !files.fileExists(atPath: url.path) { return url }
        let parent = url.deletingLastPathComponent()
        var number = 2
        while true {
            let candidate = parent.appendingPathComponent("\(url.lastPathComponent) (\(number))", isDirectory: true)
            if !files.fileExists(atPath: candidate.path) { return candidate }
            number += 1
        }
    }

    static func shortId() -> String {
        String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(8))
    }
}
