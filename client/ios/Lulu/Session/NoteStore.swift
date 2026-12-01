import Foundation
import LuluKit
import Network
import Observation

struct Note: Identifiable, Equatable, Codable {
    struct InsertionPoint {
        let block: UUID
        let text: String
        let location: Int
    }

    struct Block: Identifiable, Equatable, Codable {
        enum Content: Equatable, Codable {
            case text(String)
            case file(String)
        }

        let id: UUID
        var content: Content

        init(id: UUID = UUID(), content: Content) {
            self.id = id
            self.content = content
        }

        init(_ block: NotePayload.Block) {
            id = block.id
            switch block.kind {
            case .text: content = .text(block.text ?? "")
            case .file: content = .file(block.ref ?? "")
            }
        }

        var payload: NotePayload.Block {
            switch content {
            case .text(let text): .init(id: id, kind: .text, text: text)
            case .file(let ref): .init(id: id, kind: .file, ref: ref)
            }
        }

        var isText: Bool {
            if case .text = content { true } else { false }
        }
    }

    let id: UUID
    var revision: Int
    var deleted: Bool?
    var title: String
    var editedAt: Double
    var blocks: [Block]

    init(id: UUID = UUID(), title: String = "", body: String = "", date: Date = .now) {
        self.id = id
        revision = 0
        self.title = title
        editedAt = (date.timeIntervalSince1970 * 1000).rounded(.down)
        blocks = [Block(content: .text(body))]
    }

    init(_ revision: NoteRevision) {
        id = revision.id
        self.revision = revision.revision
        deleted = revision.deleted
        title = revision.title
        editedAt = revision.editedAt
        blocks = revision.blocks.map(Block.init)
    }

    var payload: NotePayload { NotePayload(title: title, blocks: blocks.map(\.payload)) }
    var date: Date { Date(timeIntervalSince1970: editedAt / 1000) }
    var displayTitle: String { title.isEmpty ? "新笔记" : title }

    var body: String {
        blocks.compactMap { if case .text(let text) = $0.content, !text.isEmpty { text } else { nil } }
            .joined(separator: "\n")
    }

    var fileIDs: [String] {
        blocks.compactMap { if case .file(let ref) = $0.content { ref } else { nil } }
    }

    mutating func insertFile(_ ref: String, at point: InsertionPoint?) {
        guard !fileIDs.contains(ref) else { return }
        let anchor = point?.block
        var offset: Int?
        if let point, let block = blocks.first(where: { $0.id == anchor }),
           case .text(let text) = block.content, text == point.text,
           let caret = Range(NSRange(location: point.location, length: 0), in: text)?.lowerBound {
            offset = text.distance(from: text.startIndex, to: caret)
        }
        insert(.init(content: .file(ref)), after: anchor, splittingAt: offset)
    }

    private mutating func insert(_ block: Block, after anchor: UUID?, splittingAt offset: Int? = nil) {
        guard let anchor, let index = blocks.firstIndex(where: { $0.id == anchor }) else {
            blocks.append(block)
            return
        }
        if let offset, offset >= 0, case .text(let text) = blocks[index].content,
           let split = text.index(text.startIndex, offsetBy: offset, limitedBy: text.endIndex), split < text.endIndex {
            if split == text.startIndex {
                blocks.insert(block, at: index)
            } else {
                blocks[index].content = .text(String(text[..<split]))
                let remainder = Block(content: .text(String(text[split...])))
                blocks.insert(contentsOf: [block, remainder], at: index + 1)
            }
        } else if case .text("") = blocks[index].content {
            blocks[index] = block
        } else {
            blocks.insert(block, at: index + 1)
        }
    }
}

@MainActor @Observable
final class NoteStore {
    private struct LocalState: Codable {
        var notes: [Note] = []
        var pinned: Set<String> = []
        var dirty: Set<UUID> = []
        var pending: [UUID: NoteMutation] = [:]
        var pinChanges: [String: Bool] = [:]
        var conflicts: [UUID: Note] = [:]
        var missingConflicts: Set<UUID> = []
        var rejected: [UUID: String] = [:]

        mutating func removeNote(_ id: UUID) {
            notes.removeAll { $0.id == id }
            dirty.remove(id)
            pending[id] = nil
            conflicts[id] = nil
            missingConflicts.remove(id)
            rejected[id] = nil
            let key = id.uuidString.lowercased()
            pinned.remove(key)
            pinChanges[key] = nil
        }
    }

    private struct SyncEndpoint {
        let api: Api
        let bot: String
        let token: String
    }

    private struct AttachmentUpload {
        let id = UUID()
        let filename: String
        let data: Data
        let point: Note.InsertionPoint?
    }

    private var attachments: [UUID: AttachmentUpload] = [:]
    private(set) var attachmentErrors: [UUID: String] = [:]

    let mockData: Bool
    private let sessionDate = Date.now
    private let endpoint: SyncEndpoint?
    private var database: NoteDatabase?
    private var state = LocalState()
    private var networkError: String?
    private var storageError: String?
    private(set) var recoveryError: String?
    private var authPaused = false
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private var retryDelay = 2
    @ObservationIgnored private var refreshing = false
    @ObservationIgnored private var refreshAgain = false

    var notes: [Note] { state.notes.filter { $0.deleted != true } }
    var pinnedIDs: Set<String> { state.pinned }
    var conflicts: [UUID: Note] { state.conflicts }
    var syncError: String? { recoveryError ?? storageError ?? networkError }

    init(mockData: Bool = false, api: Api? = nil, bot: String = "", token: String = "") {
        self.mockData = mockData
        endpoint = mockData ? nil : api.map { SyncEndpoint(api: $0, bot: bot, token: token) }
        if let endpoint {
            do {
                let database = try NoteDatabase(scope: endpoint.api.base.absoluteString + "|" + endpoint.bot)
                state = try database.load(LocalState.self) ?? LocalState()
                self.database = database
            } catch {
                recoveryError = "无法读取本地笔记。原数据库已保留，请先备份并恢复后再打开笔记。"
            }
        } else if mockData {
            state.notes = [
                Note(title: "出行灵感", body: "挑一段好走的河边路线，留些时间喝咖啡。", date: sampleDate(day: 0, hour: 9, minute: 36)),
                Note(title: "购物清单", body: "周末出门前买齐。\n\n- [ ] 燕麦奶\n- [ ] 咖啡豆", date: sampleDate(day: -1, hour: 18, minute: 55)),
                Note(title: "Lulu 灵感随记", body: "把路上想到的点子先记下来。", date: sampleDate(day: -4, hour: 14, minute: 8)),
                Note(title: "桌面整理", body: "线材放到桌下，台灯换到左手边。", date: sampleDate(day: -16, hour: 10, minute: 5))
            ]
        }
    }

    func hasConflict(_ id: UUID) -> Bool { conflicts[id] != nil || state.missingConflicts.contains(id) }
    func hasLocalEdits(_ id: UUID) -> Bool { state.dirty.contains(id) }
    func rejection(for id: UUID) -> String? { state.rejected[id] }

    func togglePin(_ key: String) {
        guard recoveryError == nil else { return }
        let pinned = state.pinned.insert(key).inserted
        if !pinned { state.pinned.remove(key) }
        if endpoint != nil {
            state.pinChanges[key] = pinned
            changed()
        }
    }

    func isUploadingAttachment(in id: UUID) -> Bool { attachments[id] != nil && attachmentErrors[id] == nil }

    func addAttachment(_ data: Data, filename: String, at point: Note.InsertionPoint?, in id: UUID) {
        guard attachments[id] == nil else { return }
        attachments[id] = AttachmentUpload(filename: filename, data: data, point: point)
        startAttachment(in: id)
    }

    func retryAttachment(in id: UUID) {
        guard attachmentErrors[id] != nil else { return }
        startAttachment(in: id)
    }

    func discardAttachment(in id: UUID) {
        guard attachmentErrors[id] != nil else { return }
        attachments[id] = nil
        attachmentErrors[id] = nil
    }

    private func startAttachment(in id: UUID) {
        guard let upload = attachments[id], let endpoint else {
            attachmentErrors[id] = "连接 Lulu 后可上传附件"
            return
        }
        attachmentErrors[id] = nil
        Task { [weak self] in
            do {
                let ref = try await endpoint.api.uploadNoteAttachment(endpoint.bot, uploadId: upload.id, filename: upload.filename,
                                                                     data: upload.data, token: endpoint.token)
                guard let self, attachments[id]?.id == upload.id, var note = notes.first(where: { $0.id == id }) else { return }
                note.insertFile(ref, at: upload.point)
                update(note)
                attachments[id] = nil
            } catch {
                if self?.attachments[id]?.id == upload.id { self?.attachmentErrors[id] = error.localizedDescription }
            }
        }
    }

    func create() -> UUID? {
        guard recoveryError == nil else { return nil }
        let note = Note()
        state.notes.append(note)
        markChanged(note.id)
        return note.id
    }

    func update(_ note: Note) {
        guard recoveryError == nil, let index = state.notes.firstIndex(where: { $0.id == note.id }),
              state.notes[index].deleted != true, state.notes[index].payload != note.payload else { return }
        state.notes[index].title = note.title
        state.notes[index].blocks = note.blocks
        state.notes[index].editedAt = (Date.now.timeIntervalSince1970 * 1000).rounded(.down)
        markChanged(note.id)
    }

    func delete(_ id: UUID) {
        guard recoveryError == nil, let index = state.notes.firstIndex(where: { $0.id == id }) else { return }
        var next = state
        let note = next.notes[index]
        let cloud = next.conflicts[id]
        let localOnly = note.revision == 0 && next.pending[id] == nil && !hasConflict(id)
        if endpoint == nil || cloud?.deleted == true || localOnly {
            let key = id.uuidString.lowercased()
            let unpin = endpoint != nil && cloud?.deleted != true && (next.pinned.contains(key) || next.pinChanges[key] != nil)
            next.removeNote(id)
            if unpin { next.pinChanges[key] = false }
        } else {
            if let cloud {
                next.notes[index].revision = cloud.revision
                next.pending[id] = nil
            }
            next.conflicts[id] = nil
            next.missingConflicts.remove(id)
            next.rejected[id] = nil
            next.notes[index].deleted = true
            next.dirty.insert(id)
        }
        do {
            try persist(next)
            state = next
            attachments[id] = nil
            attachmentErrors[id] = nil
            if endpoint != nil { scheduleSync() }
        } catch {}
    }

    func adoptCloudVersion(_ id: UUID) {
        resolve(id, keepCopy: false)
    }

    func saveLocalAsCopy(_ id: UUID) {
        resolve(id, keepCopy: true)
    }

    private func resolve(_ id: UUID, keepCopy: Bool) {
        guard attachments[id] == nil, let cloud = conflicts[id], let index = state.notes.firstIndex(where: { $0.id == id }) else { return }
        var next = state
        if keepCopy {
            let local = state.notes[index]
            var copy = Note(title: local.title)
            copy.editedAt = local.editedAt
            copy.blocks = local.blocks
            next.notes.append(copy)
            next.dirty.insert(copy.id)
        }
        if cloud.deleted == true {
            next.removeNote(id)
        } else {
            next.notes[index] = cloud
            next.dirty.remove(id)
            next.pending[id] = nil
            next.conflicts[id] = nil
            next.missingConflicts.remove(id)
            next.rejected[id] = nil
        }
        do {
            try persist(next)
            state = next
            if keepCopy { scheduleSync() }
        } catch {}
    }

    private func markChanged(_ id: UUID) {
        guard endpoint != nil else { return }
        state.dirty.insert(id)
        state.rejected[id] = nil
        changed()
    }

    private func changed() {
        try? persist(state)
        scheduleSync()
    }

    private func scheduleSync() {
        debounce?.cancel()
        debounce = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(550)) } catch { return }
            self?.debounce = nil
            await self?.refresh()
        }
    }

    private func persist(_ snapshot: LocalState) throws {
        guard endpoint != nil, let database else { return }
        do {
            try database.save(snapshot)
            storageError = nil
        } catch {
            storageError = "无法保存本地笔记，请检查设备存储空间后重试。"
            throw error
        }
    }

    func syncOnConnectivityChanges() async {
        guard endpoint != nil, recoveryError == nil else { return }
        let monitor = NWPathMonitor()
        let statuses = AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            monitor.pathUpdateHandler = { continuation.yield($0.status == .satisfied) }
            continuation.onTermination = { _ in monitor.cancel() }
        }
        monitor.start(queue: DispatchQueue.global(qos: .utility))
        var wasReachable = false
        for await reachable in statuses {
            if reachable, !wasReachable { await refresh() }
            wasReachable = reachable
        }
    }

    func retrySync() async {
        authPaused = false
        await refresh()
    }

    func refresh() async {
        guard let endpoint, recoveryError == nil, !authPaused else { return }
        if refreshing {
            refreshAgain = true
            return
        }
        retry?.cancel()
        retry = nil
        refreshing = true
        defer {
            refreshing = false
            if refreshAgain {
                refreshAgain = false
                Task { await refresh() }
            }
        }
        var failure: Error?
        var shouldRetry = false
        func record(_ error: Error) {
            if error is CancellationError { return }
            failure = error
            if let error = error as? NoteRequestError {
                if error == .unauthorized { authPaused = true }
                if error == .unavailable { shouldRetry = true }
            } else if error is URLError {
                shouldRetry = true
            }
        }

        do {
            try persist(state)
        } catch { return }

        for id in state.dirty where !hasConflict(id) && state.rejected[id] == nil {
            guard !Task.isCancelled, !authPaused else { break }
            do { try await upload(id, via: endpoint) } catch { record(error) }
            if (failure as? URLError)?.code == .notConnectedToInternet { break }
        }

        if !Task.isCancelled, !authPaused, (failure as? URLError)?.code != .notConnectedToInternet {
            for (key, value) in state.pinChanges {
                do {
                    try await endpoint.api.pinNoteCard(endpoint.bot, key: key, pinned: value, token: endpoint.token)
                    if state.pinChanges[key] == value { state.pinChanges[key] = nil }
                } catch { record(error) }
                if Task.isCancelled || authPaused { break }
            }
        }

        if !Task.isCancelled, !authPaused, (failure as? URLError)?.code != .notConnectedToInternet {
            do {
                let gallery = try await endpoint.api.notes(endpoint.bot, token: endpoint.token)
                merge(gallery)
            } catch { record(error) }
        }
        try? persist(state)
        networkError = failure?.localizedDescription
        if shouldRetry, !authPaused, !Task.isCancelled {
            let delay = retryDelay
            retryDelay = min(delay * 2, 60)
            retry = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                self?.retry = nil
                await self?.refresh()
            }
        } else {
            retryDelay = 2
        }
    }

    private func merge(_ gallery: NoteGallery) {
        for revision in gallery.notes {
            let id = revision.id
            if revision.deleted == true {
                guard let local = state.notes.first(where: { $0.id == id }) else { continue }
                if local.deleted == true || (!hasLocalEdits(id) && attachments[id] == nil) {
                    state.removeNote(id)
                } else {
                    state.conflicts[id] = Note(revision)
                    state.missingConflicts.remove(id)
                }
                continue
            }
            if hasConflict(id) {
                if revision.revision > (conflicts[id]?.revision ?? notes.first(where: { $0.id == id })?.revision ?? 0) {
                    state.conflicts[id] = Note(revision)
                    state.missingConflicts.remove(id)
                }
                continue
            }
            guard !hasLocalEdits(id) else { continue }
            if let index = state.notes.firstIndex(where: { $0.id == id }) {
                if revision.revision > state.notes[index].revision { state.notes[index] = Note(revision) }
            } else {
                state.notes.append(Note(revision))
            }
        }
        state.pinned = Set(gallery.pinned)
        for (key, pinned) in state.pinChanges {
            if pinned { state.pinned.insert(key) } else { state.pinned.remove(key) }
        }
    }

    private func upload(_ id: UUID, via endpoint: SyncEndpoint) async throws {
        guard let note = state.notes.first(where: { $0.id == id }) else { return }
        let deleting = note.deleted == true
        let mutation = state.pending[id] ?? NoteMutation(
            id: id, requestId: UUID(), baseRevision: note.revision,
            editedAt: deleting ? (Date.now.timeIntervalSince1970 * 1000).rounded(.down) : note.editedAt,
            content: deleting ? NotePayload(title: "", blocks: []) : note.payload, deleted: note.deleted
        )
        state.pending[id] = mutation
        try persist(state)
        do {
            let result = try await endpoint.api.saveNote(endpoint.bot, mutation: mutation, token: endpoint.token)
            guard let index = state.notes.firstIndex(where: { $0.id == id }) else { return }
            if result.deleted == true {
                state.removeNote(id)
            } else if mutation.deleted == true {
                throw NoteRequestError.validation("服务器未确认删除，请更新后重试。")
            } else if state.notes[index].deleted != true, state.notes[index].payload == mutation.content,
                      state.notes[index].editedAt == mutation.editedAt {
                state.notes[index] = Note(result)
                state.dirty.remove(id)
            } else {
                state.notes[index].revision = result.revision
                if debounce == nil { refreshAgain = true }
            }
            state.pending[id] = nil
        } catch let conflict as NoteConflictError {
            guard let index = state.notes.firstIndex(where: { $0.id == id }) else { return }
            let latest = conflict.latest.flatMap { $0.id == id && $0.revision > mutation.baseRevision ? $0 : nil }
            if state.notes[index].deleted == true, latest?.deleted == true {
                state.removeNote(id)
            } else {
                state.notes[index].deleted = nil
                if let latest {
                    state.conflicts[id] = Note(latest)
                } else {
                    state.missingConflicts.insert(id)
                }
            }
        } catch let error as NoteRequestError {
            switch error {
            case .validation, .rejected:
                state.pending[id] = nil
                if mutation.deleted == true, let index = state.notes.firstIndex(where: { $0.id == id }) {
                    state.notes[index].deleted = nil
                    state.rejected[id] = "删除未同步，请确认服务器支持删除后重试。"
                } else if let current = notes.first(where: { $0.id == id }),
                   current.payload == mutation.content, current.editedAt == mutation.editedAt {
                    state.rejected[id] = error.localizedDescription
                } else if debounce == nil {
                    refreshAgain = true
                }
            case .unauthorized, .unavailable:
                throw error
            }
        }
        try persist(state)
    }

    func sampleDate(day: Int, hour: Int, minute: Int) -> Date {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: sessionDate)
        let offset = DateComponents(day: day, hour: hour, minute: minute)
        let sample = calendar.date(byAdding: offset, to: start) ?? start
        return sample <= sessionDate ? sample : max(start, sessionDate.addingTimeInterval(Double(minute - 60)))
    }
}
