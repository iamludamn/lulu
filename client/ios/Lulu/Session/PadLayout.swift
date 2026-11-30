import Foundation

struct PadLayout: Equatable {
    enum WidthTier { case compact, medium, wide }
    enum VoiceMode { case compact, portrait, landscape }
    enum ChatDetailMode { case closed, automatic, expanded }
    enum ChatDetailPlacement { case closed, alongside, full }

    let width: CGFloat
    let height: CGFloat
    let accessibilityText: Bool

    var widthTier: WidthTier {
        if width < 600 { return .compact }
        if width < 880 { return .medium }
        return .wide
    }

    var shortHeight: Bool { height < 520 }
    var formWidth: CGFloat { min(width, 520) }
    var chatWidth: CGFloat { min(width, 632) }
    var chatBubbleMargin: CGFloat { widthTier == .compact ? 24 : 56 }
    var canSplitChat: Bool { widthTier == .wide && width > height && !accessibilityText }
    var chatPaneWidth: CGFloat { min(560, floor(width * 5 / 12)) }
    var panelWidth: CGFloat { min(width, 1024) }
    var galleryWidth: CGFloat { min(width, 1080) }
    var noteWidth: CGFloat { min(width, 660) }
    var readerWidth: CGFloat { min(width, 700) }
    var voiceTranscriptWidth: CGFloat { min(width, 560) }

    func chatDetailPlacement(_ mode: ChatDetailMode) -> ChatDetailPlacement {
        switch mode {
        case .closed: .closed
        case .automatic: canSplitChat ? .alongside : .full
        case .expanded: .full
        }
    }

    var panelColumns: Int {
        switch widthTier {
        case .compact: 1
        case .medium: 2
        case .wide: 3
        }
    }

    func panelSpan(small: Bool, space: Bool) -> Int {
        space ? panelColumns : min(panelColumns, small ? 1 : 2)
    }

    func panelRows<Widget>(_ widgets: [Widget], span: (Widget) -> Int) -> [[Widget]] {
        var rows: [[Widget]] = []
        var remaining = 0
        for widget in widgets {
            let count = span(widget)
            if rows.isEmpty || count > remaining {
                rows.append([])
                remaining = panelColumns
            }
            rows[rows.count - 1].append(widget)
            remaining -= count
        }
        return rows
    }

    var galleryColumns: Int {
        let maxColumns = switch widthTier {
        case .compact: 3
        case .medium: 4
        case .wide: 6
        }
        let minimum: CGFloat = accessibilityText ? 218 : 144
        let fitted = Int((max(0, galleryWidth - 32) + 12) / (minimum + 12))
        return max(1, min(maxColumns, fitted))
    }

    var galleryToolbar: Bool { widthTier != .compact }

    var voiceMode: VoiceMode {
        if widthTier == .compact || height < (accessibilityText ? 640 : 520) { return .compact }
        if widthTier == .wide { return .landscape }
        return .portrait
    }
}
