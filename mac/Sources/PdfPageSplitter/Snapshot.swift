import AppKit

/// 開発用: 窓を画面に出さないまま、その絵を PNG に保存する (--screenshot 系)。
@MainActor
enum Snapshot {
    static func run(_ options: Options) -> Int32 {
        Theme.apply(options.theme)

        if let path = options.screenshotPassword {
            let (alert, _) = PasswordPrompt.make(fileName: "パスワード付きの資料 2026.pdf", wrong: options.autoRun)
            alert.layout()
            pump(0.3)
            return save(alert.window, to: path)
        }
        if let path = options.screenshotAbout {
            let about = AboutWindowController()
            pump(0.3)
            return about.window.map { save($0, to: path) } ?? 1
        }
        guard let path = options.screenshot else { return 2 }

        let main = MainWindowController(outputRoot: options.outputRoot)
        main.opensFolder = false
        // パスワードは聞かない。--password があれば 1 個につき 1 回だけそれを答え、違っていたら飛ばす
        var answered = Set<String>()
        main.passwordProvider = { name, _, completion in
            if let password = options.password, answered.insert(name).inserted {
                completion(password)
            } else {
                completion(nil)
            }
        }
        main.add(options.files.map { URL(fileURLWithPath: $0) })
        pump(0.3)
        wait(upTo: 30) { main.isCounting }
        if options.autoRun {
            // 画面の「分割する」と同じ道を最後まで通してから保存する (画面の道の点検に使う)
            main.startSplit()
            wait(upTo: 120) { main.isBusy }
        }
        pump(0.3)
        return main.window.map { save($0, to: path) } ?? 1
    }

    private static func pump(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private static func wait(upTo seconds: TimeInterval, while condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(seconds)
        while condition(), Date() < deadline { pump(0.02) }
    }

    /// 窓の枠ごと (タイトルバーを含めて) 描かせて保存する。
    private static func save(_ window: NSWindow, to path: String) -> Int32 {
        guard let content = window.contentView else { return 1 }
        let view = content.superview ?? content
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return 1 }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return 1 }
        do {
            try png.write(to: URL(fileURLWithPath: path))
            return 0
        } catch {
            FileHandle.standardError.write(Data("画像を書けませんでした: \(error.localizedDescription)\n".utf8))
            return 1
        }
    }
}
