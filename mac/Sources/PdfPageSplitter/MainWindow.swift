import AppKit
import PdfSplitCore
import UniformTypeIdentifiers

enum JobState { case waiting, done, failed }

enum Tone {
    case secondary, accent, success, error

    var color: NSColor {
        switch self {
        case .secondary: return .secondaryLabelColor
        case .accent: return .controlAccentColor
        case .success: return .systemGreen
        case .error: return .systemRed
        }
    }
}

/// 一覧の 1 行 (PDF 1 個)。
@MainActor
final class Job {
    static let waitingText = "待機中"

    let url: URL
    var pages = "…"
    var status = Job.waitingText
    var tone = Tone.secondary
    var state = JobState.waiting
    var output: URL?
    var toolTip: String

    init(url: URL) {
        self.url = url
        toolTip = url.path
    }
}

/// 中止の合図 (画面から立てて、分割の側が 1 ページごとに見る)。
final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isSet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set() {
        lock.lock()
        value = true
        lock.unlock()
    }
}

/// メインの窓。PDF を並べ、保存先を選び、「分割する」で 1 個ずつ分ける。
@MainActor
final class MainWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private static let fileColumn = NSUserInterfaceItemIdentifier("file")
    private static let pagesColumn = NSUserInterfaceItemIdentifier("pages")
    private static let statusColumn = NSUserInterfaceItemIdentifier("status")

    private var jobs: [Job] = []
    private var counting = 0
    private var lastOutput: URL?
    private var closeWhenFinished = false
    private var quitWhenFinished = false
    /// 分割の途中で渡された PDF (Finder の「このアプリケーションで開く」など)。終わってから一覧に足す。
    private var pendingAdds: [URL] = []

    /// 進行中の分割。
    private struct Run {
        let targets: [Job]
        let requestId: String
        let outputRoot: URL?
        let cancel = CancelFlag()
        var index = 0
        var done = 0
        var failed = 0
        var pagesTotal = 0
        var canceled = false
    }
    private var run: Run?

    // ページ数の読み取りと分割を、同じ 1 本の列で順に行う (PDFKit を 2 か所から同時に使わない)
    private let worker = DispatchQueue(label: "jp.keigoly.pdfpagesplitter.work", qos: .userInitiated)

    /// 終わったら保存先を開くか (画面の写しを撮るときは開かない)。
    var opensFolder = true
    /// パスワードの聞き方。既定は窓に付くシート。completion に nil を渡すと、その PDF を飛ばす。
    var passwordProvider: ((_ fileName: String, _ wrong: Bool, _ completion: @escaping (String?) -> Void) -> Void)?

    private let listBox = NSView()
    private let table = JobTableView()
    private let scroll = NSScrollView()
    private let dropZone = DropZoneView()
    private let addButton = NSButton(title: "PDF を追加…", target: nil, action: nil)
    private let removeButton = NSButton(title: "選んだ行を外す", target: nil, action: nil)
    private let clearButton = NSButton(title: "すべて外す", target: nil, action: nil)
    private let sameRadio = NSButton(radioButtonWithTitle: "元の PDF と同じ場所（「PDF の名前_pages」フォルダーを作ります）", target: nil, action: nil)
    private let customRadio = NSButton(radioButtonWithTitle: "場所を指定:", target: nil, action: nil)
    private let pathField = NSTextField()
    private let browseButton = NSButton(title: "参照…", target: nil, action: nil)
    private let openCheck = NSButton(checkboxWithTitle: "終わったら保存先のフォルダーを開く", target: nil, action: nil)
    private let progress = NSProgressIndicator()
    private let statusLabel = NSTextField(labelWithString: "")
    private let cancelButton = NSButton(title: "中止", target: nil, action: nil)
    private let splitButton = NSButton(title: "分割する", target: nil, action: nil)
    // 宛先なしで送る (メニューの「PDF ページ分割について」と同じく AppDelegate が受けて、同じ窓を出す)
    private let aboutLink = LinkButton("このアプリについて", target: nil, action: #selector(AppDelegate.showAbout(_:)))
    private lazy var openLink = LinkButton("保存先を開く", target: self, action: #selector(openLastOutput(_:)))

    var isBusy: Bool { run != nil }
    var isCounting: Bool { counting > 0 }

    init(outputRoot: String?) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 560),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = AppInfo.name
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 620, height: 480)
        super.init(window: window)
        window.delegate = self
        build()
        if let outputRoot, !outputRoot.isEmpty {
            customRadio.state = .on
            sameRadio.state = .off
            pathField.stringValue = outputRoot
        }
        window.setContentSize(NSSize(width: 720, height: 560))
        window.center()
        updateButtons()
    }

    required init?(coder: NSCoder) { nil }

    // MARK: - 画面の組み立て

    private func build() {
        guard let window else { return }
        let root = DropRootView()
        root.canAccept = { [weak self] in self?.isBusy == false }
        root.onInside = { [weak self] inside in self?.setDropHighlight(inside) }
        root.onDrop = { [weak self] urls in self?.add(urls) }
        window.contentView = root

        // 一覧
        func column(_ id: NSUserInterfaceItemIdentifier, _ title: String, width: CGFloat, min: CGFloat, right: Bool = false, grows: Bool = false) {
            let column = NSTableColumn(identifier: id)
            column.title = title
            column.width = width
            column.minWidth = min
            column.resizingMask = grows ? [.autoresizingMask, .userResizingMask] : [.userResizingMask]
            if right { column.headerCell.alignment = .right }
            table.addTableColumn(column)
        }
        column(Self.fileColumn, "ファイル", width: 310, min: 140, grows: true)
        column(Self.pagesColumn, "ページ数", width: 104, min: 70, right: true)
        column(Self.statusColumn, "状態", width: 240, min: 120)
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.allowsMultipleSelection = true
        table.allowsColumnReordering = false
        table.rowHeight = 26
        table.style = .fullWidth
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openRow(_:))
        table.onDelete = { [weak self] in self?.removeSelected(nil) }
        table.setAccessibilityLabel("分割する PDF の一覧")
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        dropZone.onClick = { [weak self] in self?.chooseFiles() }
        for view in [scroll, dropZone] {
            view.translatesAutoresizingMaskIntoConstraints = false
            listBox.addSubview(view)
            NSLayoutConstraint.activate([
                view.topAnchor.constraint(equalTo: listBox.topAnchor),
                view.bottomAnchor.constraint(equalTo: listBox.bottomAnchor),
                view.leadingAnchor.constraint(equalTo: listBox.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: listBox.trailingAnchor),
            ])
        }
        listBox.wantsLayer = true
        listBox.layer?.cornerRadius = 6

        // ボタンと設定
        for (button, action) in [
            (addButton, #selector(chooseFiles)), (removeButton, #selector(removeSelected(_:))), (clearButton, #selector(clearAll(_:))),
            (sameRadio, #selector(outputChanged(_:))), (customRadio, #selector(outputChanged(_:))), (browseButton, #selector(chooseFolder(_:))),
            (cancelButton, #selector(cancel(_:))), (splitButton, #selector(split(_:))),
        ] {
            button.target = self
            button.action = action
        }
        sameRadio.state = .on
        openCheck.state = .on
        pathField.placeholderString = "保存先のフォルダー"
        pathField.lineBreakMode = .byTruncatingHead
        pathField.setAccessibilityLabel("保存先のフォルダー")
        splitButton.keyEquivalent = "\r"
        splitButton.controlSize = .large
        cancelButton.controlSize = .large
        progress.style = .bar
        progress.isIndeterminate = false
        progress.minValue = 0
        progress.maxValue = 1
        progress.controlSize = .small
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        statusLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        pathField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        pathField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let outputTitle = NSTextField(labelWithString: "保存先")
        outputTitle.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)

        func row(_ views: [NSView]) -> NSStackView {
            let stack = NSStackView(views: views)
            stack.orientation = .horizontal
            stack.alignment = .centerY
            stack.spacing = 8
            stack.distribution = .fill
            return stack
        }
        func spacer() -> NSView {
            let view = NSView()
            view.setContentHuggingPriority(.init(1), for: .horizontal)
            view.setContentCompressionResistancePriority(.init(1), for: .horizontal)
            return view
        }
        let buttons = row([addButton, removeButton, clearButton, spacer()])
        let customRow = row([customRadio, pathField, browseButton])
        let optionsRow = row([openCheck, spacer(), aboutLink])
        let bottomRow = row([statusLabel, openLink, cancelButton, splitButton])

        let rows: [(NSView, CGFloat)] = [
            (listBox, 10), (buttons, 18), (outputTitle, 6), (sameRadio, 6), (customRow, 10), (optionsRow, 14), (progress, 10), (bottomRow, 0),
        ]
        let stack = NSStackView(views: rows.map(\.0))
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        for (view, gap) in rows {
            stack.setCustomSpacing(gap, after: view)
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        listBox.setContentHuggingPriority(.init(1), for: .vertical)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -20),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            listBox.heightAnchor.constraint(greaterThanOrEqualToConstant: 170),
        ])
        window.initialFirstResponder = splitButton
    }

    private func setDropHighlight(_ on: Bool) {
        dropZone.highlighted = on
        listBox.layer?.borderWidth = on && !jobs.isEmpty ? 2 : 0
        listBox.layer?.borderColor = NSColor.controlAccentColor.cgColor
    }

    private func setStatus(_ text: String) {
        statusLabel.stringValue = text
        statusLabel.toolTip = text.isEmpty ? nil : text
    }

    private func updateButtons() {
        let idle = !isBusy
        let any = !jobs.isEmpty
        let custom = customRadio.state == .on
        dropZone.isHidden = any
        scroll.isHidden = !any
        addButton.isEnabled = idle
        removeButton.isEnabled = idle && table.numberOfSelectedRows > 0
        clearButton.isEnabled = idle && any
        sameRadio.isEnabled = idle
        customRadio.isEnabled = idle
        pathField.isEnabled = idle && custom
        browseButton.isEnabled = idle && custom
        openCheck.isEnabled = idle
        splitButton.isEnabled = idle && jobs.contains { $0.state != .done }
        cancelButton.isHidden = idle
        openLink.isHidden = !(idle && lastOutput != nil)
    }

    // MARK: - 一覧

    func numberOfRows(in tableView: NSTableView) -> Int { jobs.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let id = tableColumn?.identifier, jobs.indices.contains(row) else { return nil }
        let job = jobs[row]
        let cell = (tableView.makeView(withIdentifier: id, owner: self) as? NSTableCellView) ?? makeCell(id)
        guard let label = cell.textField else { return cell }
        switch id {
        case Self.fileColumn:
            label.stringValue = job.url.lastPathComponent
            label.textColor = .labelColor
        case Self.pagesColumn:
            label.stringValue = job.pages
            label.textColor = .secondaryLabelColor
        default:
            label.stringValue = job.status
            label.textColor = job.tone.color
        }
        cell.toolTip = job.toolTip
        return cell
    }

    private func makeCell(_ id: NSUserInterfaceItemIdentifier) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = id
        let label = NSTextField(labelWithString: "")
        label.translatesAutoresizingMaskIntoConstraints = false
        label.lineBreakMode = id == Self.fileColumn ? .byTruncatingMiddle : .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        cell.addSubview(label)
        cell.textField = label
        var constraints = [
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
        ]
        if id == Self.fileColumn {
            let icon = NSImageView(image: NSWorkspace.shared.icon(for: .pdf))
            icon.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(icon)
            cell.imageView = icon
            constraints += [
                icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 18),
                icon.heightAnchor.constraint(equalToConstant: 18),
                label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            ]
        } else {
            constraints.append(label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4))
            if id == Self.pagesColumn {
                label.alignment = .right
                label.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            }
        }
        NSLayoutConstraint.activate(constraints)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) { updateButtons() }

    private func reload(_ job: Job) {
        guard let row = jobs.firstIndex(where: { $0 === job }) else { return }
        table.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integersIn: 0..<table.numberOfColumns))
    }

    private func setJobStatus(_ job: Job, _ text: String, _ tone: Tone) {
        job.status = text
        job.tone = tone
        reload(job)
    }

    private func markFailed(_ job: Job, _ status: String) {
        job.state = .failed
        job.toolTip = job.url.path + "\n" + status   // 状態の欄に収まらない理由は、行に乗せたときに全文を見せる
        setJobStatus(job, status, .error)
    }

    /// PDF (か、PDF の入ったフォルダー) を一覧に足す。同じファイルは二重に足さない。
    func add(_ urls: [URL]) {
        guard !isBusy else {
            pendingAdds += urls
            return
        }
        var added = 0
        var notPdf = 0
        for raw in urls {
            let url = raw.standardizedFileURL
            var isDirectory: ObjCBool = false
            var candidates = [url]
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
                let inside = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                candidates = inside.filter { $0.pathExtension.lowercased() == "pdf" }
                    .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                    .map(\.standardizedFileURL)
            }
            for candidate in candidates {
                guard candidate.pathExtension.lowercased() == "pdf" else { notPdf += 1; continue }
                if jobs.contains(where: { $0.url.path == candidate.path }) { continue }
                let job = Job(url: candidate)
                jobs.append(job)
                added += 1
                countPages(job)
            }
        }
        table.reloadData()
        if notPdf > 0 {
            setStatus("PDF ではない \(notPdf) 件は追加しませんでした。")
        } else if added > 0 {
            setStatus("\(jobs.count) 件の PDF を分割できます。")
        }
        updateButtons()
    }

    private func countPages(_ job: Job) {
        counting += 1
        let url = job.url
        worker.async { [weak self] in
            var text: String
            var problem: String?
            do {
                text = String(try PdfSplitter.pageCount(of: url))
            } catch SplitError.passwordRequired {
                text = "要パスワード"
            } catch {
                text = "不明"
                problem = (error as? SplitError)?.message ?? error.localizedDescription
            }
            let pages = text
            let trouble = problem
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.counting -= 1
                guard self.jobs.contains(where: { $0 === job }) else { return }
                guard job.state == .waiting, job.status == Job.waitingText else { return }   // もう分割が始まっている
                job.pages = pages
                if let trouble {
                    // 開けない PDF は、分割を押す前に分かるようにしておく
                    job.status = trouble
                    job.tone = .error
                    job.toolTip = job.url.path + "\n" + trouble
                }
                self.reload(job)
            }
        }
    }

    @objc func chooseFiles() {
        guard !isBusy, let window else { return }
        let panel = NSOpenPanel()
        panel.message = "分割する PDF を選ぶ"
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { [weak self] response in
            if response == .OK { self?.add(panel.urls) }
        }
    }

    @objc private func chooseFolder(_ sender: Any?) {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.message = "分割した PDF の保存先"
        panel.prompt = "選ぶ"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.beginSheetModal(for: window) { [weak self] response in
            if response == .OK, let url = panel.url { self?.pathField.stringValue = url.path }
        }
    }

    @objc private func outputChanged(_ sender: NSButton) {
        sameRadio.state = sender === sameRadio ? .on : .off
        customRadio.state = sender === customRadio ? .on : .off
        updateButtons()
        if sender === customRadio { window?.makeFirstResponder(pathField) }
    }

    @objc private func removeSelected(_ sender: Any?) {
        guard !isBusy else { return }
        let selected = table.selectedRowIndexes
        guard !selected.isEmpty else { return }
        jobs = jobs.enumerated().filter { !selected.contains($0.offset) }.map(\.element)
        table.deselectAll(nil)   // 外した行の番号が、残った行の選択として残らないように
        table.reloadData()
        if jobs.isEmpty { clearAll(nil) }
        updateButtons()
    }

    @objc private func clearAll(_ sender: Any?) {
        guard !isBusy else { return }
        jobs.removeAll()
        table.reloadData()
        lastOutput = nil
        setStatus("")
        updateButtons()
    }

    @objc private func openRow(_ sender: Any?) {
        let row = table.clickedRow
        guard jobs.indices.contains(row), let output = jobs[row].output else { return }
        openFolder(output)
    }

    @objc private func openLastOutput(_ sender: Any?) {
        if let lastOutput { openFolder(lastOutput) }
    }

    private func openFolder(_ url: URL) {
        if !NSWorkspace.shared.open(url) {
            setStatus("フォルダーを開けませんでした: \(url.path)")
        }
    }

    // MARK: - 分割

    @objc private func split(_ sender: Any?) { startSplit() }

    @objc private func cancel(_ sender: Any?) {
        run?.cancel.set()
        cancelButton.isEnabled = false
    }

    func startSplit() {
        guard !isBusy else { return }
        let targets = jobs.filter { $0.state != .done }
        guard !targets.isEmpty else { return }
        var outputRoot: URL?
        if customRadio.state == .on {
            let text = pathField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty {
                let alert = NSAlert()
                alert.messageText = "保存先のフォルダーを指定してください。"
                if let window, window.isVisible { alert.beginSheetModal(for: window) } else { setStatus(alert.messageText) }
                return
            }
            outputRoot = URL(fileURLWithPath: (text as NSString).expandingTildeInPath, isDirectory: true)
        }
        run = Run(targets: targets, requestId: SplitJob.newRequestId(), outputRoot: outputRoot)
        cancelButton.isEnabled = true
        updateButtons()
        nextJob()
    }

    private func nextJob() {
        guard let run else { return }
        if run.cancel.isSet { self.run?.canceled = true }   // 中止を押した後は、次の PDF に進まない (パスワードも聞かない)
        if run.canceled || run.cancel.isSet || run.index >= run.targets.count {
            finish()
            return
        }
        let job = run.targets[run.index]
        setJobStatus(job, "分割中…", .accent)
        if let row = jobs.firstIndex(where: { $0 === job }) { table.scrollRowToVisible(row) }
        progress.doubleValue = 0
        attempt(job, password: nil)
    }

    private func attempt(_ job: Job, password: String?) {
        guard let run else { return }
        let url = job.url
        let name = url.lastPathComponent
        let position = run.index + 1
        let count = run.targets.count
        let requestId = run.requestId
        let options = SplitOptions(outputRoot: run.outputRoot, password: password)
        let flag = run.cancel
        worker.async { [weak self] in
            let outcome: Result<SplitResult, Error>
            do {
                outcome = .success(try SplitJob.run(requestId, url, options: options, progress: { done, total in
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.isBusy else { return }   // 終わった後に届いた分は捨てる
                        self.progress.maxValue = Double(total)
                        self.progress.doubleValue = Double(min(done, total))
                        self.setStatus("(\(position)/\(count)) \(name): \(done) / \(total) ページ")
                    }
                }, isCanceled: { flag.isSet }))
            } catch {
                outcome = .failure(error)
            }
            DispatchQueue.main.async { [weak self] in
                self?.finished(job, outcome)
            }
        }
    }

    private func finished(_ job: Job, _ outcome: Result<SplitResult, Error>) {
        guard run != nil else { return }
        switch outcome {
        case .success(let result):
            job.state = .done
            job.output = result.outputDirectory
            job.pages = String(result.pageCount)
            job.toolTip = job.url.path + "\n保存先: " + result.outputDirectory.path + "\n（ダブルクリックで開きます）"
            setJobStatus(job, "完了 → " + result.outputDirectory.lastPathComponent, .success)
            run?.done += 1
            run?.pagesTotal += result.pageCount
        case .failure(SplitError.passwordRequired(let wrong)):
            let ask = passwordProvider ?? { [weak self] name, wrong, completion in self?.askPassword(name, wrong, completion) }
            ask(job.url.lastPathComponent, wrong) { [weak self] entered in
                guard let self, self.run != nil else { return }
                if let entered {
                    self.attempt(job, password: entered)
                } else {
                    self.markFailed(job, "飛ばしました（パスワード未入力）")
                    self.run?.failed += 1
                    self.run?.index += 1
                    self.nextJob()
                }
            }
            return
        case .failure(SplitError.canceled):
            setJobStatus(job, "中止しました", .secondary)
            run?.canceled = true
        case .failure(let error):
            markFailed(job, "失敗: " + ((error as? SplitError)?.message ?? error.localizedDescription))
            run?.failed += 1
        }
        run?.index += 1
        nextJob()
    }

    private func askPassword(_ fileName: String, _ wrong: Bool, _ completion: @escaping (String?) -> Void) {
        guard let window else { completion(nil); return }
        // 窓をしまっていたり、ほかのアプリを使っていたりすると入力欄に気づけないので、窓を戻して Dock で知らせる
        if window.isMiniaturized { window.deminiaturize(nil) }
        if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
        let (alert, field) = PasswordPrompt.make(fileName: fileName, wrong: wrong)
        alert.beginSheetModal(for: window) { response in
            completion(response == .alertFirstButtonReturn ? field.stringValue : nil)
        }
    }

    private func finish() {
        guard let run else { return }
        self.run = nil
        progress.doubleValue = 0

        var summary = run.canceled
            ? "中止しました。完了 \(run.done) 件。"
            : "\(run.done) 件を分割しました（合計 \(run.pagesTotal) ページ）。"
        if run.failed > 0 { summary += " \(run.failed) 件は分割できませんでした。" }
        setStatus(summary)

        // 1 件ならそのフォルダー、複数なら出力フォルダーが並んでいる場所を「保存先」とする
        let outputs = run.targets.filter { $0.state == .done }.compactMap(\.output)
        if let first = outputs.first {
            lastOutput = outputs.count == 1 ? first : first.deletingLastPathComponent()
        }
        updateButtons()

        if closeWhenFinished {
            closeWhenFinished = false
            pendingAdds.removeAll()
            window?.close()
            if quitWhenFinished { NSApp.terminate(nil) }   // ほかの窓 (このアプリについて) が開いていても終わる
            return
        }
        if !pendingAdds.isEmpty {
            let waiting = pendingAdds
            pendingAdds.removeAll()
            add(waiting)
            setStatus(summary)
        }
        if opensFolder, openCheck.state == .on, !outputs.isEmpty, let lastOutput {
            openFolder(lastOutput)
        }
    }

    // MARK: - 閉じる

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard isBusy else { return true }
        askToStopAndClose(quit: false)
        return false   // 進行中の 1 件が止まってから閉じる (書きかけを残さないため)
    }

    /// 分割の途中で閉じる (quit: アプリごと終わる) ときの確認。「中止して閉じる」なら、進行中の 1 件が止まってから閉じる。
    func askToStopAndClose(quit: Bool) {
        guard isBusy, let window else { return }
        if window.attachedSheet != nil {
            // もう何かを聞いている (パスワードなど)。そちらに答えてもらう
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "分割の途中です。中止して閉じますか？"
        alert.addButton(withTitle: "続ける")
        alert.addButton(withTitle: "中止して閉じる")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertSecondButtonReturn else { return }
            if self.isBusy {
                self.closeWhenFinished = true
                self.quitWhenFinished = quit
                self.run?.cancel.set()
            } else {
                self.window?.close()
                if quit { NSApp.terminate(nil) }
            }
        }
    }
}
