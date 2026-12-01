import AVFoundation
import ImageIO
import LuluKit
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

struct NoteFile: Identifiable {
    let id: String
    let title: String
    let filename: String
    let date: Date
    let summary: String?
    var asset: AssetItem?
    var address: ArtifactAddress? { ArtifactAddress(id) }
    var fileExtension: String { (filename as NSString).pathExtension.lowercased() }
    var isImage: Bool { ["png", "jpg", "jpeg", "heic", "webp", "gif"].contains(fileExtension) }

    init(asset: AssetItem) {
        id = asset.ref
        title = asset.title
        filename = ArtifactAddress(asset.ref).map { URL(fileURLWithPath: $0.name).lastPathComponent } ?? asset.title
        date = Date(timeIntervalSince1970: asset.savedAt / 1000)
        summary = asset.summary
        self.asset = asset
    }

    init?(reference: String) {
        guard let address = ArtifactAddress(reference) else { return nil }
        id = reference
        title = URL(fileURLWithPath: address.name).lastPathComponent
        filename = title
        date = .distantPast
        summary = nil
    }

    private init(id: String, title: String, ext: String, date: Date, summary: String) {
        self.id = "mock:" + id
        self.title = title
        filename = title + "." + ext
        self.date = date
        self.summary = summary
    }

    @MainActor
    static func fixtures(_ store: NoteStore) -> [NoteFile] {
        [
            .init(id: "map", title: "苏州散步地图", ext: "pdf", date: store.sampleDate(day: 0, hour: 9, minute: 32),
                  summary: "平江路 → 拙政园 → 苏州博物馆"),
            .init(id: "coffee", title: "苏州咖啡店清单", ext: "html", date: store.sampleDate(day: -3, hour: 16, minute: 22),
                  summary: "十全街｜有露台\n平江路｜适合歇脚"),
            .init(id: "agenda", title: "周五例会议程", ext: "pdf", date: store.sampleDate(day: -70, hour: 11, minute: 17),
                  summary: "本周进展\n下周安排\n待讨论事项")
        ]
    }
}

struct NoteGalleryView: View {
    let noteStore: NoteStore
    let files: [NoteFile]
    let noteZoom: Namespace.ID
    let botId: String
    let api: Api
    let onOpenNote: (UUID) -> Void
    let newNote: () -> Void
    let onDropFile: (String) -> Void
    @State private var deletion: Note?
    @State private var query = ""
    @State private var previewFile: NoteFile?
    @State private var showsSearch = false
    @State private var galleryPosition = ScrollPosition(idType: String.self)
    @FocusState private var searchFocused: Bool
    @Environment(\.topInset) private var topInset
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openArtifact) private var openArtifact
    @Environment(\.padLayout) private var pad

    private static let locale = Locale(identifier: "zh_CN")
    private var columns: [GridItem] {
        if let pad {
            return Array(repeating: GridItem(.flexible(minimum: 0), spacing: 12, alignment: .top), count: pad.galleryColumns)
        }
        return [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 160 : 102), spacing: 10, alignment: .top)]
    }

    private var entries: [NoteGalleryEntry] {
        let all = noteStore.notes.map(NoteGalleryEntry.note) + files.map(NoteGalleryEntry.file)
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return all
            .filter { term.isEmpty || "\($0.title) \($0.text)".localizedCaseInsensitiveContains(term) }
            .sorted { $0.date > $1.date }
    }

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let matches = entries
        let pinned = matches.filter { noteStore.pinnedIDs.contains($0.id) }
        let unpinned = matches.filter { !noteStore.pinnedIDs.contains($0.id) }
        var groups = Dictionary(grouping: unpinned) { Self.sectionTitle(for: $0.date, today: today, calendar: calendar) }
            .sorted { ($0.value.first?.date ?? .distantPast) > ($1.value.first?.date ?? .distantPast) }
        if !pinned.isEmpty { groups.insert((key: "置顶", value: pinned), at: 0) }
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if pad == nil {
                    Text("片刻思绪")
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                }
                if let error = noteStore.syncError {
                    if noteStore.recoveryError != nil {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Button {
                            Task { await noteStore.retrySync() }
                        } label: {
                            Label(error, systemImage: "arrow.clockwise")
                                .font(.footnote)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .accessibilityHint("轻点重试同步")
                    }
                }
                if groups.isEmpty, noteStore.recoveryError == nil {
                    if query.isEmpty {
                        ContentUnavailableView("还没有笔记", systemImage: "note.text",
                                               description: Text("新建笔记，或把 lulu 在对话里发来的文件收藏到这里。"))
                    } else {
                        ContentUnavailableView.search(text: query)
                    }
                }
                if pad != nil {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                        ForEach(groups, id: \.key) { group in
                            Section {
                                ForEach(group.value) { entry in entryButton(entry).id(entry.id) }
                            } header: {
                                Text(group.key)
                                    .font(.headline)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .accessibilityAddTraits(.isHeader)
                            }
                        }
                    }
                    .scrollTargetLayout()
                } else {
                    ForEach(groups, id: \.key) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(group.key).font(.headline).accessibilityAddTraits(.isHeader)
                            LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                                ForEach(group.value) { entry in entryButton(entry) }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: pad.map { max(0, $0.galleryWidth - 32) } ?? 740)
            .padding(.horizontal, pad == nil ? 16 : 0)
            .padding(.top, 7)
            .frame(maxWidth: pad == nil ? nil : .infinity)
        }
        .scrollPosition($galleryPosition, anchor: .top)
        .onChange(of: query) { _, _ in
            if pad != nil { galleryPosition.scrollTo(edge: .top) }
        }
        .contentMargins(.top, topInset, for: .scrollContent)
        .contentMargins(.horizontal, pad == nil ? 0 : 16, for: .scrollContent)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) {
            if pad?.galleryToolbar == true && (showsSearch || !query.isEmpty) {
                searchField
                    .frame(maxWidth: 480)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if pad?.galleryToolbar != true {
                HStack(alignment: .center, spacing: 9) {
                    searchField
                    if pad != nil {
                        newNoteButton.keyboardShortcut("n", modifiers: .command)
                    } else {
                        newNoteButton
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 7)
            }
        }
        .toolbar {
            if pad?.galleryToolbar == true {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("搜索笔记", systemImage: "magnifyingglass", action: focusSearch)
                        .keyboardShortcut("f", modifiers: .command)
                    Button("新建笔记", systemImage: "square.and.pencil", action: newNote)
                        .keyboardShortcut("n", modifiers: .command)
                        .disabled(noteStore.recoveryError != nil)
                }
            }
        }
        .modifier(NoteDeletionAlert(note: $deletion, store: noteStore))
        .refreshable { await noteStore.retrySync() }
        .sheet(item: $previewFile) { NoteMockFileSheet(file: $0, botId: botId, api: api) }
        .tint(.primary)
    }

    private var controlSize: CGFloat { pad == nil ? noteToolbarButtonSize : 44 }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索笔记", text: $query)
                .focused($searchFocused)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: controlSize)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
            }
        }
        .padding(.leading, 13)
        .padding(.trailing, query.isEmpty ? 13 : 2)
        .frame(height: controlSize)
        .contentShape(.capsule)
        .glassEffect(.regular, in: .capsule)
    }

    private var newNoteButton: some View {
        Button(action: newNote) {
            Image(systemName: "square.and.pencil")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(noteStore.recoveryError == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                .offset(x: -1, y: -1)
                .frame(width: controlSize, height: controlSize)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel("新建笔记")
        .disabled(noteStore.recoveryError != nil)
    }

    private func focusSearch() {
        showsSearch = true
        Task { @MainActor in
            await Task.yield()
            searchFocused = true
        }
    }

    private func galleryCard(_ entry: NoteGalleryEntry) -> some View {
        let time = Self.cardDate(entry.date)
        let isPinned = noteStore.pinnedIDs.contains(entry.id)
        let status = cardStatus(entry)
        let thumbnailShape = RoundedRectangle(cornerRadius: 11)
        let preview = Group {
            switch entry {
            case .note(let note):
                NoteThumbnail(note: note)
            case .file(let file):
                NoteFilePreview(file: file, botId: botId, api: api, compact: true)
            }
        }
        let thumbnail = Group {
            if pad != nil {
                Color.clear.aspectRatio(1.18, contentMode: .fit)
                    .overlay { preview }
            } else {
                preview.frame(height: 102)
            }
        }
        .frame(maxWidth: .infinity)
        .background { NotePaper() }
        .clipShape(thumbnailShape)
        .overlay(thumbnailShape.strokeBorder(.primary.opacity(0.09)))
        .accessibilityHidden(true)
        return VStack(alignment: .leading, spacing: 4) {
            if case .note(let note) = entry {
                thumbnail.matchedTransitionSource(id: note.id, in: noteZoom) {
                    $0.clipShape(thumbnailShape)
                }
            } else {
                thumbnail
            }
            Text(entry.title)
                .font(.footnote.weight(.semibold))
                .lineLimit(pad == nil ? 1 : 2)
            HStack(spacing: 5) {
                if isPinned { Image(systemName: "pin.fill") }
                Text(time)
                Spacer(minLength: 0)
                if let status { Image(systemName: status.icon).foregroundStyle(status.color) }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(entry.title))
        .accessibilityValue(Text([isPinned ? "已置顶" : nil, time, status?.label].compactMap { $0 }.joined(separator: "，")))
    }

    private func cardStatus(_ entry: NoteGalleryEntry) -> (icon: String, label: String, color: Color)? {
        guard case .note(let note) = entry else { return nil }
        if noteStore.hasConflict(note.id) { return ("exclamationmark.icloud", "版本冲突", .orange) }
        if noteStore.rejection(for: note.id) != nil { return ("exclamationmark.circle", "同步需处理", .secondary) }
        if noteStore.hasLocalEdits(note.id) { return ("icloud.and.arrow.up", "等待同步", .secondary) }
        return nil
    }

    @ViewBuilder
    private func entryButton(_ entry: NoteGalleryEntry) -> some View {
        switch entry {
        case .note(let note):
            Button { onOpenNote(note.id) } label: { galleryCard(entry) }
                .buttonStyle(.plain)
                .contextMenu {
                    pinButton(entry)
                    Button("删除笔记", systemImage: "trash", role: .destructive) { deletion = note }
                }
        case .file(let file):
            let source = "gallery-asset-\(file.id)"
            Button {
                if let ref = file.asset?.ref, let address = ArtifactAddress(ref) {
                    openArtifact(address, source)
                } else if file.asset == nil {
                    previewFile = file
                }
            } label: { galleryCard(entry) }
                .buttonStyle(.plain)
                .artifactSource(source, radius: 8)
                .artifactDownloadFeedback(source)
                .contextMenu {
                    pinButton(entry)
                    if let asset = file.asset {
                        Button("拷贝引用", systemImage: "link") { UIPasteboard.general.string = asset.ref }
                        Button("移除", systemImage: "minus.circle", role: .destructive) { onDropFile(asset.origin) }
                    }
                }
        }
    }

    private func pinButton(_ entry: NoteGalleryEntry) -> some View {
        let isPinned = noteStore.pinnedIDs.contains(entry.id)
        return Button(isPinned ? "取消置顶" : "置顶", systemImage: isPinned ? "pin.slash" : "pin") {
            noteStore.togglePin(entry.id)
        }
    }

    private static func sectionTitle(for date: Date, today: Date, calendar: Calendar) -> String {
        let day = calendar.startOfDay(for: date)
        switch calendar.dateComponents([.day], from: day, to: today).day ?? Int.max {
        case ...0: return "今天"
        case 1: return "昨天"
        case 2...7: return "过去 7 天"
        case 8...30: return "过去 30 天"
        default:
            if calendar.isDate(date, equalTo: today, toGranularity: .year) {
                return date.formatted(.dateTime.month(.wide).locale(locale))
            }
            return date.formatted(.dateTime.year().locale(locale))
        }
    }

    private static func cardDate(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) || calendar.isDateInYesterday(date) {
            return date.formatted(.dateTime.hour().minute().locale(locale))
        }
        if calendar.isDate(date, equalTo: .now, toGranularity: .year) {
            return date.formatted(.dateTime.month().day().locale(locale))
        }
        return date.formatted(.dateTime.year().month().day().locale(locale))
    }
}

private struct NoteDeletionAlert: ViewModifier {
    @Binding var note: Note?
    let store: NoteStore

    func body(content: Content) -> some View {
        content.alert("删除笔记？", isPresented: Binding(
            get: { note != nil },
            set: { if !$0 { note = nil } }
        ), presenting: note) { selected in
            Button("删除", role: .destructive) { store.delete(selected.id) }
            Button("取消", role: .cancel) {}
        } message: { selected in
            Text("“\(selected.displayTitle)”将从所有同步设备中删除。")
        }
    }
}

struct NoteThumbnail: View {
    let note: Note

    private var previewText: AttributedString {
        let text = MarkdownBlock.parse(String(note.body.prefix(400))).prefix(3).compactMap { section in
            switch section.content {
            case .paragraph(let text), .heading(_, let text), .quote(let text): text
            case .item(let marker, _, let text): marker + " " + text
            case .task(let done, _, let text, _): (done ? "☑ " : "☐ ") + text
            case .code(_, let body): body
            case .table(let rows): rows.first?.joined(separator: " · ")
            case .rule: nil
            }
        }.joined(separator: "\n")
        var preview = markdownInline(text)
        preview.link = nil
        return preview
    }

    var body: some View {
        let hasBody = !note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let attachmentCount = note.fileIDs.count
        if !hasBody, attachmentCount == 0 {
            Image(systemName: "note.text")
                .font(.title2)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                if hasBody {
                    Text(previewText)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.primary)
                        .lineSpacing(1.5)
                        .lineLimit(6)
                }
                if attachmentCount > 0 {
                    Label("\(attachmentCount) 个附件", systemImage: "paperclip")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .layoutPriority(1)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

struct NoteDetailView: View {
    @Binding var note: Note
    let files: [NoteFile]
    let botId: String
    let api: Api
    let store: BotStore
    let noteStore: NoteStore
    @FocusState private var titleFocused: Bool
    @State private var editing: ParagraphEdit?
    @State private var selection = NSRange(location: 0, length: 0)
    @State private var transcription = VoiceTranscription()
    @State private var dictationPoint: DictationPoint?
    @State private var partial = ""
    @State private var notice: String?
    @State private var continuationID = UUID()
    @State private var fileInsertion: Note.InsertionPoint?
    @State private var sheet: EditorSheet?
    @State private var importsFile = false
    @State private var editorHandle = NoteMarkdownEditor.Handle()
    @State private var deletion: Note?
    @State private var downloads = ArtifactDownloads()
    @State private var previewDocument: ArtifactAddress?
    @State private var previewFile: DownloadedArtifact?
    @State private var previewURL: URL?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.padLayout) private var pad

    private enum EditorSheet: Identifiable {
        case attachment, conflict
        var id: Self { self }
    }

    private var typography: NoteTypography { NoteTypography(category: UIContentSizeCategory(typeSize)) }

    private struct ParagraphEdit {
        let id = UUID()
        let block: UUID
        let before: String
        let after: String
        var text: String

        var source: String { before + text + after }
    }

    private struct DictationPoint {
        let block: UUID
        let source: String
        let range: NSRange
        let editor: UUID?
    }

    private var editingNote: Bool { titleFocused || editing != nil }
    private var dictating: Bool { dictationPoint != nil }
    private var uploading: Bool { noteStore.isUploadingAttachment(in: note.id) }
    private var attachmentError: String? { noteStore.attachmentErrors[note.id] }

    var body: some View {
        let editorBlocks = note.blocks.last?.isText == true
            ? note.blocks : note.blocks + [Note.Block(id: continuationID, content: .text(""))]
        let editor = ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    syncStatus
                    timestamp
                    TextField("新笔记", text: $note.title, axis: .vertical)
                        .font(.title.bold())
                        .focused($titleFocused)
                        .frame(minHeight: pad == nil ? nil : 44, alignment: .leading)
                        .disabled(dictating)
                        .accessibilityLabel("笔记标题")
                    ForEach(editorBlocks) { block in
                        editBlock(block).id(block.id)
                    }
                    if let last = editorBlocks.last, case .text(let text) = last.content, !text.isEmpty {
                        Color.clear
                            .frame(height: 72)
                            .contentShape(.rect)
                            .onTapGesture {
                                guard editing?.block != last.id else { return }
                                beginEditing(last, in: text, range: NSRange(location: text.utf16.count, length: 0))
                            }
                            .accessibilityHidden(true)
                    }
                }
                .frame(maxWidth: pad?.noteWidth ?? 660)
                .padding(.horizontal, 22)
                .padding(.top, 4)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(dictating ? .never : .interactively)
            .onChange(of: dictationPoint?.block) { _, block in
                if let block, editing == nil { proxy.scrollTo(block, anchor: .bottom) }
            }
        }
        let controls = NoteComposer(transcription: transcription, voiceAvailable: store.snapshot.link == .online,
                                    dictating: dictating, uploading: uploading, onAttach: { chooseFile(currentInsertionPoint) },
                                    onMicrophone: toggleVoice, onCancelVoice: cancelVoice)
            .frame(maxWidth: pad?.noteWidth ?? 660)
            .frame(maxWidth: .infinity)
        Group {
            if pad != nil {
                VStack(spacing: 0) {
                    editor.clipped()
                    controls
                }
            } else {
                editor.safeAreaInset(edge: .bottom, spacing: 0) { controls }
            }
        }
        .background { Color.paper.ignoresSafeArea() }
        .toolbarVisibility(.visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if editingNote {
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        cancelVoice()
                        finishEditing()
                    }
                    .accessibilityLabel("完成编辑")
                }
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("更多操作", systemImage: "ellipsis") {
                        Button("删除笔记", systemImage: "trash", role: .destructive) {
                            cancelVoice()
                            deletion = note
                        }
                    }
                }
            }
        }
        .modifier(NoteDeletionAlert(note: $deletion, store: noteStore))
        .onChange(of: note.payload) { _, _ in
            if let editing, !isCurrent(editing) { self.editing = nil }
        }
        .onChange(of: titleFocused) { _, focused in
            if focused { editing = nil }
        }
        .onChange(of: transcription.error) { _, error in
            if let error {
                cancelVoice()
                notice = error
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { cancelVoice() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { notification in
            guard dictating,
                  notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue else { return }
            cancelVoice()
            notice = "听写已中断"
        }
        .onDisappear {
            cancelVoice()
            downloads.cancel()
        }
        .sheet(item: $sheet) { item in
            switch item {
            case .attachment: filePicker
            case .conflict: conflictSheet
            }
        }
        .navigationDestination(item: $previewDocument) { address in
            ArtifactPage(item: address, space: nil, botId: botId, api: api, updates: nil)
        }
        .quickLookPreview($previewURL)
        .onChange(of: previewURL) { _, url in
            if url == nil { previewFile = nil }
        }
        .environment(\.artifactDownloads, downloads)
        .tint(.primary)
    }

    private var timestamp: some View {
        let showsPendingSync = noteStore.hasLocalEdits(note.id) && !noteStore.hasConflict(note.id)
            && noteStore.rejection(for: note.id) == nil && noteStore.syncError == nil
            && attachmentError == nil && notice == nil
        return HStack(spacing: 4) {
            Text(note.date, format: .dateTime.year().month(.wide).day().hour().minute()
                .locale(Locale(identifier: "zh_CN")))
                .font(.caption)
            Image(systemName: "icloud.and.arrow.up")
                .font(.caption2)
                .fixedSize()
                .opacity(showsPendingSync ? 1 : 0)
                .accessibilityLabel("等待同步")
                .accessibilityHidden(!showsPendingSync)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
    }

    private var syncStatus: some View {
        VStack(alignment: .leading, spacing: 9) {
            if noteStore.hasConflict(note.id) {
                Button {
                    cancelVoice()
                    finishEditing()
                    sheet = .conflict
                } label: {
                    HStack(spacing: 8) {
                        Label(noteStore.conflicts[note.id] == nil ? "等待获取云端版本" : "云端有更新，本地编辑已保留",
                              systemImage: "exclamationmark.icloud")
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                    }
                    .frame(minHeight: pad == nil ? nil : 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(11)
                .background(.orange.opacity(0.12), in: .rect(cornerRadius: 10))
                .accessibilityHint("处理版本冲突")
            } else if let error = noteStore.rejection(for: note.id) {
                Label(error, systemImage: "exclamationmark.circle")
                    .foregroundStyle(.secondary)
            } else if noteStore.hasLocalEdits(note.id), let error = noteStore.syncError {
                Label(error, systemImage: "exclamationmark.icloud")
                    .foregroundStyle(.secondary)
            }
            if let attachmentError {
                VStack(alignment: .leading, spacing: 6) {
                    Label(attachmentError, systemImage: "paperclip")
                        .foregroundStyle(.secondary)
                    HStack(spacing: 16) {
                        Button("重试上传") { noteStore.retryAttachment(in: note.id) }
                            .disabled(dictating)
                        Button("放弃附件", role: .cancel) { noteStore.discardAttachment(in: note.id) }
                    }
                }
            }
            if let notice {
                HStack(alignment: .firstTextBaseline) {
                    Label(notice, systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Button("关闭", systemImage: "xmark") { self.notice = nil }
                        .labelStyle(.iconOnly)
                }
            }
        }
        .font(.footnote)
    }

    private var conflictSheet: some View {
        NavigationStack {
            Form {
                if let cloud = noteStore.conflicts[note.id] {
                    Section {
                        LabeledContent("云端版本", value: cloud.deleted == true ? "已删除" : cloud.displayTitle)
                        if !cloud.body.isEmpty {
                            Text(cloud.body).lineLimit(4).foregroundStyle(.secondary)
                        }
                    }
                    Section {
                        Button(cloud.deleted == true ? "接受删除" : "采用云端版", role: .destructive) { resolveConflict(keepCopy: false) }
                        Button("存为副本") { resolveConflict(keepCopy: true) }
                    } footer: {
                        Text(uploading || attachmentError != nil
                             ? "请先处理正在上传的附件。"
                             : cloud.deleted == true ? "存为副本会将这台设备上的编辑保存为一条新笔记。" : "存为副本会保留这台设备上的编辑，并将原笔记恢复为云端版。")
                    }
                    .disabled(uploading || attachmentError != nil)
                    if let error = noteStore.syncError {
                        Text(error).font(.footnote).foregroundStyle(.secondary)
                    }
                } else {
                    Section {
                        Text("获取云端版本后即可处理冲突。本地编辑已保留。")
                        Button("重新获取云端版") { Task { await noteStore.retrySync() } }
                    }
                }
            }
            .padFormColumn()
            .navigationTitle("处理版本冲突")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { sheet = nil } }
            }
        }
        .padSheet(.form, phoneDetents: [.medium, .large])
        .tint(.primary)
    }

    private func resolveConflict(keepCopy: Bool) {
        let id = note.id
        if keepCopy { noteStore.saveLocalAsCopy(id) }
        else { noteStore.adoptCloudVersion(id) }
        if !noteStore.hasConflict(id) { sheet = nil }
    }

    private func toggleVoice() {
        if transcription.recording {
            transcription.finish()
        } else if !dictating, store.snapshot.link == .online {
            let point = currentDictationPoint
            titleFocused = false
            notice = nil
            partial = ""
            dictationPoint = point
            transcription.start(store, onPartial: { partial = $0 }, onDictation: { text in
                dictationPoint = nil
                partial = ""
                insertDictation(text, at: point)
            })
        }
    }

    private func cancelVoice() {
        transcription.cancel()
        dictationPoint = nil
        partial = ""
    }

    private var currentDictationPoint: DictationPoint {
        if let edit = editing, isCurrent(edit) {
            let range = NSRange(location: edit.before.utf16.count + selection.location, length: selection.length)
            return DictationPoint(block: edit.block, source: edit.source, range: range, editor: edit.id)
        }
        if let last = note.blocks.last, case .text(let text) = last.content {
            return DictationPoint(block: last.id, source: text, range: NSRange(location: text.utf16.count, length: 0), editor: nil)
        }
        return DictationPoint(block: continuationID, source: "", range: NSRange(location: 0, length: 0), editor: nil)
    }

    private func insertDictation(_ text: String, at point: DictationPoint) {
        if let edit = editing, edit.id == point.editor, edit.source == point.source, isCurrent(edit) {
            let local = NSRange(location: point.range.location - edit.before.utf16.count, length: point.range.length)
            if Range(local, in: edit.text) != nil {
                changeParagraph(edit.id, text: (edit.text as NSString).replacingCharacters(in: local, with: text),
                                selection: NSRange(location: local.location + text.utf16.count, length: 0))
                return
            }
        }
        if point.block == continuationID {
            appendContinuation(text)
        } else if let block = note.blocks.first(where: { $0.id == point.block }), case .text(let current) = block.content {
            if current == point.source, Range(point.range, in: current) != nil {
                writeSource((current as NSString).replacingCharacters(in: point.range, with: text), to: block.id)
            } else {
                writeSource(current.isEmpty ? text : current + "\n" + text, to: block.id)
            }
        } else {
            note.blocks.append(.init(content: .text(text)))
        }
    }

    private func beginEditing(_ block: Note.Block, in source: String, range: NSRange) {
        guard !dictating, Range(range, in: source) != nil else { return }
        let raw = source as NSString
        let text = raw.substring(with: range)
        titleFocused = false
        selection = NSRange(location: text.utf16.count, length: 0)
        editing = ParagraphEdit(block: block.id, before: raw.substring(to: range.location),
                                after: raw.substring(from: NSMaxRange(range)), text: text)
    }

    private func finishEditing() {
        if editing != nil {
            if pad != nil {
                editorHandle.resign()
            } else {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
        }
        titleFocused = false
        editing = nil
    }

    private func isCurrent(_ edit: ParagraphEdit) -> Bool {
        if let block = note.blocks.first(where: { $0.id == edit.block }) {
            return block.content == .text(edit.source)
        }
        return edit.block == continuationID && edit.source.isEmpty && note.blocks.last?.isText != true
    }

    private func changeParagraph(_ id: UUID, text: String, selection: NSRange) {
        guard let previous = editing, previous.id == id else { return }
        guard isCurrent(previous) else {
            editing = nil
            return
        }
        if previous.text != text {
            var next = previous
            next.text = text
            editing = next
            writeSource(next.source, to: next.block)
        }
        self.selection = selection
    }

    private func writeSource(_ text: String, to id: UUID) {
        guard let index = note.blocks.firstIndex(where: { $0.id == id }) else {
            if id == continuationID, !text.isEmpty { appendContinuation(text) }
            return
        }
        if note.blocks[index].content != .text(text) { note.blocks[index].content = .text(text) }
    }

    private func appendContinuation(_ text: String) {
        note.blocks.append(.init(id: continuationID, content: .text(text)))
        continuationID = UUID()
    }

    private var currentInsertionPoint: Note.InsertionPoint? {
        guard let edit = editing, isCurrent(edit) else { return nil }
        return insertionPoint(selection, in: edit)
    }

    private func insertionPoint(_ selection: NSRange, in edit: ParagraphEdit) -> Note.InsertionPoint {
        Note.InsertionPoint(block: edit.block, text: edit.source, location: edit.before.utf16.count + NSMaxRange(selection))
    }

    private func chooseFile(_ point: Note.InsertionPoint?) {
        guard !dictating, !uploading else { return }
        fileInsertion = point
        finishEditing()
        sheet = .attachment
    }

    private func paste(_ clipboard: UIPasteboard, at point: Note.InsertionPoint?) -> Bool {
        guard !dictating else { return true }
        if clipboard.hasStrings, let text = clipboard.string,
           let existing = files.first(where: { $0.id == text.trimmingCharacters(in: .whitespacesAndNewlines) }) {
            finishEditing()
            note.insertFile(existing.id, at: point)
            return true
        }
        do {
            if clipboard.contains(pasteboardTypes: [UTType.fileURL.identifier]),
               let url = clipboard.urls?.first(where: \.isFileURL) {
                try uploadFile(at: url, insertingAt: point)
                return true
            }
            if clipboard.contains(pasteboardTypes: [UTType.pdf.identifier]),
               let data = clipboard.data(forPasteboardType: UTType.pdf.identifier) {
                uploadPastedFile(data, filename: "文档.pdf", at: point)
                return true
            }
            if clipboard.hasImages {
                if let type = clipboard.types.compactMap(UTType.init).first(where: { $0.conforms(to: .image) && $0.preferredFilenameExtension != nil }),
                   let ext = type.preferredFilenameExtension, let data = clipboard.data(forPasteboardType: type.identifier) {
                    uploadPastedFile(data, filename: "图片." + ext, at: point)
                } else if let data = clipboard.image?.pngData() {
                    uploadPastedFile(data, filename: "图片.png", at: point)
                } else {
                    throw ApiError.message("无法读取剪贴板中的图片")
                }
                return true
            }
        } catch {
            notice = error.localizedDescription
            return true
        }
        return false
    }

    private static let attachmentLimit = 10 * 1024 * 1024

    private func uploadPastedFile(_ data: Data, filename: String, at point: Note.InsertionPoint?) {
        guard !uploading, attachmentError == nil else {
            notice = "请先处理当前附件"
            return
        }
        guard !data.isEmpty, data.count <= Self.attachmentLimit else {
            notice = "请选择 10 MB 以内的非空文件"
            return
        }
        let invalid = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\@"))
        let sanitized = filename.components(separatedBy: invalid).joined(separator: "_")
        let path = sanitized as NSString
        let ext = path.pathExtension
        let suffix = ext.utf16.count <= 20 && !ext.isEmpty ? "." + ext : ""
        let stem = String(decoding: path.deletingPathExtension.utf16.prefix(175), as: UTF16.self)
        let usable = stem.isEmpty || stem == "." || stem == ".." ? "附件" : stem
        notice = nil
        noteStore.addAttachment(data, filename: usable + suffix, at: point, in: note.id)
    }

    private func uploadFile(at url: URL, insertingAt point: Note.InsertionPoint?) throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: Self.attachmentLimit + 1) ?? Data()
        uploadPastedFile(data, filename: url.lastPathComponent, at: point)
    }

    @ViewBuilder
    private func markdownPreview(_ source: String, in block: Note.Block, offset: Int = 0) -> some View {
        let sections = MarkdownBlock.parse(source)
        if !sections.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(sections, id: \.range.location) { section in
                    let range = NSRange(location: section.range.location + offset, length: section.range.length)
                    if case .task(let done, let depth, let text, let marker) = section.content {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            taskButton(done) {
                                guard !dictating else { return }
                                editing = nil
                                guard case .text(let full) = block.content else { return }
                                let target = NSRange(location: offset + marker.location, length: 1)
                                writeSource((full as NSString).replacingCharacters(in: target, with: done ? " " : "x"), to: block.id)
                            }
                            MarkdownText(text: "", section: .paragraph(text.isEmpty ? " " : text), noteTypography: typography)
                                .modifier(NoteEditTarget { beginEditing(block, in: blockText(block), range: range) })
                        }
                        .padding(.leading, CGFloat(depth) * 16)
                    } else {
                        MarkdownText(text: "", section: section.content, noteTypography: typography)
                            .modifier(NoteEditTarget { beginEditing(block, in: blockText(block), range: range) })
                    }
                }
            }
        }
    }

    private func taskButton(_ done: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .frame(width: pad == nil ? 28 : 44, height: pad == nil ? 28 : 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(done ? Color.primary.opacity(0.82) : .secondary)
        .accessibilityLabel(done ? "取消勾选" : "勾选")
    }

    private func blockText(_ block: Note.Block) -> String {
        if case .text(let text) = block.content { return text }
        return ""
    }

    @ViewBuilder
    private func editBlock(_ block: Note.Block) -> some View {
        switch block.content {
        case .text(let source):
            if let edit = editing, edit.block == block.id {
                VStack(alignment: .leading, spacing: 8) {
                    markdownPreview(edit.before, in: block)
                    NoteMarkdownEditor(text: edit.text, selection: selection, label: "编辑 Markdown",
                                       dictating: dictationPoint?.editor == edit.id, dictation: partial,
                                       handle: pad == nil ? nil : editorHandle,
                                       onText: { changeParagraph(edit.id, text: $0, selection: $1) },
                                       onSelection: { if editing?.id == edit.id { selection = $0 } },
                                       onEnd: { if editing?.id == edit.id { editing = nil } },
                                       onChooseFile: { chooseFile(insertionPoint($0, in: edit)) },
                                       onPaste: { paste($0, at: insertionPoint($1, in: edit)) })
                        .id(edit.id)
                    markdownPreview(edit.after, in: block, offset: edit.before.utf16.count + edit.text.utf16.count)
                }
            } else if let point = dictationPoint, point.block == block.id, !partial.isEmpty, point.source == source,
                      Range(point.range, in: source) != nil {
                let raw = source as NSString
                let before = raw.substring(to: point.range.location)
                let after = raw.substring(from: NSMaxRange(point.range))
                let preview = Text(partial).foregroundColor(.secondary)
                Text("\(before)\(preview)\(after)")
                    .font(Font(typography.font()))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let prompt = note.blocks.isEmpty || (note.blocks.count == 1 && note.blocks.first?.id == block.id)
                Text(prompt ? "开始记录…" : " ")
                    .font(Font(typography.font()))
                    .foregroundStyle(.secondary)
                    .frame(minHeight: 22)
                    .accessibilityLabel(prompt ? "笔记正文" : "笔记末尾")
                    .modifier(NoteEditTarget { beginEditing(block, in: source, range: NSRange(location: 0, length: source.utf16.count)) })
            } else {
                markdownPreview(source, in: block)
            }
        case .file(let id):
            if let file = files.first(where: { $0.id == id }) ?? NoteFile(reference: id) {
                let source = "note-attachment-\(block.id)"
                let showsPreview = file.address.map { file.isImage || $0.isMarkdown || $0.isHTML } ?? true
                Button {
                    openAttachment(file, source: source)
                } label: {
                    VStack(spacing: 0) {
                        Label(file.filename, systemImage: "doc")
                            .font(.footnote.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                        NoteFilePreview(file: file, botId: botId, api: api, compact: false)
                            .frame(height: showsPreview ? 116 : 46)
                            .accessibilityHidden(true)
                    }
                    .background(Color(uiColor: .secondarySystemBackground))
                    .clipShape(.rect(cornerRadius: 12))
                    .contentShape(.rect(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .disabled(dictating)
                .artifactDownloadFeedback(source)
                .contextMenu {
                    Button("移除附件", systemImage: "trash", role: .destructive) { removeBlock(block.id) }
                }
            } else {
                Label("附件不可用", systemImage: "doc")
                    .foregroundStyle(.secondary)
                    .contextMenu {
                        Button("移除附件", systemImage: "trash", role: .destructive) { removeBlock(block.id) }
                    }
            }
        }
    }

    private func openAttachment(_ file: NoteFile, source: String) {
        guard let address = file.address else { return }
        finishEditing()
        notice = nil
        if address.isMarkdown || address.isHTML {
            downloads.cancel()
            previewDocument = address
            return
        }
        downloads.open(address, source: source, botId: botId, api: api) { result in
            switch result {
            case .success(let file):
                previewFile = file
                previewURL = file.url
            case .failure(let error):
                notice = error.localizedDescription
            }
        }
    }

    private func removeBlock(_ id: UUID) {
        guard !dictating else { return }
        if editing?.block == id { editing = nil }
        note.blocks.removeAll { $0.id == id }
    }

    private var filePicker: some View {
        NavigationStack {
            List {
                Section {
                    Button("从文件选取", systemImage: "folder") { importsFile = true }
                        .disabled(attachmentError != nil || uploading)
                }
                if !files.isEmpty {
                    Section("已收藏文件") {
                        ForEach(files) { file in
                            Button {
                                note.insertFile(file.id, at: fileInsertion)
                                sheet = nil
                            } label: {
                                Label(file.title, systemImage: "doc")
                            }
                            .disabled(note.fileIDs.contains(file.id))
                        }
                    }
                }
            }
            .padFormColumn()
            .navigationTitle("插入附件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { sheet = nil } }
            }
            .fileImporter(isPresented: $importsFile, allowedContentTypes: [.data]) { result in
                switch result {
                case .success(let url):
                    sheet = nil
                    do { try uploadFile(at: url, insertingAt: fileInsertion) }
                    catch { notice = "无法读取所选文件" }
                case .failure:
                    sheet = nil
                    notice = "无法读取所选文件"
                }
            }
        }
        .padSheet(.form)
        .tint(.primary)
    }
}

private struct NoteEditTarget: ViewModifier {
    let edit: () -> Void
    @Environment(\.padLayout) private var pad

    func body(content: Content) -> some View {
        content.frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: pad == nil ? nil : 44)
            .contentShape(.rect)
            .onTapGesture(perform: edit)
            .accessibilityAction(named: Text("编辑此段"), edit)
    }
}

let noteToolbarButtonSize: CGFloat = 42

private struct NoteMockFileSheet: View {
    let file: NoteFile
    let botId: String
    let api: Api
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                NoteFilePreview(file: file, botId: botId, api: api, compact: false)
                    .frame(height: 230)
                    .clipShape(.rect(cornerRadius: 14))
                    .padding(18)
            }
            .navigationTitle(file.filename)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
        .padSheet(.page)
    }
}

private struct NoteFilePreview: View {
    let file: NoteFile
    let botId: String
    let api: Api
    let compact: Bool
    @Environment(\.artifactDownloads) private var downloads
    @Environment(\.padLayout) private var pad
    @State private var thumbnail: UIImage?

    var body: some View {
        Group {
            if let address = file.address {
                if address.isMarkdown || address.isHTML {
                    AssetPage(address: address, botId: botId, api: api, scale: compact ? 0.36 : 0.8,
                              fallbackLabel: pad != nil && address.isHTML ? "HTML" : nil)
                } else if file.isImage {
                    Color.clear
                        .overlay {
                            if let thumbnail {
                                Image(uiImage: thumbnail).resizable().scaledToFill()
                            } else {
                                fileBadge(symbol: "photo")
                            }
                        }
                        .clipped()
                        .task(id: api.artifactURL(botId, address)) { await loadThumbnail(address) }
                } else {
                    fileBadge(symbol: "doc")
                }
            } else if file.id == "mock:map" {
                ZStack(alignment: .topLeading) {
                    Color.teal.opacity(0.12)
                    GeometryReader { proxy in
                        let w = proxy.size.width
                        let h = proxy.size.height
                        Path { river in
                            river.move(to: CGPoint(x: w * 0.13, y: h * 0.86))
                            river.addQuadCurve(to: CGPoint(x: w * 0.53, y: h * 0.48), control: CGPoint(x: w * 0.39, y: h * 0.88))
                            river.addQuadCurve(to: CGPoint(x: w * 0.88, y: h * 0.17), control: CGPoint(x: w * 0.68, y: h * 0.59))
                        }
                        .stroke(.cyan.opacity(0.30), lineWidth: compact ? 7 : 14)
                        Path { walk in
                            walk.move(to: CGPoint(x: w * 0.25, y: h * 0.76))
                            walk.addLines([CGPoint(x: w * 0.43, y: h * 0.63), CGPoint(x: w * 0.59, y: h * 0.57), CGPoint(x: w * 0.77, y: h * 0.29)])
                        }
                        .stroke(.teal, style: StrokeStyle(lineWidth: compact ? 1.5 : 3, dash: [4, 3]))
                    }
                    Text(compact ? file.title : "平江路")
                        .font(.system(size: compact ? 8 : 12, weight: compact ? .semibold : .medium))
                        .padding(compact ? 7 : 14)
                }
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    Text(file.title).font(compact ? .system(size: 8, weight: .semibold) : .headline)
                    Text(file.summary ?? "").font(compact ? .system(size: 6) : .subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(compact ? 7 : 16)
                .background(.background)
            }
        }
        .allowsHitTesting(false)
    }

    private func fileBadge(symbol: String) -> some View {
        Label(file.fileExtension.isEmpty ? "文件" : file.fileExtension.uppercased(), systemImage: symbol)
            .font((compact ? Font.caption2 : .caption).weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, compact ? 8 : 10)
            .padding(.vertical, compact ? 4 : 6)
            .background(.primary.opacity(0.06), in: .capsule)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func loadThumbnail(_ address: ArtifactAddress) async {
        thumbnail = nil
        guard let downloads, let file = try? await downloads.file(address, botId: botId, api: api),
              !Task.isCancelled else { return }
        let image = await Task.detached(priority: .utility) { () -> UIImage? in
            guard let source = CGImageSourceCreateWithURL(file.url as CFURL, nil),
                  let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: 1200,
                      kCGImageSourceShouldCacheImmediately: true
                  ] as CFDictionary) else { return nil }
            return UIImage(cgImage: thumbnail)
        }.value
        if !Task.isCancelled { thumbnail = image }
    }
}

private enum NoteGalleryEntry: Identifiable {
    case note(Note)
    case file(NoteFile)

    var id: String {
        switch self {
        case .note(let note): note.id.uuidString.lowercased()
        case .file(let file): "asset:" + (file.address?.name ?? file.id)
        }
    }

    var title: String {
        switch self {
        case .note(let note): note.displayTitle
        case .file(let file): file.title
        }
    }

    var date: Date {
        switch self {
        case .note(let note): note.date
        case .file(let file): file.date
        }
    }

    var text: String {
        switch self {
        case .note(let note): note.body
        case .file(let file): file.summary ?? ""
        }
    }
}
