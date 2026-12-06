import AppKit
import PdfSplitCore

/// 配色。--theme light|dark で固定できる (既定は macOS の外観に合わせる)。
@MainActor
enum Theme {
    static func apply(_ name: String?) {
        switch name {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: break
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let options: Options
    private var main: MainWindowController?
    private var about: AboutWindowController?

    init(options: Options) {
        self.options = options
    }

    // Finder から PDF を渡されたとき (application(_:open:)) は起動の完了より先に届くので、画面はここで作っておく
    func applicationWillFinishLaunching(_ notification: Notification) {
        Theme.apply(options.theme)
        NSApp.mainMenu = buildMenu()
        main = MainWindowController(outputRoot: options.outputRoot)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let main else { return }
        main.add(options.files.map { URL(fileURLWithPath: $0) })
        main.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        if options.autoRun { main.startSplit() }
    }

    /// Finder の「このアプリケーションで開く」や、Dock のアイコンに落とされた PDF。一覧に並べる (分割は押してから)。
    func application(_ application: NSApplication, open urls: [URL]) {
        main?.add(urls)
        main?.showWindow(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Dock のアイコンを押されたとき、窓が 1 つも出ていなければメインの窓を出し直す。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // しまってある (Dock に入っている) ときは、macOS が元に戻すのに任せる
        if !flag, let window = main?.window, !window.isMiniaturized { main?.showWindow(nil) }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let main, main.isBusy else { return .terminateNow }
        main.askToStopAndClose(quit: true)   // 進行中の 1 件が止まってから終わる (書きかけを残さないため)
        return .terminateCancel
    }

    @objc func showAbout(_ sender: Any?) {
        if about == nil { about = AboutWindowController() }
        about?.showWindow(nil)
        about?.window?.makeKeyAndOrderFront(nil)
    }

    @objc func addFiles(_ sender: Any?) {
        main?.showWindow(nil)
        main?.chooseFiles()
    }

    @objc func openHome(_ sender: Any?) {
        if let url = URL(string: AppInfo.home) { NSWorkspace.shared.open(url) }
    }

    private func buildMenu() -> NSMenu {
        let bar = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) {
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let sub = NSMenu(title: title)
            items.forEach { sub.addItem($0) }
            holder.submenu = sub
            bar.addItem(holder)
            if title == "ウインドウ" { NSApp.windowsMenu = sub }
        }
        func item(_ title: String, _ action: Selector?, _ key: String = "", target: AnyObject? = nil, modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
            entry.keyEquivalentModifierMask = modifiers
            entry.target = target
            return entry
        }
        menu(AppInfo.name, [
            item("\(AppInfo.name)について", #selector(showAbout(_:)), target: self),
            .separator(),
            item("\(AppInfo.name)を隠す", #selector(NSApplication.hide(_:)), "h"),
            item("ほかを隠す", #selector(NSApplication.hideOtherApplications(_:)), "h", modifiers: [.command, .option]),
            item("すべてを表示", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item("\(AppInfo.name)を終了", #selector(NSApplication.terminate(_:)), "q"),
        ])
        menu("ファイル", [
            item("PDF を追加…", #selector(addFiles(_:)), "o", target: self),
            .separator(),
            item("閉じる", #selector(NSWindow.performClose(_:)), "w"),
        ])
        menu("編集", [
            item("取り消す", Selector(("undo:")), "z"),
            item("やり直す", Selector(("redo:")), "z", modifiers: [.command, .shift]),
            .separator(),
            item("カット", #selector(NSText.cut(_:)), "x"),
            item("コピー", #selector(NSText.copy(_:)), "c"),
            item("ペースト", #selector(NSText.paste(_:)), "v"),
            item("すべてを選択", #selector(NSText.selectAll(_:)), "a"),
        ])
        menu("ウインドウ", [
            item("しまう", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("拡大／縮小", #selector(NSWindow.performZoom(_:))),
        ])
        menu("ヘルプ", [
            item("配布元のページを開く", #selector(openHome(_:)), target: self),
        ])
        return bar
    }
}

/// 画面を開く。--screenshot 系が付いていたら、窓を画面に出さずに PNG に保存して終わる。
@MainActor
func runApp(_ options: Options) -> Int32 {
    let app = NSApplication.shared
    if options.screenshot != nil || options.screenshotPassword != nil || options.screenshotAbout != nil {
        app.setActivationPolicy(.prohibited)   // Dock にも画面にも出さない
        return Snapshot.run(options)
    }
    if let error = options.error {
        app.setActivationPolicy(.regular)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = AppInfo.name
        alert.informativeText = error
        alert.runModal()
        return 2
    }
    let delegate = AppDelegate(options: options)
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
    return 0
}
