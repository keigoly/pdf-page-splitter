import Foundation
import PDFKit
import PdfSplitCore

// 分割のテスト。XCTest は Command Line Tools だけでは使えないので、実行ファイルにしてある。
//   swift run -c release pdf-split-tests <試験用 PDF のフォルダー (../tests/PdfPageSplitter.Tests/fixtures)>
// 終了コード 0 = 全部通過。試験のファイルは一時フォルダーに作り、終わったら消す。

let files = FileManager.default
let work = files.temporaryDirectory.appendingPathComponent("pdf-page-splitter-tests-" + UUID().uuidString.prefix(8), isDirectory: true)
try files.createDirectory(at: work, withIntermediateDirectories: true)
let fixtures: URL? = CommandLine.arguments.count > 1 ? URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true) : nil

var passed = 0
var failed = 0
var failures: [String] = []
var currentTest = ""

func check(_ condition: Bool, _ what: String) {
    if condition {
        passed += 1
    } else {
        failed += 1
        failures.append("\(currentTest): \(what)")
        print("     NG \(what)")
    }
}

func test(_ name: String, _ body: () throws -> Void) {
    currentTest = name
    let before = failed
    do {
        try body()
    } catch {
        failed += 1
        failures.append("\(name): 例外 \(error)")
        print("     NG 例外 \(error)")
    }
    print((failed == before ? "ok  " : "NG  ") + name)
}

/// name の下に新しいフォルダーを作る。
func folder(_ name: String) -> URL {
    let url = work.appendingPathComponent(name, isDirectory: true)
    try? files.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func directories(in url: URL) -> [String] {
    ((try? files.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
        .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        .map(\.lastPathComponent).sorted()
}

func names(in url: URL) -> [String] {
    ((try? files.contentsOfDirectory(atPath: url.path)) ?? []).sorted()
}

struct Inspected {
    var pages = 0
    var width: CGFloat = 0
    var height: CGFloat = 0
    var text = ""
    var rotation = 0
    var annotations = 0
    var encrypted = false
}

func inspect(_ url: URL) -> Inspected {
    guard let document = PDFDocument(url: url), let page = document.page(at: 0) else { return Inspected() }
    let size = page.bounds(for: .mediaBox).size
    return Inspected(pages: document.pageCount, width: size.width, height: size.height, text: page.string ?? "",
                     rotation: page.rotation, annotations: page.annotations.count, encrypted: document.isEncrypted)
}

func splitError(_ body: () throws -> Void) -> SplitError? {
    do {
        try body()
        return nil
    } catch let error as SplitError {
        return error
    } catch {
        return .failed("想定外の例外: \(error)")
    }
}

func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 0.01 }

test("5 ページを 5 個に分ける (名前・ページ数・順番・中身)") {
    let dir = folder("basic")
    let pdf = dir.appendingPathComponent("sample.pdf")
    check(SamplePdf.make(at: pdf, pages: 5), "試験用の PDF を作る")
    let r = try PdfSplitter.split(pdf)
    check(r.pageCount == 5, "pageCount == 5")
    check(r.outputDirectory.path == dir.appendingPathComponent("sample_pages").path, "出力先 = sample_pages (実際: \(r.outputDirectory.path))")
    check(names(in: r.outputDirectory) == ["sample_p001.pdf", "sample_p002.pdf", "sample_p003.pdf", "sample_p004.pdf", "sample_p005.pdf"], "ファイル名")
    for i in 1...5 {
        let got = inspect(r.files[i - 1])
        let want = SamplePdf.size(ofPage: i)
        check(got.pages == 1, "p\(i) は 1 ページ")
        check(near(got.width, want.width) && near(got.height, want.height), "p\(i) の大きさが元の \(i) ページ目と同じ (\(got.width)x\(got.height))")
        check(got.text.contains(SamplePdf.text(ofPage: i)), "p\(i) の本文が元の \(i) ページ目と同じ (\(got.text))")
    }
    check(files.fileExists(atPath: pdf.path), "元の PDF は残っている")
    check(directories(in: dir).count == 1, "書きかけのフォルダーが残っていない")
}

test("同じ PDF をもう一度分けても上書きしない") {
    let dir = folder("again")
    let pdf = dir.appendingPathComponent("sample.pdf")
    SamplePdf.make(at: pdf, pages: 2)
    let r1 = try PdfSplitter.split(pdf)
    let first = r1.files[0]
    let stamp = try files.attributesOfItem(atPath: first.path)[.modificationDate] as? Date
    let r2 = try PdfSplitter.split(pdf)
    check(r2.outputDirectory.lastPathComponent == "sample_pages (2)", "2 回目は sample_pages (2) (実際: \(r2.outputDirectory.lastPathComponent))")
    let r3 = try PdfSplitter.split(pdf)
    check(r3.outputDirectory.lastPathComponent == "sample_pages (3)", "3 回目は sample_pages (3)")
    check((try files.attributesOfItem(atPath: first.path)[.modificationDate] as? Date) == stamp, "1 回目のファイルは触られていない")
}

test("保存先を指定する (無いフォルダーは作る)") {
    let dir = folder("custom")
    let pdf = dir.appendingPathComponent("in.pdf")
    SamplePdf.make(at: pdf, pages: 3)
    let out = work.appendingPathComponent("custom-out/deep/er", isDirectory: true)
    let r = try PdfSplitter.split(pdf, options: SplitOptions(outputRoot: out))
    check(r.outputDirectory.path == out.appendingPathComponent("in_pages").path, "指定した場所に in_pages")
    check(names(in: r.outputDirectory).count == 3, "3 個")
    check(directories(in: dir).isEmpty, "元の場所には何も作らない")
}

test("日本語・空白・点を含む名前、拡張子が大文字・無い名前") {
    let dir = folder("names")
    let jp = dir.appendingPathComponent("資料 その1（最終）.pdf")
    SamplePdf.make(at: jp, pages: 2)
    let r = try PdfSplitter.split(jp)
    check(r.outputDirectory.lastPathComponent == "資料 その1（最終）_pages", "フォルダー名")
    check(files.fileExists(atPath: r.outputDirectory.appendingPathComponent("資料 その1（最終）_p002.pdf").path), "ファイル名")
    let dots = dir.appendingPathComponent("a.b.c.PDF")
    SamplePdf.make(at: dots, pages: 1)
    check(try PdfSplitter.split(dots).files[0].lastPathComponent == "a.b.c_p001.pdf", "a.b.c.PDF → a.b.c_p001.pdf")
    let bare = dir.appendingPathComponent("noext")
    SamplePdf.make(at: bare, pages: 1)
    check(try PdfSplitter.split(bare).outputDirectory.lastPathComponent == "noext_pages", "拡張子なし → noext_pages")
}

test("1 ページだけの PDF") {
    let dir = folder("one")
    let pdf = dir.appendingPathComponent("one.pdf")
    SamplePdf.make(at: pdf, pages: 1)
    let r = try PdfSplitter.split(pdf)
    check(r.files.count == 1 && inspect(r.files[0]).pages == 1, "1 個できる")
}

test("1200 ページ (桁数が 4 桁になる・順番が保たれる)") {
    let dir = folder("big")
    let pdf = dir.appendingPathComponent("big.pdf")
    SamplePdf.make(at: pdf, pages: 1200)
    var reports = 0
    var last = 0
    let r = try PdfSplitter.split(pdf, progress: { done, _ in reports += 1; last = done })
    let made = names(in: r.outputDirectory)
    check(r.pageCount == 1200 && made.count == 1200, "1200 個")
    check(made.first == "big_p0001.pdf" && made.last == "big_p1200.pdf", "4 桁の連番")
    check(reports == 1200 && last == 1200, "進み具合が 1200 回届く")
    for i in [1, 2, 9, 10, 99, 100, 101, 999, 1000, 1200] {
        let got = inspect(r.outputDirectory.appendingPathComponent(made[i - 1]))
        check(got.pages == 1 && near(got.width, SamplePdf.size(ofPage: i).width) && got.text.contains(SamplePdf.text(ofPage: i)), "名前順の \(i) 番目が元の \(i) ページ目")
    }
    print("     (1200 ページ: \(r.elapsedMs) ms)")
}

test("パスワード付き (無し → 要求 / 違う → 違う / 正しい → 分割)") {
    let dir = folder("locked")
    let pdf = dir.appendingPathComponent("locked.pdf")
    check(SamplePdf.make(at: pdf, pages: 3, userPassword: "himitsu", ownerPassword: "owner"), "パスワード付きの PDF を作る")
    check(splitError { _ = try PdfSplitter.split(pdf) } == .passwordRequired(wrong: false), "パスワード無し → 要求")
    check(splitError { _ = try PdfSplitter.split(pdf, options: SplitOptions(password: "chigau")) } == .passwordRequired(wrong: true), "違うパスワード → 違う")
    check(splitError { _ = try PdfSplitter.pageCount(of: pdf) } == .passwordRequired(wrong: false), "ページ数の取得でも要求")
    check(directories(in: dir).isEmpty, "失敗時にフォルダーを作らない")
    let r = try PdfSplitter.split(pdf, options: SplitOptions(password: "himitsu"))
    check(r.pageCount == 3 && names(in: r.outputDirectory).count == 3, "正しいパスワードで 3 個")
    for i in 1...3 {
        let got = inspect(r.files[i - 1])
        check(got.pages == 1 && got.text.contains(SamplePdf.text(ofPage: i)) && !got.encrypted, "p\(i): 中身が元と同じ・できた PDF にパスワードは付かない")
    }
    check(try PdfSplitter.pageCount(of: pdf, password: "himitsu") == 3, "正しいパスワードでページ数 3")
}

test("途中で中止すると何も残らない") {
    let dir = folder("cancel")
    let pdf = dir.appendingPathComponent("c.pdf")
    SamplePdf.make(at: pdf, pages: 20)
    var done = 0
    let error = splitError { _ = try PdfSplitter.split(pdf, progress: { d, _ in done = d }, isCanceled: { done >= 7 }) }
    check(error == .canceled, "中止として返る")
    check(done == 7, "7 ページ書いたところで止まる (実際: \(done))")
    check(directories(in: dir).isEmpty, "書きかけ・完成どちらのフォルダーも無い")
    let r = try PdfSplitter.split(pdf)
    check(r.outputDirectory.lastPathComponent == "c_pages" && r.pageCount == 20, "中止の後にやり直すと c_pages に 20 個")
}

test("PDF でないファイル・無いファイル・フォルダー・0 バイト") {
    let dir = folder("bad")
    let text = dir.appendingPathComponent("text.pdf")
    try Data("これは PDF ではありません".utf8).write(to: text)
    let e1 = splitError { _ = try PdfSplitter.split(text) }
    if case .failed(let message)? = e1 { check(message.contains("開けません"), "PDF でない → 開けません (\(message))") } else { check(false, "PDF でない → failed (実際: \(String(describing: e1)))") }
    let e2 = splitError { _ = try PdfSplitter.split(dir.appendingPathComponent("nai.pdf")) }
    if case .failed(let message)? = e2 { check(message.contains("見つかりません"), "無いファイル → 見つかりません") } else { check(false, "無いファイル → failed") }
    let e3 = splitError { _ = try PdfSplitter.split(dir) }
    if case .failed(let message)? = e3 { check(message.contains("見つかりません"), "フォルダー → 見つかりません") } else { check(false, "フォルダー → failed") }
    let empty = dir.appendingPathComponent("empty.pdf")
    files.createFile(atPath: empty.path, contents: Data())
    if case .failed? = splitError({ _ = try PdfSplitter.split(empty) }) { check(true, "") } else { check(false, "0 バイト → failed") }
    if case .failed? = splitError({ _ = try PdfSplitter.pageCount(of: text) }) { check(true, "") } else { check(false, "PDF でない → ページ数の取得も failed") }
    check(directories(in: dir).isEmpty, "失敗時にフォルダーを作らない")
}

test("保存先がファイルと同じ名前で塞がっているとき") {
    let dir = folder("blocked")
    let pdf = dir.appendingPathComponent("b.pdf")
    SamplePdf.make(at: pdf, pages: 2)
    try Data("x".utf8).write(to: dir.appendingPathComponent("b_pages"))
    let r = try PdfSplitter.split(pdf)
    check(r.outputDirectory.lastPathComponent == "b_pages (2)", "b_pages (2) に逃がす")
}

test("書き込めない保存先は、何も残さずに知らせる") {
    let dir = folder("readonly")
    let pdf = dir.appendingPathComponent("r.pdf")
    SamplePdf.make(at: pdf, pages: 2)
    let locked = folder("readonly-out")
    try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
    defer { try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
    let error = splitError { _ = try PdfSplitter.split(pdf, options: SplitOptions(outputRoot: locked)) }
    if case .failed(let message)? = error { check(message.contains("保存先"), "保存先を作れません (\(message))") } else { check(false, "failed になる (実際: \(String(describing: error)))") }
    check(names(in: locked).isEmpty, "保存先に何も残らない")
}

test("回転・リンク・注釈を引き継ぐ (編集を禁じた PDF でも)") {
    let dir = folder("rotate")
    let base = dir.appendingPathComponent("base.pdf")
    SamplePdf.make(at: base, pages: 4)
    guard let document = PDFDocument(url: base) else { check(false, "試験用の PDF を開く"); return }
    for (index, angle) in [0, 90, 180, 270].enumerated() { document.page(at: index)?.rotation = angle }
    let link = PDFAnnotation(bounds: CGRect(x: 20, y: 80, width: 100, height: 20), forType: .link, withProperties: nil)
    link.url = URL(string: "https://example.com/")
    document.page(at: 0)?.addAnnotation(link)
    let note = PDFAnnotation(bounds: CGRect(x: 20, y: 120, width: 20, height: 20), forType: .text, withProperties: nil)
    note.contents = "note"
    document.page(at: 0)?.addAnnotation(note)
    let plain = dir.appendingPathComponent("rot.pdf")
    let restricted = dir.appendingPathComponent("rot-restricted.pdf")
    check(document.write(to: plain), "回転つきの PDF を書く")
    check(document.write(to: restricted, withOptions: [.ownerPasswordOption: "owner", .accessPermissionsOption: 0]), "編集を禁じた PDF を書く")
    if let reopened = PDFDocument(url: restricted) {
        check(reopened.isEncrypted && !reopened.isLocked && !reopened.allowsDocumentAssembly, "編集を禁じた PDF になっている (開くのにパスワードは要らない)")
    } else {
        check(false, "編集を禁じた PDF を開く")
    }
    for source in [plain, restricted] {
        let r = try PdfSplitter.split(source)
        let label = source.lastPathComponent
        for (index, angle) in [0, 90, 180, 270].enumerated() {
            let got = inspect(r.files[index])
            check(got.rotation == angle, "\(label) p\(index + 1): 回転 \(angle) (実際: \(got.rotation))")
            check(got.text.contains(SamplePdf.text(ofPage: index + 1)), "\(label) p\(index + 1): 本文")
            check(!got.encrypted, "\(label) p\(index + 1): できた PDF に制限は付かない")
        }
        check(inspect(r.files[0]).annotations == 2, "\(label) p1: リンクと注釈が 2 つ (実際: \(inspect(r.files[0]).annotations))")
        check(inspect(r.files[1]).annotations == 0, "\(label) p2: 注釈なし")
    }
}

test("ログに requestId・フェーズ・所要時間・成否が残る") {
    let logs = folder("logs")
    setenv("PDF_PAGE_SPLITTER_LOG_DIR", logs.path, 1)
    defer { unsetenv("PDF_PAGE_SPLITTER_LOG_DIR") }
    let dir = folder("logged")
    let pdf = dir.appendingPathComponent("資料 \"1\".pdf")
    SamplePdf.make(at: pdf, pages: 2)
    let id = SplitJob.newRequestId()
    _ = try SplitJob.run(id, pdf)
    _ = splitError { _ = try SplitJob.run(id, dir.appendingPathComponent("nai.pdf")) }
    let text = (try? String(contentsOf: JsonlLog.file, encoding: .utf8)) ?? ""
    let lines = text.split(separator: "\n").map(String.init)
    check(lines.count == 4, "4 行 (start/done/start/failed) 実際 \(lines.count)")
    var parsed = 0
    for line in lines {
        if let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
           object["requestId"] as? String == id, object["ts"] is String, object["ms"] is Int, object["ok"] is Bool { parsed += 1 }
    }
    check(parsed == 4, "どの行も JSON として読め、requestId・ts・ms・ok を持つ (\(parsed)/4)")
    check(lines.contains { $0.contains("\"phase\":\"split.done\"") && $0.contains("\"ok\":true") && $0.contains("\"pages\":2") && $0.contains("資料 \\\"1\\\".pdf") }, "done の行 (日本語と \" を含む名前)")
    check(lines.contains { $0.contains("\"phase\":\"split.failed\"") && $0.contains("\"ok\":false") && $0.contains("\"error\":") }, "failed の行")
}

test("自己テスト") {
    let (ok, detail) = SelfTest.run()
    check(ok, "自己テストが通る (\(detail))")
}

if let fixtures {
    test("ほかのツールが作った実物 (MuPDF・pypdf) を分けても中身が壊れない") {
        let dir = folder("fixtures")
        for name in ["plain", "rc4-user", "rc4-owner", "direct-aes256-user", "direct-aes128-owner"] {
            try files.copyItem(at: fixtures.appendingPathComponent(name + ".pdf"), to: dir.appendingPathComponent(name + ".pdf"))
        }
        for name in ["rc4-user", "direct-aes256-user"] {
            check(splitError { _ = try PdfSplitter.split(dir.appendingPathComponent(name + ".pdf")) } == .passwordRequired(wrong: false), "\(name) はパスワードを要求する")
            check(splitError { _ = try PdfSplitter.split(dir.appendingPathComponent(name + ".pdf"), options: SplitOptions(password: "x")) } == .passwordRequired(wrong: true), "\(name) は違うパスワードを断る")
        }
        check(directories(in: dir).isEmpty, "要求の段階ではフォルダーを作らない")
        for (name, password) in [("plain", nil), ("rc4-user", "pw123"), ("rc4-owner", nil), ("direct-aes256-user", "pw123"), ("direct-aes128-owner", nil)] as [(String, String?)] {
            let r = try PdfSplitter.split(dir.appendingPathComponent(name + ".pdf"), options: SplitOptions(password: password))
            check(r.pageCount == 3 && r.files.count == 3, "\(name): 3 ページ")
            for i in 1...3 {
                let got = inspect(r.files[i - 1])
                check(got.pages == 1 && got.text.contains(String(format: "PAGE %d MARK-%03d", i, i)), "\(name) p\(i): 本文が元と同じ (\(got.text.trimmingCharacters(in: .whitespacesAndNewlines)))")
                check(near(got.width, CGFloat(300 + 20 * i)) && near(got.height, 400), "\(name) p\(i): 大きさが元と同じ")
                check(!got.encrypted, "\(name) p\(i): できた PDF は暗号化されていない")
            }
        }
    }
} else {
    print("(試験用 PDF のフォルダーが渡されていないので、ほかのツール製の実物の試験は飛ばした)")
}

try? files.removeItem(at: work)
print("")
print("結果: \(passed) 通過 / \(failed) 失敗")
for failure in failures { print("  NG \(failure)") }
exit(failed == 0 ? 0 : 1)
