import Foundation

struct ChatObjectContext: Equatable {
    enum Source: Equatable {
        case space(id: String, artifact: String)
        case reply(id: String, summary: String)
    }

    let title: String
    let source: Source

    func message(_ question: String) -> String {
        switch source {
        case .space(let id, let artifact):
            return "关于 Space「\(title)」（\(id)，\(artifact)）\n\n\(question)"
        case .reply(let id, let summary):
            return "关于「\(title)」（回复 ID：\(id)）\n回复摘要：\(summary)\n\n\(question)"
        }
    }
}
