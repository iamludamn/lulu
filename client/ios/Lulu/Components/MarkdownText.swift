import LuluKit
import SwiftUI

private enum Block {
    case paragraph(String)
    case heading(level: Int, text: String)
    case item(marker: String, depth: Int, text: String, checked: Bool?)
    case quote(String)
    case rule
    case code(language: String, body: String)
    case table([[String]])
}

private extension Block {
    init(_ content: MarkdownBlock.Content) {
        switch content {
        case .paragraph(let text): self = .paragraph(text)
        case .heading(let level, let text): self = .heading(level: level, text: text)
        case .item(let marker, let depth, let text): self = .item(marker: marker, depth: depth, text: text, checked: nil)
        case .task(let done, let depth, let text, _): self = .item(marker: "", depth: depth, text: text, checked: done)
        case .quote(let text): self = .quote(text)
        case .rule: self = .rule
        case .code(let language, let body): self = .code(language: language, body: body)
        case .table(let rows): self = .table(rows)
        }
    }
}

private func parse(_ text: String) -> [Block] {
    var result: [Block] = []
    var prose: [String] = []
    var table: [String] = []
    var fence: (language: String, lines: [String])?
    func flushProse() {
        if !prose.isEmpty { result.append(.paragraph(prose.joined(separator: "\n"))) }
        prose = []
    }
    func flushTable() {
        if !table.isEmpty { result.append(.table(cells(of: table))) }
        table = []
    }
    for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
        let line = String(raw)
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if var open = fence {
            if trimmed.hasPrefix("```") {
                result.append(.code(language: open.language, body: open.lines.joined(separator: "\n")))
                fence = nil
            } else {
                open.lines.append(line)
                fence = open
            }
            continue
        }
        if trimmed.hasPrefix("|") {
            flushProse()
            table.append(trimmed)
            continue
        }
        flushTable()
        let depth = (line.count - line.drop(while: { $0 == " " }).count) / 2
        if trimmed.hasPrefix("```") {
            flushProse()
            fence = (trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces), [])
        } else if trimmed.isEmpty {
            flushProse()
        } else if let block = heading(trimmed) ?? rule(trimmed) ?? item(trimmed, depth: depth) {
            flushProse()
            result.append(block)
        } else if trimmed.hasPrefix(">") {
            flushProse()
            let body = trimmed.dropFirst().trimmingCharacters(in: .whitespaces)
            if case .quote(let previous)? = result.last {
                result[result.count - 1] = .quote(previous + "\n" + body)
            } else {
                result.append(.quote(body))
            }
        } else {
            prose.append(line)
        }
    }
    flushProse()
    flushTable()
    if let fence { result.append(.code(language: fence.language, body: fence.lines.joined(separator: "\n"))) }
    return result
}

private func heading(_ line: String) -> Block? {
    let level = line.prefix(while: { $0 == "#" }).count
    guard (1...6).contains(level), line.dropFirst(level).first == " " else { return nil }
    return .heading(level: level, text: line.dropFirst(level).trimmingCharacters(in: .whitespaces))
}

private func rule(_ line: String) -> Block? {
    guard line.count >= 3, let first = line.first, "-*_".contains(first), line.allSatisfy({ $0 == first }) else { return nil }
    return .rule
}

private func item(_ line: String, depth: Int) -> Block? {
    for bullet in ["- ", "* ", "+ "] where line.hasPrefix(bullet) {
        let text = line.dropFirst(2).drop(while: { $0.isWhitespace })
        let marker = text.prefix(3).lowercased()
        let remainder = text.dropFirst(3)
        if (marker == "[ ]" || marker == "[x]"), remainder.first?.isWhitespace ?? true {
            return .item(marker: "", depth: depth, text: String(remainder.drop(while: { $0.isWhitespace })), checked: marker == "[x]")
        }
        return .item(marker: "•", depth: depth, text: String(line.dropFirst(2)), checked: nil)
    }
    let digits = line.prefix(while: \.isNumber)
    let rest = line.dropFirst(digits.count)
    guard (1...3).contains(digits.count), rest.hasPrefix(". ") || rest.hasPrefix(") ") else { return nil }
    return .item(marker: "\(digits).", depth: depth, text: String(rest.dropFirst(2)), checked: nil)
}

private func cells(of lines: [String]) -> [[String]] {
    lines.compactMap { line in
        var parts = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.first == "" { parts.removeFirst() }
        if parts.last == "" { parts.removeLast() }
        let divider = parts.allSatisfy { !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } }
        return divider ? nil : parts
    }
}

func markdownInline(_ text: String) -> AttributedString {
    let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    var result = (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    let code = result.runs.filter { $0.inlinePresentationIntent?.contains(.code) == true }.map(\.range)
    for range in code { result[range].backgroundColor = Color.primary.opacity(0.08) }
    return linkified(result)
}

private let linkDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

func linkified(_ text: AttributedString) -> AttributedString {
    var result = text
    let plain = String(text.characters)
    for match in linkDetector?.matches(in: plain, range: NSRange(plain.startIndex..., in: plain)) ?? [] {
        guard
            let url = match.url,
            let range = Range(match.range, in: plain),
            let lower = AttributedString.Index(range.lowerBound, within: result),
            let upper = AttributedString.Index(range.upperBound, within: result),
            result[lower..<upper].link == nil
        else { continue }
        result[lower..<upper].link = url
    }
    return result
}

struct MarkdownText: View, Equatable {
    let text: String
    var selectable = false
    var document = false
    var airy = false
    var section: MarkdownBlock.Content? = nil
    var tracksScrollPosition = false
    var compactTables = false
    var noteTypography: NoteTypography? = nil

    var body: some View {
        if selectable {
            content.textSelection(.enabled)
        } else {
            content
        }
    }

    private var content: some View {
        let blocks = section.map { [Block($0)] } ?? parse(text)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                view(block).padding(.top, index == 0 ? 0 : gap(blocks[index - 1], block))
            }
        }
        .scrollTargetLayout(isEnabled: tracksScrollPosition)
    }

    private func gap(_ previous: Block, _ next: Block) -> CGFloat {
        switch (previous, next) {
        case (.item, .item): document ? 6 : (airy ? 5 : 4)
        case (_, .heading(let level, _)): document ? (level <= 2 ? 30 : 22) : 14
        case (.heading, _): document ? 10 : 8
        default: document ? 16 : (airy ? 11 : 8)
        }
    }

    private func headingFont(_ level: Int) -> Font {
        guard document else { return level <= 2 ? .title3.bold() : .headline }
        switch level {
        case 1: return .title.weight(.semibold)
        case 2: return .title2.weight(.semibold)
        case 3: return .title3.weight(.semibold)
        default: return .headline
        }
    }

    private func inline(_ source: String, style: UIFont.TextStyle = .body, bold: Bool = false) -> Text {
        var text = markdownInline(source)
        noteTypography?.apply(to: &text, style: style, bold: bold)
        return Text(text)
    }

    @ViewBuilder
    private func view(_ block: Block) -> some View {
        switch block {
        case .paragraph(let text):
            inline(text)
        case .heading(let level, let text):
            inline(text, style: level <= 2 ? .title3 : .headline, bold: true).font(headingFont(level))
        case .item(let marker, let depth, let text, let checked):
            HStack(alignment: .firstTextBaseline, spacing: document ? 10 : 6) {
                if let checked {
                    Text(Image(systemName: checked ? "checkmark.square.fill" : "square"))
                        .foregroundStyle(checked ? Color.accentColor : .secondary)
                        .accessibilityLabel(checked ? "已完成" : "未完成")
                } else {
                    Text(marker).monospacedDigit().foregroundStyle(.secondary)
                }
                inline(text)
            }
            .padding(.leading, CGFloat(depth) * (document ? 22 : 16))
        case .quote(let text):
            HStack(spacing: document ? 14 : 8) {
                Capsule().fill(document ? AnyShapeStyle(Color.accentColor.opacity(0.6)) : AnyShapeStyle(.tertiary)).frame(width: 3)
                inline(text).foregroundStyle(.secondary).italic(document)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .rule:
            Divider().padding(.vertical, document ? 14 : 4)
        case .code(let language, let body):
            CodeBlock(language: language, code: body)
        case .table(let rows):
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        GridRow {
                            ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                inline(cell, style: .subheadline, bold: index == 0).fontWeight(index == 0 ? .semibold : .regular)
                            }
                        }
                        if index == 0 { Divider().gridCellColumns(max(row.count, 1)) }
                    }
                }
                .font(.subheadline)
                .padding(10)
                .background(Color.primary.opacity(compactTables ? 0.06 : 0), in: .rect(cornerRadius: 10))
            }
            .background(Color.primary.opacity(compactTables ? 0 : 0.06), in: .rect(cornerRadius: 10))
        }
    }
}

private struct CodeBlock: View {
    let language: String
    let code: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? "code" : language)
                Spacer()
                Button {
                    UIPasteboard.general.string = code
                    copied = true
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 28, height: 24)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copied ? "已拷贝" : "拷贝代码")
            }
            .font(.caption)
            .fontDesign(.default)
            .foregroundStyle(.secondary)
            .padding(.leading, 10)
            .padding(.trailing, 4)
            .padding(.vertical, 2)
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(.footnote, design: .monospaced))
                    .fontDesign(.monospaced)
                    .padding([.horizontal, .bottom], 10)
            }
        }
        .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 10))
        .sensoryFeedback(.success, trigger: copied) { _, new in new }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }
}
