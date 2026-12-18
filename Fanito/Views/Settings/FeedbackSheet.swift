import AppKit
import UniformTypeIdentifiers

/// 关于页「反馈问题」弹窗：左边夜空致谢，右边写内容、附诊断日志，然后到 GitHub 提交 Issue。
/// 日志在打开弹窗时就在后台生成，好显示文件大小；提交时存到桌面，再引导用户拖进 Issue。
final class FeedbackSheet: NSObject, NSTextViewDelegate {
    private static var current: FeedbackSheet?

    /// 独立窗口而不是挂在设置上的表单：要能随手拖开，好把日志拖进浏览器。只开一个，已开着就提到前面。
    static func present(on parent: NSWindow, monitor: SystemMonitor, fanController: FanController) {
        if let current {
            current.window.makeKeyAndOrderFront(nil)
            return
        }
        let sheet = FeedbackSheet(monitor: monitor, fanController: fanController)
        current = sheet
        let size = sheet.window.frame.size
        sheet.window.setFrameOrigin(NSPoint(x: parent.frame.midX - size.width / 2, y: parent.frame.midY - size.height / 2))
        sheet.window.makeKeyAndOrderFront(nil)
        sheet.window.makeFirstResponder(sheet.textView)
    }

    private static let width: CGFloat = 640
    private static let skyWidth: CGFloat = 240
    private static let left: CGFloat = 22
    private static let right: CGFloat = 20
    private static let formWidth = width - skyWidth - left - right

    let window: NSWindow
    private let report: Task<String, Never>
    private let form = FeedbackFlippedView()
    private let textView = FeedbackTextView()
    private let composer = FeedbackComposerView()
    private let placeholder: SettingsLabel
    private let subtitle: SettingsLabel
    private let fine: SettingsLabel
    private var go: FanitoFlatButton!
    private var sky: FeedbackSkyView!
    private var height: CGFloat = 0
    private var attachLog = true
    private var submitting = false

    // 每次现取，跟着应用语言走
    private static var scope: String { FanitoLocalization.string("Device and runtime data only") }
    private static var fineWithLog: String {
        FanitoLocalization.string(
            "The log will be saved to your Desktop — drag it into the GitHub issue to upload it. Issues are public; your version and Mac model are added automatically."
        )
    }
    private static var fineWithoutLog: String {
        FanitoLocalization.string("Submitted publicly as a GitHub issue; your version and Mac model are added automatically.")
    }

    private init(monitor: SystemMonitor, fanController: FanController) {
        report = Task { await DiagnosticsReport.generate(monitor: monitor, fanController: fanController) }
        window = NSWindow(contentRect: .zero, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: true)
        placeholder = SettingsLabel(
            FanitoLocalization.string("A problem you ran into, or something you wish it could do. If something broke, tell me what you were doing at the time."),
            color: FanitoSettingsTheme.secondaryText, width: Self.formWidth - 20
        )
        placeholder.alphaValue = 0.75
        // 先按最长的「大小 · 范围」量高度，生成完补上大小时卡片不跳
        subtitle = SettingsLabel("999 KB · " + Self.scope, size: 11, color: FanitoSettingsTheme.secondaryText,
                                 width: Self.formWidth - 120)
        fine = SettingsLabel(Self.fineWithLog, size: 11, color: FanitoSettingsTheme.secondaryText, width: Self.formWidth - 2)
        super.init()
        let footer = buildForm()
        let thanks = makeThanks()
        // 两边取高的那边；左边文字长（俄语、英语）时，上面至少留 150pt 给星星
        height = max(height, (thanks.last?.frame.maxY ?? 0) + 150)
        placeButtons(footer, top: height - 16 - 28)
        let content = FeedbackContentView(frame: NSRect(x: 0, y: 0, width: Self.width, height: height))
        sky = FeedbackSkyView(frame: NSRect(x: 0, y: 0, width: Self.skyWidth, height: height),
                              youTitle: FanitoLocalization.string("This one is you"))
        content.addSubview(sky)
        thanks.forEach(content.addSubview)
        form.frame = NSRect(x: Self.skyWidth, y: 0, width: Self.width - Self.skyWidth, height: height)
        content.addSubview(form)
        // 先定窗口大小再放内容：零尺寸窗口会把放进来的视图一起压成 0
        window.setContentSize(content.frame.size)
        window.contentView = content
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = FanitoLocalization.string("Report a problem")
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = true
        }
        window.isMovableByWindowBackground = true
        // 代码建的窗口默认关闭即释放，和这里持有的引用会重复释放
        window.isReleasedWhenClosed = false
        window.initialFirstResponder = textView

        subtitle.stringValue = Self.scope
        Task { [weak self] in
            let text = await self?.report.value
            guard let self, let text else { return }
            let size = FanitoByteFormatting.string(Int64(text.utf8.count), style: .file,
                                                   locale: FanitoLocalization.currentLanguage.locale)
            subtitle.stringValue = size + " · " + Self.scope
        }
    }

    // MARK: - 左边：致谢

    private func makeThanks() -> [NSTextField] {
        let width = Self.skyWidth - 44
        func label(_ text: String, size: CGFloat, weight: NSFont.Weight, alpha: CGFloat, lineHeight: CGFloat?) -> NSTextField {
            let paragraph = NSMutableParagraphStyle()
            if let lineHeight {
                paragraph.minimumLineHeight = lineHeight
                paragraph.maximumLineHeight = lineHeight
            }
            let field = NSTextField(labelWithAttributedString: NSAttributedString(string: text, attributes: [
                .font: NSFont.fanito(ofSize: size, weight: weight),
                .foregroundColor: NSColor(srgbRed: 0.96, green: 0.965, blue: 1, alpha: alpha),
                .paragraphStyle: paragraph
            ]))
            field.preferredMaxLayoutWidth = width
            field.frame.size.width = width
            field.frame.size.height = Self.fittedHeight(field)
            return field
        }
        let headline = label(FanitoLocalization.string("🙇 Thank you so much for your feedback"),
                             size: 15, weight: .semibold, alpha: 1, lineHeight: nil)
        let body = label(FanitoLocalization.string("Fanito is maintained by just me. There’s no test team and no roomful of Macs. Almost every fix and every improvement has started with feedback like this."),
                         size: 12, weight: .regular, alpha: 0.7, lineHeight: 21)
        let closing = label(FanitoLocalization.string("So, truly, thank you."), size: 12, weight: .medium, alpha: 1, lineHeight: 21)
        // 文字贴着底部往上排，星星留在上半截
        var y: CGFloat = 22
        for (field, gap) in [(closing, CGFloat(8)), (body, 8), (headline, 0)] {
            field.frame.origin = NSPoint(x: 22 - field.alignmentRectInsets.left, y: y)
            y += field.frame.height + gap
        }
        return [closing, body, headline]
    }

    // MARK: - 右边：填写

    /// 排好填写区，返回还没摆位置的底部按钮：弹窗高度要等左边量完才定
    private func buildForm() -> [NSButton] {
        let theme = FanitoSettingsTheme.self
        let width = Self.formWidth
        var y: CGFloat = 20

        let title = SettingsLabel(FanitoLocalization.string("What’s on your mind?"), size: 12, weight: .medium)
        title.frame.origin = NSPoint(x: Self.left - title.alignmentRectInsets.left, y: y)
        form.addSubview(title)
        y += title.frame.height + 6

        composer.frame = NSRect(x: Self.left, y: y, width: width, height: 120)
        let scroll = NSScrollView(frame: composer.bounds.insetBy(dx: 1, dy: 1))
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        textView.frame = NSRect(origin: .zero, size: scroll.contentSize)
        textView.minSize = NSSize(width: 0, height: scroll.contentSize.height)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainerInset = NSSize(width: 5, height: 7)
        textView.isRichText = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.font = .fanito(ofSize: 13)
        textView.textColor = theme.primaryText
        textView.delegate = self
        textView.setAccessibilityLabel(title.stringValue)
        textView.onFocusChange = { [weak self] focused in self?.composer.focused = focused }
        scroll.documentView = textView
        composer.addSubview(scroll)
        // 占位文字和正文按同一宽度折行（框宽减去两侧各 1 + 5 + 5 的内边距），高度给足整个输入区
        let insets = placeholder.alignmentRectInsets
        placeholder.frame = NSRect(x: 11 - insets.left, y: 8, width: width - 22 + insets.left + insets.right, height: 120 - 16)
        placeholder.setAccessibilityElement(false)
        composer.addSubview(placeholder)
        form.addSubview(composer)
        y += 120 + 12

        let card = FeedbackCardView()
        let icon = NSImageView(frame: NSRect(x: 12, y: 0, width: 32, height: 32))
        icon.image = NSWorkspace.shared.icon(for: .plainText)
        icon.setAccessibilityElement(false)
        let toggle = FanitoSwitch(isOn: true) { [weak self] on in self?.setAttachLog(on) }
        let name = SettingsLabel(FanitoLocalization.string("Attach diagnostic log"), weight: .medium)
        toggle.setAccessibilityLabel(name.stringValue)
        let textHeight = name.frame.height + 4 + subtitle.frame.height
        let cardHeight = max(32, textHeight, toggle.frame.height) + 20
        card.frame = NSRect(x: Self.left, y: y, width: width, height: cardHeight)
        icon.frame.origin.y = (cardHeight - 32) / 2
        name.frame.origin = NSPoint(x: 56 - name.alignmentRectInsets.left, y: (cardHeight - textHeight) / 2)
        subtitle.frame.origin = NSPoint(x: 56 - subtitle.alignmentRectInsets.left, y: name.frame.maxY + 4)
        // 系统开关自带透明边距，按可见右缘对齐
        toggle.frame.origin = NSPoint(x: width - 12 - toggle.frame.width + 5, y: (cardHeight - toggle.frame.height) / 2)
        [icon, name, subtitle, toggle].forEach(card.addSubview)
        form.addSubview(card)
        y += cardHeight + 8

        fine.frame.origin = NSPoint(x: Self.left + 2 - fine.alignmentRectInsets.left, y: y)
        form.addSubview(fine)
        y += fine.frame.height + 28

        let cancel = FanitoFlatButton(FanitoLocalization.string("Cancel")) { [weak self] in self?.close() }
        cancel.keyEquivalent = "\u{1b}"
        go = FanitoFlatButton(FanitoLocalization.string("Continue on GitHub"), prominent: true,
                              symbol: "chevron.right.dotted.chevron.right", symbolTrailing: true) { [weak self] in self?.submit() }
        go.isEnabled = false
        height = y + 28 + 16
        return [cancel, go]
    }

    private func placeButtons(_ buttons: [NSButton], top: CGFloat) {
        var x = Self.left + Self.formWidth
        for button in buttons.reversed() {
            x -= button.frame.width
            button.frame.origin = NSPoint(x: x, y: top)
            form.addSubview(button)
            x -= 8
        }
    }

    private func setAttachLog(_ on: Bool) {
        attachLog = on
        setFine(on ? Self.fineWithLog : Self.fineWithoutLog, color: FanitoSettingsTheme.secondaryText)
    }

    /// 换了文字（含存桌面失败的报错）要重新量高度，长了往下面的空白里伸，不被裁掉
    private func setFine(_ text: String, color: NSColor) {
        fine.stringValue = text
        fine.textColor = color
        fine.frame.size.height = Self.fittedHeight(fine)
    }

    fileprivate static func fittedHeight(_ field: NSTextField) -> CGFloat {
        ceil(field.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: field.frame.width, height: .greatestFiniteMagnitude)).height)
    }

    func textDidChange(_ notification: Notification) {
        let empty = textView.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        placeholder.isHidden = !textView.string.isEmpty
        setGoEnabled(!empty && !submitting)
    }

    // 按钮外观由布局时重建，改可用状态后要主动刷新
    private func setGoEnabled(_ enabled: Bool) {
        go.isEnabled = enabled
        go.needsLayout = true
    }

    // MARK: - 提交

    private static var environment: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return [
            "Fanito \(version) (\(build))",
            SystemSampler.sysctlString("hw.model") ?? "Mac",
            SystemSampler.sysctlString("machdep.cpu.brand_string") ?? "unknown chip",
            "macOS \(FanitoSystemInfo.versionNumber) (\(FanitoSystemInfo.buildNumber))"
        ].joined(separator: " · ")
    }

    private func submit() {
        guard !submitting else { return }
        submitting = true
        setGoEnabled(false)
        let text = textView.string
        let attach = attachLog
        Task { [weak self] in
            guard let self else { return }
            var saved: URL?
            if attach {
                let report = await report.value
                let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
                let url = FeedbackIssue.availableURL(in: desktop, fileName: FanitoLocalization.string("Fanito Logs.txt")) {
                    FileManager.default.fileExists(atPath: $0.path)
                }
                do {
                    try report.write(to: url, atomically: true, encoding: .utf8)
                    saved = url
                } catch {
                    setFine(FanitoLocalization.format("Couldn’t save the log to your Desktop: %@", error.localizedDescription),
                            color: FanitoSettingsTheme.error)
                    submitting = false
                    setGoEnabled(true)
                    return
                }
            }
            let draft = FeedbackIssue.draft(
                text: text, environment: Self.environment,
                logHint: saved.map { FanitoLocalization.format("Drag “%@” from your Desktop here", $0.lastPathComponent) },
                pasteHint: FanitoLocalization.string("Paste your message here")
            )
            if let clipboard = draft.clipboard {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(clipboard, forType: .string)
            }
            NSWorkspace.shared.open(draft.url)
            sky.sendStar()
            showNextStep(log: saved, copied: draft.clipboard != nil)
        }
    }

    // MARK: - 就差一步

    private func showNextStep(log: URL?, copied: Bool) {
        form.subviews.forEach { $0.removeFromSuperview() }
        var y: CGFloat = 20
        let title = SettingsLabel(FanitoLocalization.string("Almost there"), size: 15, weight: .semibold)
        title.frame.origin = NSPoint(x: Self.left - title.alignmentRectInsets.left, y: y)
        form.addSubview(title)
        y += title.frame.height + 8

        let lead: String = switch (log != nil, copied) {
        case (true, false): FanitoLocalization.string("Your message is already filled in on the GitHub page. Drag the log below into the issue box, then submit.")
        case (true, true): FanitoLocalization.string("Your message was long, so it’s been copied. Paste it into the issue, drag the log below in too, then submit.")
        case (false, false): FanitoLocalization.string("Your message is already filled in on the GitHub page — just submit it.")
        case (false, true): FanitoLocalization.string("Your message was long, so it’s been copied. Paste it into the issue, then submit.")
        }
        let leadLabel = SettingsLabel(lead, size: 12, color: FanitoSettingsTheme.secondaryText, width: Self.formWidth)
        leadLabel.frame.origin = NSPoint(x: Self.left - leadLabel.alignmentRectInsets.left, y: y)
        form.addSubview(leadLabel)
        y += leadLabel.frame.height + 14

        var buttons: [NSButton] = []
        if let log {
            let tile = FeedbackLogTile(url: log, width: Self.formWidth)
            tile.frame.origin = NSPoint(x: Self.left, y: y)
            form.addSubview(tile)
            buttons.append(FanitoFlatButton(FanitoLocalization.string("Show in Finder")) {
                NSWorkspace.shared.activateFileViewerSelecting([log])
            })
        }
        let done = FanitoFlatButton(FanitoLocalization.string("Done"), prominent: true) { [weak self] in self?.close() }
        done.keyEquivalent = "\r"
        buttons.append(done)
        placeButtons(buttons, top: height - 16 - 28)
    }

    private func close() {
        report.cancel()
        window.close()
        Self.current = nil
    }
}

// MARK: - 小部件

private final class FeedbackFlippedView: NSView {
    override var isFlipped: Bool { true }
}

private final class FeedbackContentView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        FanitoSettingsTheme.popover.setFill()
        bounds.fill()
    }
}

private final class FeedbackTextView: NSTextView {
    var onFocusChange: ((Bool) -> Void)?

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { onFocusChange?(true) }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted { onFocusChange?(false) }
        return accepted
    }
}

/// 输入框：比弹窗底色深一档的圆角框，获得焦点时描强调色
private final class FeedbackComposerView: NSView {
    override var isFlipped: Bool { true }
    var focused = false { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        FanitoSettingsTheme.background.setFill()
        path.fill()
        (focused ? FanitoSettingsTheme.accent : FanitoSettingsTheme.border).setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

private final class FeedbackCardView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        FanitoSettingsTheme.surface.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
    }
}

/// 「就差一步」里的日志：可以直接拖进浏览器的 Issue 输入框
private final class FeedbackLogTile: NSView, NSDraggingSource {
    override var isFlipped: Bool { true }
    // 窗口按背景可拖，这里按下是要拖文件
    override var mouseDownCanMoveWindow: Bool { false }
    private let url: URL
    private let icon: NSImage
    private var hovered = false { didSet { needsDisplay = true } }

    init(url: URL, width: CGFloat) {
        self.url = url
        icon = NSWorkspace.shared.icon(forFile: url.path)
        let name = SettingsLabel(url.lastPathComponent, weight: .medium)
        // 右边留给拖动把手，俄语这类长句换行，卡片跟着变高
        let note = SettingsLabel(FanitoLocalization.string("Saved to your Desktop — you can also drag it from here"),
                                 size: 11, color: FanitoSettingsTheme.secondaryText, width: width - 64 - 44)
        let textHeight = name.frame.height + 2 + note.frame.height
        let height = max(64, textHeight + 28)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: height))
        let image = NSImageView(frame: NSRect(x: 16, y: (height - 36) / 2, width: 36, height: 36))
        image.image = icon
        name.frame.origin = NSPoint(x: 64 - name.alignmentRectInsets.left, y: (height - textHeight) / 2)
        note.frame.origin = NSPoint(x: 64 - note.alignmentRectInsets.left, y: name.frame.maxY + 2)
        let grip = NSImageView(frame: NSRect(x: width - 32, y: (height - 16) / 2, width: 16, height: 16))
        grip.image = NSImage(systemSymbolName: "line.3.horizontal", accessibilityDescription: nil)
        grip.contentTintColor = FanitoSettingsTheme.secondaryText
        [image, name, note, grip].forEach {
            $0.setAccessibilityElement(false)
            addSubview($0)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(url.lastPathComponent)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func mouseDragged(with event: NSEvent) {
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        item.setDraggingFrame(NSRect(x: 16, y: (bounds.height - 36) / 2, width: 36, height: 36), contents: icon)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10)
        let accent = FanitoSettingsTheme.accent
        (hovered ? FanitoSettingsTheme.surface.blended(withFraction: 0.07, of: accent) ?? FanitoSettingsTheme.surface
                 : FanitoSettingsTheme.surface).setFill()
        path.fill()
        (hovered ? accent : FanitoSettingsTheme.controlProminent).setStroke()
        path.lineWidth = 1
        path.setLineDash([4, 3], count: 2, phase: 0)
        path.stroke()
    }
}
