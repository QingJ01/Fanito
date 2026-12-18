import XCTest
@testable import Fanito

final class FeedbackIssueTests: XCTestCase {
    private func query(_ url: URL) -> [String: String] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    func testPrefilledIssueKeepsTextExactlyAndAddsEnvironmentAndLogHint() {
        let text = "\n  拔掉电源后 + 电池显示 0 W & 不更新 #2 = 50%\n第二行 C++ 😀\n"
        let draft = FeedbackIssue.draft(text: text, environment: "Fanito 1.6.1 (161) · Mac15,9", logHint: "拖到这里",
                                        pasteHint: "粘贴到这里")
        XCTAssertNil(draft.clipboard)
        XCTAssertEqual(draft.url.host, "github.com")
        XCTAssertEqual(draft.url.path, "/Seaony/Fanito/issues/new")
        let fields = query(draft.url)
        XCTAssertEqual(fields["title"], "拔掉电源后 + 电池显示 0 W & 不更新 #2 = 50%")
        XCTAssertEqual(fields["body"], """
        拔掉电源后 + 电池显示 0 W & 不更新 #2 = 50%
        第二行 C++ 😀

        ---
        Fanito 1.6.1 (161) · Mac15,9

        <!-- 拖到这里 -->
        """)
        // + 必须转义，否则 GitHub 会读成空格
        XCTAssertFalse(draft.url.absoluteString.contains("+"))
    }

    func testWithoutLogThereIsNoDragHint() {
        let draft = FeedbackIssue.draft(text: "风扇不转", environment: "env", logHint: nil, pasteHint: "粘贴")
        XCTAssertEqual(query(draft.url)["body"], "风扇不转\n\n---\nenv")
    }

    func testLongTextMovesWholeBodyToClipboardAndKeepsTitleAndHints() throws {
        let text = "标题行\n" + String(repeating: "很长的描述", count: 400)
        let draft = FeedbackIssue.draft(text: text, environment: "env", logHint: "拖日志", pasteHint: "粘贴正文")
        let clipboard = try XCTUnwrap(draft.clipboard)
        XCTAssertEqual(clipboard, FeedbackIssue.body(text: text, environment: "env"))
        XCTAssertLessThanOrEqual(draft.url.absoluteString.count, FeedbackIssue.urlLimit)
        let fields = query(draft.url)
        XCTAssertEqual(fields["title"], "标题行")
        XCTAssertEqual(fields["body"], "<!-- 粘贴正文 -->\n\n<!-- 拖日志 -->")
    }

    func testTextJustUnderTheLimitStaysInTheURL() {
        let text = String(repeating: "a", count: 7_000)
        let draft = FeedbackIssue.draft(text: text, environment: "env", logHint: nil, pasteHint: "粘贴")
        XCTAssertNil(draft.clipboard)
        XCTAssertLessThanOrEqual(draft.url.absoluteString.count, FeedbackIssue.urlLimit)
    }

    func testTitleUsesFirstNonEmptyLineAndTruncatesLongLines() {
        XCTAssertEqual(FeedbackIssue.title(from: "\n\n   \n  第一行  \n第二行"), "第一行")
        let long = String(repeating: "长", count: 200)
        let title = FeedbackIssue.title(from: long)
        XCTAssertEqual(title.count, FeedbackIssue.titleLimit)
        XCTAssertTrue(title.hasSuffix("…"))
    }

    func testSavedLogNeverOverwritesAnExistingFile() {
        let desktop = URL(fileURLWithPath: "/Users/test/Desktop", isDirectory: true)
        var taken: Set<String> = []
        let pick = { FeedbackIssue.availableURL(in: desktop, fileName: "Fanito 日志.txt") { taken.contains($0.lastPathComponent) } }
        XCTAssertEqual(pick().lastPathComponent, "Fanito 日志.txt")
        taken = ["Fanito 日志.txt"]
        XCTAssertEqual(pick().lastPathComponent, "Fanito 日志 2.txt")
        taken = ["Fanito 日志.txt", "Fanito 日志 2.txt", "Fanito 日志 3.txt"]
        XCTAssertEqual(pick().lastPathComponent, "Fanito 日志 4.txt")
        XCTAssertEqual(pick().deletingLastPathComponent(), desktop)
    }
}
