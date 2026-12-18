import AppKit

final class AboutSettings: SettingsPage {
    // 导出状态放在页面之外：切走设置页会销毁实例，导出完成时不能再碰旧页面（刷新会通过高度回调改动设置窗口）
    private static var exportError: String?
    private static var isExporting = false
    private static weak var visiblePage: AboutSettings?
    private var exportError: String? { Self.exportError }
    private var isExporting: Bool { Self.isExporting }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    private var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    override func didShow() { Self.visiblePage = self }

    override func didHide() {
        if Self.visiblePage === self { Self.visiblePage = nil }
    }

    override func refresh() {
        let content = NSView()
        let icon = NSImageView(frame: NSRect(x: 0, y: 0, width: 96, height: 96))
        icon.image = NSImage(named: "AppIcon") ?? NSApp.applicationIconImage
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.wantsLayer = true
        icon.layer?.cornerRadius = 96 * 185 / 824
        icon.layer?.cornerCurve = .continuous
        icon.layer?.masksToBounds = true
        icon.setAccessibilityElement(false)

        let secondary = FanitoSettingsTheme.secondaryText
        let versionLabel = SettingsLabel(FanitoLocalization.format("Version %@ (%@)", version, build),
                                         size: 12, color: secondary)
        versionLabel.font = .fanitoDigits(ofSize: 12, weight: .regular)
        versionLabel.sizeToFit()
        // 链接是「标志 + 文字」，和版本号同色同字号，悬停垫底色、光标变小手
        func link(_ url: String, text: String, title: String, logo name: String, side: CGFloat) -> SettingsButton {
            let label = SettingsLabel(text, size: 12, color: secondary)
            label.sizeToFit()
            // 标志两侧各留 2pt，和文字标签自带的内边距一样
            let logo = NSImageView(frame: NSRect(x: 0, y: (label.frame.height - side) / 2, width: side + 4, height: side))
            logo.image = NSImage(named: name)
            logo.imageScaling = .scaleProportionallyUpOrDown
            logo.contentTintColor = secondary
            label.setFrameOrigin(NSPoint(x: logo.frame.maxX, y: 0))
            let content = NSView(frame: NSRect(x: 0, y: 0, width: label.frame.maxX, height: label.frame.height))
            content.addSubview(logo)
            content.addSubview(label)
            let button = SettingsButton(title, font: .fanito(ofSize: 12),
                                        size: NSSize(width: content.frame.width + 4, height: versionLabel.frame.height + 4))
            button.onPress = { NSWorkspace.shared.open(URL(string: url)!) }
            content.setFrameOrigin(NSPoint(x: 2, y: (button.frame.height - content.frame.height) / 2))
            button.addSubview(content)
            return button
        }
        func dot() -> SettingsLabel {
            let dot = SettingsLabel("·", size: 12, color: secondary)
            dot.sizeToFit()
            return dot
        }
        // 圆形的 GitHub 标志比 X 的斜线标志显小，给大一号
        let github = link("https://github.com/Seaony/Fanito", text: "GitHub", title: "GitHub", logo: "GitHubLogo", side: 11)
        let xLink = link("https://x.com/wseaony", text: "@Seaony", title: "X @Seaony", logo: "XLogo", side: 10)
        // 文字标签自带 2pt 内边距，链接外面再多 2pt 悬停边距；按这个补齐，每段之间都空 8pt
        let items: [(NSView, CGFloat)] = [(versionLabel, 0), (dot(), 4), (github, 2), (dot(), 2), (xLink, 2)]
        let rowHeight = items.map(\.0.frame.height).max() ?? 0
        let versionRow = NSView()
        for (item, gap) in items {
            let left = versionRow.subviews.last.map { $0.frame.maxX + gap } ?? 0
            item.setFrameOrigin(NSPoint(x: left, y: (rowHeight - item.frame.height) / 2))
            versionRow.addSubview(item)
        }
        versionRow.setFrameSize(NSSize(width: xLink.frame.maxX, height: rowHeight))

        let check = FanitoFlatButton(
            FanitoLocalization.string("Check for updates"), symbol: "arrow.triangle.2.circlepath"
        ) { [weak self] in self?.updates.checkForUpdates() }
        check.isEnabled = updates.canCheckForUpdates
        let export = FanitoFlatButton(
            FanitoLocalization.string("Export logs"), symbol: "square.and.arrow.up"
        ) { [weak self] in self?.exportDiagnostics() }
        export.isEnabled = !isExporting
        let buttons = NSView()
        for button in [check, export] {
            button.setFrameOrigin(NSPoint(x: buttons.frame.width + (buttons.subviews.isEmpty ? 0 : 8), y: 0))
            buttons.addSubview(button)
            buttons.setFrameSize(NSSize(width: button.frame.maxX, height: button.frame.height))
        }

        var rows: [(NSView, CGFloat)] = [
            (icon, 16),
            (SettingsLabel("Fanito", size: 20, weight: .semibold), 16),
            (SettingsLabel(FanitoLocalization.string("Your Mac’s fans, on your terms."), color: secondary), 4),
            // 版本行比文字高 4pt（链接的悬停底色），离口号看上去仍是 12pt
            (versionRow, 10),
            (buttons, 24)
        ]
        if let message = exportError ?? updates.configurationError.map({ FanitoLocalization.string($0) }) {
            let label = SettingsLabel(
                message, size: 12, color: exportError == nil ? secondary : FanitoSettingsTheme.error, width: 600
            )
            label.alignment = .center
            rows.append((label, 12))
        }
        let height = rows.reduce(CGFloat(16)) { $0 + $1.0.frame.height + $1.1 }
        content.setFrameSize(NSSize(width: 600, height: height))
        var y = height
        for (row, spacing) in rows {
            y -= row.frame.height + spacing
            row.setFrameOrigin(NSPoint(x: (600 - row.frame.width) / 2, y: y))
            content.addSubview(row)
        }
        setSections([content])
    }

    private func exportDiagnostics() {
        guard !isExporting else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = FanitoLocalization.string("Fanito Logs.txt")
        guard panel.runModal() == .OK, let url = panel.url else { return }

        // 读传感器和 log show 在后台跑，导出期间按钮禁用
        Self.isExporting = true
        refresh()
        let (monitor, fanController) = (monitor, fanController)
        Task {
            let report = await DiagnosticsReport.generate(monitor: monitor, fanController: fanController)
            do {
                try report.write(to: url, atomically: true, encoding: .utf8)
                Self.exportError = nil
            } catch {
                Self.exportError = error.localizedDescription
            }
            Self.isExporting = false
            Self.visiblePage?.refresh()
        }
    }
}
