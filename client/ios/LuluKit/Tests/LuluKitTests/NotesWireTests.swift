import Foundation
import Testing
@testable import LuluKit

@Test func noteMutationRoundTripsItsEditingTimeAndContent() throws {
    let content = NotePayload(title: "Trip", blocks: [
        .init(id: UUID(), kind: .text, text: "- [ ] Book a ticket"),
        .init(id: UUID(), kind: .file, ref: "artifact://map.pdf@3")
    ])
    let mutation = NoteMutation(id: UUID(), requestId: UUID(), baseRevision: 2, editedAt: 1_700_000_000_001, content: content)
    let saved = try JSONDecoder().decode(NoteMutation.self, from: JSONEncoder().encode(mutation))
    #expect(saved.id == mutation.id)
    #expect(saved.requestId == mutation.requestId)
    #expect(saved.baseRevision == 2)
    #expect(saved.editedAt == mutation.editedAt)
    #expect(saved.content == content)
}

@Test func deletionRoundTripsWithAStableRequestAndReadsOlderRevisions() throws {
    let id = UUID()
    let mutation = NoteMutation(id: id, requestId: UUID(), baseRevision: 3, editedAt: 100,
                                content: NotePayload(title: "", blocks: []), deleted: true)
    let saved = try JSONDecoder().decode(NoteMutation.self, from: JSONEncoder().encode(mutation))
    #expect(saved.requestId == mutation.requestId)
    #expect(saved.deleted == true)
    #expect(saved.content == NotePayload(title: "", blocks: []))

    let gallery = try JSONDecoder().decode(NoteGallery.self, from: Data("""
    {"notes":[{"id":"\(id)","revision":4,"editedAt":100,"updatedAt":200,"deleted":true,"title":"","blocks":[]},
              {"id":"\(UUID())","revision":1,"editedAt":50,"updatedAt":60,"title":"Legacy","blocks":[]}],"pinned":[]}
    """.utf8))
    #expect(gallery.notes.map(\.deleted) == [true, nil])
    let conflict = Data("""
    {"error":"revision_conflict","latest":{"id":"\(id)","revision":4,"editedAt":100,
    "updatedAt":200,"deleted":true,"title":"","blocks":[]}}
    """.utf8)
    let error = try #require(NoteRequestError.response(status: 409, data: conflict) as? NoteConflictError)
    #expect(error.latest == gallery.notes.first)
}

@Test func noteSaveClassifiesConflictAndPermanentFailures() throws {
    let id = UUID()
    let response = Data("""
    {"error":"revision_conflict","latest":{"id":"\(id)","revision":3,
    "editedAt":100,"updatedAt":200,"title":"Cloud","blocks":[]}}
    """.utf8)
    let error = try #require(NoteRequestError.response(status: 409, data: response) as? NoteConflictError)
    #expect(error.latest?.id == id)
    #expect(error.latest?.editedAt == 100)
    #expect(error.latest?.updatedAt == 200)
    let bare = Data(#"{"error":"revision_conflict"}"#.utf8)
    #expect((NoteRequestError.response(status: 409, data: bare) as? NoteConflictError)?.latest == nil)
    for status in [400, 413] {
        let result = NoteRequestError.response(status: status, data: Data()) as? NoteRequestError
        if case .validation? = result {} else { Issue.record("Expected validation failure for \(status)") }
    }
    #expect(NoteRequestError.response(status: 401, data: Data()) as? NoteRequestError == .unauthorized)
    #expect(NoteRequestError.response(status: 503, data: Data()) as? NoteRequestError == .unavailable)
}

@Test @MainActor func replacingDictationPreventsItsOldOwnerFromCancellingTheNewSession() {
    let store = BotStore(botId: "notes", server: URL(string: "https://example.test")!)
    var firstErrors: [String] = []
    var secondErrors: [String] = []
    store.startASR("chat", onEvent: { _ in }, onError: { firstErrors.append($0) })
    store.startASR("note", onEvent: { _ in }, onError: { secondErrors.append($0) })
    #expect(firstErrors.count == 1)
    #expect(secondErrors.isEmpty)
    store.cancelASR("chat")
    store.stop()
    #expect(firstErrors.count == 1)
    #expect(secondErrors.count == 1)
}

@Test func markdownReadSectionsRetainTheirSourceAndTaskOffsets() throws {
    let source = "## 周末\r\n\r\n路线 🗺️\r\n散步。\r\n  - [X] 预约\r\n\r\n| 项目 | 费用 |\r\n| --- | ---: |\r\n| 门票 | 30 |\r\n\r\n~~~text\r\n- [ ] 字面量\r\n~~~"
    let sections = MarkdownBlock.parse(source)
    #expect(sections.map { (source as NSString).substring(with: $0.range) } == [
        "## 周末", "路线 🗺️\r\n散步。", "  - [X] 预约", "| 项目 | 费用 |\r\n| --- | ---: |\r\n| 门票 | 30 |", "~~~text\r\n- [ ] 字面量\r\n~~~"
    ])
    let task = try #require(sections.first { if case .task = $0.content { true } else { false } })
    guard case .task(let done, let depth, let text, let marker) = task.content else { return }
    #expect(done)
    #expect(depth == 1)
    #expect(text == "预约")
    #expect((source as NSString).substring(with: marker) == "X")
    #expect((source as NSString).replacingCharacters(in: marker, with: " ").contains("  - [ ] 预约"))
    #expect(sections.contains { $0.content == .table([["项目", "费用"], ["门票", "30"]]) })
}

@Test func markdownReturnContinuesTasksAndExitsAnEmptyItem() throws {
    let source = "  - [x] 预约 🎫"
    let caret = NSRange(location: source.utf16.count, length: 0)
    let continued = try #require(MarkdownBlock.listReturn(in: source, replacing: caret))
    #expect(continued.range == caret)
    #expect(continued.text == "\n  - [ ] ")
    let second = source + continued.text
    let empty = try #require(MarkdownBlock.listReturn(in: second, replacing: NSRange(location: second.utf16.count, length: 0)))
    #expect((second as NSString).replacingCharacters(in: empty.range, with: empty.text) == source + "\n")
    let code = "```text\n- [ ] 示例"
    #expect(MarkdownBlock.listReturn(in: code, replacing: NSRange(location: code.utf16.count, length: 0)) == nil)
}

@Test func liveMarkdownUsesTheOriginalUTF16RangesAfterAnEdit() throws {
    for lead in ["中文", "👩🏽‍💻 中文"] {
        let source = "## 标题\r\n\r\n\(lead) **重点**、`命令`和[说明](https://example.com)\r\n\r\n```\r\n**原文**\r\n```"
        let spans = MarkdownBlock.parse(source).flatMap { $0.inlineStyles(in: source) }
        let words = spans.map { (source as NSString).substring(with: $0.range) }
        #expect(words == ["重点", "命令", "说明"])
        #expect(spans.first?.intent.contains(.stronglyEmphasized) == true)
        #expect(spans.dropFirst().first?.intent.contains(.code) == true)
        #expect(spans.last?.isLink == true)
    }
}
