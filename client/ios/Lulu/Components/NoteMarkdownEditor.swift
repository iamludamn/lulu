import LuluKit
import SwiftUI
import UniformTypeIdentifiers

struct NoteMarkdownEditor: UIViewRepresentable {
    let text: String
    let selection: NSRange
    let label: String
    let dictating: Bool
    let dictation: String
    let onText: (String, NSRange) -> Void
    let onSelection: (NSRange) -> Void
    let onEnd: () -> Void
    let onChooseFile: (NSRange) -> Void
    let onPaste: (UIPasteboard, NSRange) -> Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> Editor {
        let view = Editor()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.tintColor = .label
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.isScrollEnabled = false
        view.textContainer.lineFragmentPadding = 0
        view.textContainerInset = .zero
        view.smartDashesType = .no
        view.smartQuotesType = .no
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: Editor, context: Context) {
        let coordinator = context.coordinator
        coordinator.editor = self
        coordinator.syncing = true
        defer { coordinator.syncing = false }
        view.accessibilityLabel = label
        view.onPaste = onPaste
        guard view.markedTextRange == nil else { return }
        if dictating, !dictation.isEmpty, Range(selection, in: text) != nil {
            let preview = NSMutableAttributedString(
                string: (text as NSString).replacingCharacters(in: selection, with: dictation),
                attributes: [.font: view.font ?? UIFont.preferredFont(forTextStyle: .body), .foregroundColor: UIColor.label]
            )
            preview.addAttribute(.foregroundColor, value: UIColor.secondaryLabel,
                                 range: NSRange(location: selection.location, length: dictation.utf16.count))
            if view.attributedText != preview { view.attributedText = preview }
            view.showingDictation = true
            view.selectedRange = NSRange(location: selection.location + dictation.utf16.count, length: 0)
        } else {
            if view.text != text || view.showingDictation {
                view.text = text
                view.showingDictation = false
            }
            if view.selectedRange != selection && NSMaxRange(selection) <= text.utf16.count {
                view.selectedRange = selection
            }
            view.styleMarkdown(text)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: Editor, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0 else { return nil }
        let measured = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: max(22, ceil(measured.height)))
    }

    static func dismantleUIView(_ view: Editor, coordinator: Coordinator) {
        view.delegate = nil
        view.resignFirstResponder()
    }

    final class Editor: UITextView {
        var onPaste: ((UIPasteboard, NSRange) -> Bool)?
        var showingDictation = false {
            didSet { if showingDictation { styledSource = nil } }
        }
        private var styledSource: String?
        private var styledSize: UIContentSizeCategory?
        private var requestedFocus = false

        func styleMarkdown(_ source: String) {
            let size = traitCollection.preferredContentSizeCategory
            guard styledSource != source || styledSize != size else { return }
            styledSource = source
            styledSize = size
            let body = UIFont.preferredFont(forTextStyle: .body, compatibleWith: traitCollection)
            let base: [NSAttributedString.Key: Any] = [.font: body, .foregroundColor: UIColor.label]
            textStorage.beginEditing()
            textStorage.setAttributes(base, range: NSRange(location: 0, length: textStorage.length))
            for block in MarkdownBlock.parse(source) {
                var font = body
                switch block.content {
                case .heading(let level, _):
                    font = .preferredFont(forTextStyle: level <= 2 ? .title3 : .headline, compatibleWith: traitCollection)
                    font = styledFont(font, adding: .traitBold)
                case .code:
                    font = .monospacedSystemFont(ofSize: body.pointSize, weight: .regular)
                    textStorage.addAttribute(.backgroundColor, value: UIColor.secondarySystemFill, range: block.range)
                case .quote, .rule:
                    textStorage.addAttribute(.foregroundColor, value: UIColor.secondaryLabel, range: block.range)
                case .item(_, _, let text), .task(_, _, let text, _):
                    let marker = NSRange(location: block.range.location, length: block.range.length - text.utf16.count)
                    textStorage.addAttribute(.foregroundColor, value: UIColor.secondaryLabel, range: marker)
                default:
                    break
                }
                textStorage.addAttribute(.font, value: font, range: block.range)
                for style in block.inlineStyles(in: source) {
                    var inlineFont = font
                    if style.intent.contains(.code) {
                        inlineFont = .monospacedSystemFont(ofSize: font.pointSize, weight: .regular)
                        textStorage.addAttribute(.backgroundColor, value: UIColor.secondarySystemFill, range: style.range)
                    }
                    var traits: UIFontDescriptor.SymbolicTraits = []
                    if style.intent.contains(.stronglyEmphasized) { traits.insert(.traitBold) }
                    if style.intent.contains(.emphasized) { traits.insert(.traitItalic) }
                    textStorage.addAttribute(.font, value: styledFont(inlineFont, adding: traits), range: style.range)
                    if style.intent.contains(.strikethrough) {
                        textStorage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: style.range)
                    }
                    if style.isLink {
                        textStorage.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: style.range)
                    }
                }
            }
            textStorage.endEditing()
            typingAttributes = base
        }

        private func styledFont(_ font: UIFont, adding traits: UIFontDescriptor.SymbolicTraits) -> UIFont {
            let descriptor = font.fontDescriptor
            guard !traits.isEmpty, let result = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(traits)) else { return font }
            return UIFont(descriptor: result, size: font.pointSize)
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, !requestedFocus else { return }
            requestedFocus = true
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil else { return }
                self.becomeFirstResponder()
            }
        }

        override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
            if action == #selector(paste(_:)) {
                let clipboard = UIPasteboard.general
                if clipboard.hasImages || clipboard.contains(pasteboardTypes: [UTType.fileURL.identifier, UTType.pdf.identifier]) {
                    return true
                }
            }
            return super.canPerformAction(action, withSender: sender)
        }

        override func paste(_ sender: Any?) {
            if onPaste?(UIPasteboard.general, selectedRange) != true { super.paste(sender) }
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var editor: NoteMarkdownEditor
        var syncing = false

        init(_ editor: NoteMarkdownEditor) { self.editor = editor }

        func textViewDidChange(_ view: UITextView) {
            guard !syncing, !editor.dictating, view.markedTextRange == nil else { return }
            editor.onText(view.text, view.selectedRange)
        }

        func textViewDidChangeSelection(_ view: UITextView) {
            guard !syncing, !editor.dictating, view.markedTextRange == nil, view.text == editor.text else { return }
            editor.onSelection(view.selectedRange)
        }

        func textViewDidEndEditing(_ view: UITextView) {
            if !editor.dictating, view.text != editor.text { editor.onText(view.text, view.selectedRange) }
            let finish = editor.onEnd
            DispatchQueue.main.async { finish() }
        }

        func textView(_ view: UITextView, shouldChangeTextInRanges ranges: [NSValue], replacementText text: String) -> Bool {
            guard !editor.dictating else { return false }
            guard text == "\n", ranges.count == 1, let range = ranges.first?.rangeValue,
                  view.markedTextRange == nil,
                  let continuation = MarkdownBlock.listReturn(in: view.text, replacing: range),
                  let start = view.position(from: view.beginningOfDocument, offset: continuation.range.location),
                  let end = view.position(from: start, offset: continuation.range.length),
                  let editRange = view.textRange(from: start, to: end) else { return true }
            view.replace(editRange, withText: continuation.text)
            view.selectedRange = NSRange(location: continuation.range.location + continuation.text.utf16.count, length: 0)
            editor.onText(view.text, view.selectedRange)
            return false
        }

        func textView(_ view: UITextView, editMenuForTextInRanges ranges: [NSValue], suggestedActions: [UIMenuElement]) -> UIMenu? {
            guard !editor.dictating else { return nil }
            let insert = UIAction(title: "插入文件", image: UIImage(systemName: "paperclip")) { [weak self, weak view] _ in
                guard let view else { return }
                self?.editor.onChooseFile(view.selectedRange)
            }
            return UIMenu(children: [insert] + suggestedActions)
        }
    }
}
