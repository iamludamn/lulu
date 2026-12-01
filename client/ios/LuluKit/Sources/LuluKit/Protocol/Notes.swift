import Foundation

public struct NotePayload: Codable, Equatable, Sendable {
    public struct Block: Codable, Equatable, Sendable {
        public enum Kind: String, Codable, Sendable { case text, file }
        public let id: UUID
        public let kind: Kind
        public let text: String?
        public let ref: String?

        public init(id: UUID, kind: Kind, text: String? = nil, ref: String? = nil) {
            self.id = id
            self.kind = kind
            self.text = text
            self.ref = ref
        }
    }

    public let title: String
    public let blocks: [Block]

    public init(title: String, blocks: [Block]) {
        self.title = title
        self.blocks = blocks
    }
}

public struct NoteRevision: Codable, Equatable, Sendable {
    public let id: UUID
    public let revision: Int
    public let editedAt: Double
    public let updatedAt: Double
    public let deleted: Bool?
    public let title: String
    public let blocks: [NotePayload.Block]

    public var payload: NotePayload { NotePayload(title: title, blocks: blocks) }
}

public struct NoteMutation: Codable, Sendable {
    public let id: UUID
    public let requestId: UUID
    public let baseRevision: Int
    public let editedAt: Double
    public let content: NotePayload
    public let deleted: Bool?

    public init(id: UUID, requestId: UUID, baseRevision: Int, editedAt: Double, content: NotePayload, deleted: Bool? = nil) {
        self.id = id
        self.requestId = requestId
        self.baseRevision = baseRevision
        self.editedAt = editedAt
        self.content = content
        self.deleted = deleted
    }
}

public struct NoteGallery: Decodable, Sendable {
    struct Cursor: Decodable, Sendable {
        let updatedAt: Int64
        let id: UUID
    }

    let next: Cursor?
    public let notes: [NoteRevision]
    public let pinned: [String]
}
