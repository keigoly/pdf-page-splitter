import AppKit

/// 窓の中身。ここに落とされたファイルを受け取る (窓のどこに落としてもよい)。
final class DropRootView: NSView {
    var canAccept: () -> Bool = { true }
    var onInside: (Bool) -> Void = { _ in }
    var onDrop: ([URL]) -> Void = { _ in }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { nil }

    private func urls(_ sender: NSDraggingInfo) -> [URL] {
        let found = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        return (found as? [URL]) ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard canAccept(), !urls(sender).isEmpty else { return [] }
        onInside(true)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { onInside(false) }

    override func draggingEnded(_ sender: NSDraggingInfo) { onInside(false) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let dropped = urls(sender)
        guard canAccept(), !dropped.isEmpty else { return false }
        onDrop(dropped)
        return true
    }
}

/// 一覧が空のときに出す「ここに PDF をドラッグ＆ドロップ」の枠。クリック (か、選んで space / return) でファイルを選ぶ。
final class DropZoneView: NSView {
    static let title = "ここに PDF をドラッグ＆ドロップ"
    static let sub = "または、ここをクリックして選ぶ（複数選べます）"

    var onClick: () -> Void = {}
    var highlighted = false { didSet { if highlighted != oldValue { needsDisplay = true } } }
    private var hovered = false { didSet { if hovered != oldValue { needsDisplay = true } } }
    private var pressed = false
    private var tracking: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("PDF を選ぶ")
        focusRingType = .exterior
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 10, yRadius: 10).fill()
    }

    override func accessibilityPerformPress() -> Bool {
        onClick()
        return true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func mouseDown(with event: NSEvent) { pressed = true }

    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        if pressed && inside { onClick() }
        pressed = false
    }

    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == " " || event.keyCode == 36 || event.keyCode == 76 {
            onClick()
        } else {
            super.keyDown(with: event)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let frame = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 10, yRadius: 10)
        let accent = NSColor.controlAccentColor
        (highlighted ? accent.withAlphaComponent(0.14) : NSColor.textBackgroundColor.withAlphaComponent(hovered ? 0.9 : 0.55)).setFill()
        frame.fill()
        frame.lineWidth = highlighted ? 2 : 1.5
        frame.setLineDash([6, 4], count: 2, phase: 0)
        (highlighted ? accent : (hovered ? NSColor.secondaryLabelColor : NSColor.tertiaryLabelColor)).setStroke()
        frame.stroke()

        let center = NSMutableParagraphStyle()
        center.alignment = .center
        let title = NSAttributedString(string: Self.title, attributes: [
            .font: NSFont.systemFont(ofSize: 16, weight: .semibold),
            .foregroundColor: highlighted ? accent : NSColor.labelColor,
            .paragraphStyle: center,
        ])
        let sub = NSAttributedString(string: Self.sub, attributes: [
            .font: NSFont.systemFont(ofSize: 12),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: center,
        ])
        let symbol = NSImage.SymbolConfiguration(pointSize: 34, weight: .light)
            .applying(.init(paletteColors: [highlighted ? accent : NSColor.secondaryLabelColor]))
        let icon = NSImage(systemSymbolName: "arrow.down.doc", accessibilityDescription: nil)?.withSymbolConfiguration(symbol)
        let iconSize = icon?.size ?? .zero
        let titleHeight = title.size().height
        let subHeight = sub.size().height
        let total = iconSize.height + 12 + titleHeight + 4 + subHeight
        var top = bounds.midY + total / 2   // 上から順に置く (この View は上下が反転していない)
        if let icon {
            top -= iconSize.height
            icon.draw(in: NSRect(x: bounds.midX - iconSize.width / 2, y: top, width: iconSize.width, height: iconSize.height))
            top -= 12
        }
        top -= titleHeight
        title.draw(in: NSRect(x: 8, y: top, width: bounds.width - 16, height: titleHeight))
        top -= 4 + subHeight
        sub.draw(in: NSRect(x: 8, y: top, width: bounds.width - 16, height: subHeight))
    }
}

/// delete で選んだ行を外せる一覧。
final class JobTableView: NSTableView {
    var onDelete: () -> Void = {}

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 51 || event.keyCode == 117 {   // delete / forward delete
            onDelete()
        } else {
            super.keyDown(with: event)
        }
    }
}

/// 下線なしの、文字だけのボタン (「保存先を開く」「このアプリについて」)。
final class LinkButton: NSButton {
    convenience init(_ title: String, target: AnyObject?, action: Selector) {
        self.init(frame: .zero)
        self.title = title
        self.target = target
        self.action = action
        isBordered = false
        bezelStyle = .inline
        font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        contentTintColor = .linkColor
        attributedTitle = NSAttributedString(string: title, attributes: [
            .foregroundColor: NSColor.linkColor,
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
        ])
        setButtonType(.momentaryChange)
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

/// パスワード付きの PDF を開くときの入力欄 (窓に付くシート)。
@MainActor
enum PasswordPrompt {
    static func make(fileName: String, wrong: Bool) -> (alert: NSAlert, field: NSSecureTextField) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = wrong ? "パスワードが違います。もう一度入力してください。" : "この PDF を開くにはパスワードが必要です。"
        alert.informativeText = fileName
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "パスワード"
        alert.accessoryView = field
        alert.addButton(withTitle: "OK")
        let skip = alert.addButton(withTitle: "この PDF を飛ばす")
        skip.keyEquivalent = "\u{1b}"   // esc
        alert.window.initialFirstResponder = field
        return (alert, field)
    }
}

/// 「このアプリについて」。版・配布元・ライセンスを見せる。
@MainActor
final class AboutWindowController: NSWindowController {
    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 440),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "\(AppInfo.name)について"
        window.isReleasedWhenClosed = false
        super.init(window: window)

        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        let name = NSTextField(labelWithString: AppInfo.name)
        name.font = NSFont.systemFont(ofSize: 18, weight: .semibold)
        let version = NSTextField(labelWithString: "バージョン \(AppInfo.version)（macOS 版）")
        version.textColor = .secondaryLabelColor
        let home = LinkButton(AppInfo.home, target: self, action: #selector(openHome(_:)))
        let note = NSTextField(wrappingLabelWithString: "PDF の読み書きには、macOS に入っている PDFKit を使っています。PDF をどこかへ送ることはありません。")
        note.textColor = .secondaryLabelColor
        note.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)

        let text = NSTextView()
        text.isEditable = false
        text.isSelectable = true
        text.font = NSFont.systemFont(ofSize: 11)
        text.textColor = .labelColor
        text.string = AppInfo.license
        text.textContainerInset = NSSize(width: 6, height: 8)
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        let scroll = NSScrollView()
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        let titles = NSStackView(views: [name, version, home])
        titles.orientation = .vertical
        titles.alignment = .leading
        titles.spacing = 4
        let head = NSStackView(views: [icon, titles])
        head.orientation = .horizontal
        head.alignment = .centerY
        head.spacing = 16

        let content = NSView()
        for view in [head, note, scroll] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 72),
            icon.heightAnchor.constraint(equalToConstant: 72),
            head.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            head.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            head.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -20),
            note.topAnchor.constraint(equalTo: head.bottomAnchor, constant: 14),
            note.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            note.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            scroll.topAnchor.constraint(equalTo: note.bottomAnchor, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
        ])
        window.contentView = content
        window.setContentSize(NSSize(width: 480, height: 440))
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    @objc private func openHome(_ sender: Any?) {
        if let url = URL(string: AppInfo.home) { NSWorkspace.shared.open(url) }
    }
}
