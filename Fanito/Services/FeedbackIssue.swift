import Foundation

/// 「反馈问题」提交到 GitHub Issue：拼预填网址、生成正文、给存到桌面的日志找一个不重名的文件名。
nonisolated enum FeedbackIssue {
    static let newIssueURL = URL(string: "https://github.com/Seaony/Fanito/issues/new")!
    /// 预填网址的长度上限，超过时正文改走剪贴板，网址里只带标题
    static let urlLimit = 8_000
    static let titleLimit = 80

    struct Draft: Equatable {
        let url: URL
        /// 正文放不进网址时整段放这里，由用户粘贴到 Issue
        let clipboard: String?
    }

    /// 标题取第一行有字的内容，太长截断
    static func title(from text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline)
            .lazy.map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        return line.count > titleLimit ? String(line.prefix(titleLimit - 1)) + "…" : line
    }

    static func body(text: String, environment: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n---\n" + environment
    }

    /// 提示写成 HTML 注释，提交后不会显示
    static func draft(text: String, environment: String, logHint: String?, pasteHint: String,
                      limit: Int = urlLimit) -> Draft {
        let title = title(from: text)
        let body = body(text: text, environment: environment)
        let hint = logHint.map { "\n\n<!-- \($0) -->" } ?? ""
        let full = url(title: title, body: body + hint)
        if full.absoluteString.count <= limit { return Draft(url: full, clipboard: nil) }
        return Draft(url: url(title: title, body: "<!-- \(pasteHint) -->" + hint), clipboard: body)
    }

    // 只留不会被误读的字符：URLComponents 不转义 + 和 &，GitHub 会把 + 读成空格
    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    static func url(title: String, body: String) -> URL {
        func encode(_ value: String) -> String { value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? "" }
        return URL(string: "\(newIssueURL.absoluteString)?title=\(encode(title))&body=\(encode(body))")!
    }

    /// 已有同名文件时照访达的习惯加序号：「Fanito 日志 2.txt」，不覆盖用户以前存的
    static func availableURL(in directory: URL, fileName: String, exists: (URL) -> Bool) -> URL {
        let name = fileName as NSString
        var candidate = directory.appendingPathComponent(fileName)
        var index = 2
        while exists(candidate) {
            candidate = directory.appendingPathComponent("\(name.deletingPathExtension) \(index)")
                .appendingPathExtension(name.pathExtension)
            index += 1
        }
        return candidate
    }
}
