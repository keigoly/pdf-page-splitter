import Foundation
import PDFKit

/// 動作点検: 3 ページの PDF を作り、3 個に分けて、中身を確かめる (一時フォルダーの中だけ・終わったら消す)。
public enum SelfTest {
    public static func run() -> (ok: Bool, detail: String) {
        let files = FileManager.default
        let work = files.temporaryDirectory.appendingPathComponent("pdf-page-splitter-selftest-" + PdfSplitter.shortId(), isDirectory: true)
        defer { try? files.removeItem(at: work) }
        do {
            try files.createDirectory(at: work, withIntermediateDirectories: true)
            let source = work.appendingPathComponent("selftest.pdf")
            guard SamplePdf.make(at: source, pages: 3) else { return (false, "試験用の PDF を作れなかった") }
            let result = try PdfSplitter.split(source)
            guard result.pageCount == 3, result.files.count == 3 else {
                return (false, "3 個にならなかった (\(result.files.count) 個)")
            }
            for (index, file) in result.files.enumerated() {
                guard let document = PDFDocument(url: file), document.pageCount == 1, let page = document.page(at: 0) else {
                    return (false, "\(index + 1) 個目が 1 ページの PDF ではない")
                }
                let expected = SamplePdf.text(ofPage: index + 1)
                guard (page.string ?? "").contains(expected) else {
                    return (false, "\(index + 1) 個目の本文が元の \(index + 1) ページ目と違う")
                }
                let size = page.bounds(for: .mediaBox).size
                let want = SamplePdf.size(ofPage: index + 1)
                guard abs(size.width - want.width) < 0.01, abs(size.height - want.height) < 0.01 else {
                    return (false, "\(index + 1) 個目の大きさが元と違う")
                }
            }
            return (true, "3 ページの PDF を 3 個に分割できた (\(result.elapsedMs) ms)")
        } catch {
            return (false, (error as? SplitError)?.message ?? error.localizedDescription)
        }
    }
}
