import AppKit
import Foundation
import PdfSplitCore

// 起動の仕方 (Windows 版と同じ):
//   pdf-page-splitter [PDF...]                  画面を開く (PDF を渡すと一覧に並んだ状態で開く)
//   pdf-page-splitter --run PDF...              画面を開いてすぐ分割を始める
//   pdf-page-splitter --cli [--out フォルダー] [--password パスワード] [--report 結果.json] PDF...
//                                               画面を出さずに分割する。終了コード 0 = 全部成功 / 1 = 失敗あり / 2 = 指定の誤り
//   pdf-page-splitter --selftest [--report 結果.json]   動作点検 (画面無し・終了コード 0 = OK)
//   pdf-page-splitter --screenshot 画像.png [--run] [--password パスワード] [PDF...]
//                                               画面を PNG に保存して終わる (開発用。窓は画面に出さない。--run を付けると分割し終えた画面)
//   pdf-page-splitter --screenshot-password 画像.png [--run]   パスワードの入力欄を PNG に保存して終わる (開発用。--run で「違います」の版)
//   pdf-page-splitter --screenshot-about 画像.png   「このアプリについて」を PNG に保存して終わる (開発用)
//   --theme light|dark   配色を固定する (既定は macOS の外観に合わせる)

struct Options {
    var files: [String] = []
    var autoRun = false
    var cli = false
    var selfTest = false
    var outputRoot: String?
    var password: String?
    var report: String?
    var screenshot: String?
    var screenshotPassword: String?
    var screenshotAbout: String?
    var theme: String?
    var error: String?

    static func parse(_ arguments: [String]) -> Options {
        var o = Options()
        var index = 0
        func next(_ name: String) -> String? {
            index += 1
            if index < arguments.count { return arguments[index] }
            o.error = "\(name) の後ろに値がありません"
            return nil
        }
        while index < arguments.count {
            let a = arguments[index]
            switch a {
            case "--run": o.autoRun = true
            case "--cli": o.cli = true
            case "--selftest": o.selfTest = true
            case "--out": o.outputRoot = next(a)
            case "--password": o.password = next(a)
            case "--report": o.report = next(a)
            case "--screenshot": o.screenshot = next(a)
            case "--screenshot-password": o.screenshotPassword = next(a)
            case "--screenshot-about": o.screenshotAbout = next(a)
            case "--theme": o.theme = next(a)
            default:
                if a.hasPrefix("-psn_") || a == "-NSDocumentRevisionsDebugMode" || a == "YES" {
                    // Finder や開発ツールが足す引数は読み飛ばす
                } else if a.hasPrefix("--") {
                    o.error = "分からない指定です: \(a)"
                } else {
                    o.files.append(a)
                }
            }
            index += 1
        }
        return o
    }
}

func writeReport(_ path: String?, _ object: [String: Any]) {
    guard let path, !path.isEmpty else { return }
    // 結果ファイルが書けなくても終了コードで成否は伝わる
    if let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) {
        try? data.write(to: URL(fileURLWithPath: path))
    }
}

func runCli(_ o: Options) -> Int32 {
    if o.error != nil || o.files.isEmpty {
        let message = o.error ?? "PDF が指定されていません"
        FileHandle.standardError.write(Data((message + "\n").utf8))
        writeReport(o.report, ["ok": false, "error": message, "results": [Any]()])
        return 2
    }
    let requestId = SplitJob.newRequestId()
    var results: [[String: Any]] = []
    var allOk = true
    for file in o.files {
        let started = Date()
        let url = URL(fileURLWithPath: file)
        do {
            let options = SplitOptions(outputRoot: o.outputRoot.map { URL(fileURLWithPath: $0, isDirectory: true) }, password: o.password)
            let r = try SplitJob.run(requestId, url, options: options)
            results.append(["file": r.input.path, "ok": true, "pages": r.pageCount, "output": r.outputDirectory.path, "ms": r.elapsedMs])
            print("OK  \(r.pageCount) ページ → \(r.outputDirectory.path)")
        } catch {
            allOk = false
            let message = (error as? SplitError)?.message ?? error.localizedDescription
            results.append(["file": url.path, "ok": false, "error": message, "ms": Int(Date().timeIntervalSince(started) * 1000)])
            print("NG  \(url.path): \(message)")
        }
    }
    writeReport(o.report, ["ok": allOk, "requestId": requestId, "results": results])
    return allOk ? 0 : 1
}

func runSelfTest(_ o: Options) -> Int32 {
    let started = Date()
    let (ok, detail) = SelfTest.run()
    JsonlLog.write(SplitJob.newRequestId(), "selftest", ok: ok, ms: Int(Date().timeIntervalSince(started) * 1000), error: ok ? nil : detail)
    print((ok ? "OK  " : "NG  ") + detail)
    writeReport(o.report, ["ok": ok, "detail": detail, "version": AppInfo.version, "system": ProcessInfo.processInfo.operatingSystemVersionString])
    return ok ? 0 : 1
}

let options = Options.parse(Array(CommandLine.arguments.dropFirst()))
if options.selfTest { exit(runSelfTest(options)) }
if options.cli { exit(runCli(options)) }
exit(MainActor.assumeIsolated { runApp(options) })   // ここはメインスレッド
