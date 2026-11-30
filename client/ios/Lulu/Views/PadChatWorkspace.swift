import LuluKit
import SwiftUI

enum PadChatDetail: Identifiable {
    case space(address: ArtifactAddress, opening: SpaceOpening, source: String)
    case reply(title: String, text: String, row: ChatRow)

    enum ID: Hashable {
        case space(ArtifactAddress, SpaceOpening, String)
        case reply(String)
    }

    var id: ID {
        switch self {
        case .space(let address, let opening, let source): .space(address, opening, source)
        case .reply(_, _, let row): .reply(row.id)
        }
    }

    var source: String {
        switch self {
        case .space(_, _, let source): source
        case .reply(_, _, let row): row.artifactSourceID
        }
    }

    var context: ChatObjectContext {
        switch self {
        case .space(let address, let opening, _):
            let version = address.version.map { "@\($0)" } ?? ""
            return ChatObjectContext(title: opening.title, source: .space(id: opening.id, artifact: "artifact://\(address.name)\(version)"))
        case .reply(let title, _, let row):
            let summary = row.text.count > 280 ? String(row.text.prefix(280)) + "…" : row.text
            return ChatObjectContext(title: title, source: .reply(id: row.id, summary: summary))
        }
    }
}

struct PadChatWorkspace<Chat: View>: View {
    let detail: PadChatDetail?
    @Binding var mode: PadLayout.ChatDetailMode
    let botId: String
    let api: Api
    let panel: PanelState
    let dismissKeyboard: () -> Void
    let closeDetail: () -> Void
    let askAboutDetail: (_ returnToChat: Bool) -> Void
    @ViewBuilder let chat: () -> Chat
    @Environment(\.padLayout) private var pad
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let layout = PadLayout(width: width, height: max(geometry.size.height, pad?.height ?? 0),
                                   accessibilityText: pad?.accessibilityText ?? false)
            let placement = layout.chatDetailPlacement(mode)
            let visible = placement != .closed
            let covered = placement == .full
            let chatWidth = visible && layout.canSplitChat ? layout.chatPaneWidth : width
            let divider = 1 / displayScale
            let detailWidth = layout.canSplitChat && !covered ? width - layout.chatPaneWidth - divider : width
            ZStack(alignment: .trailing) {
                chat()
                    .frame(width: chatWidth)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .opacity(covered ? 0 : 1)
                    .allowsHitTesting(!covered)
                    .accessibilityHidden(covered)
                if let detail {
                    let navigation = PadChatDetailNavigation(
                        canSplit: layout.canSplitChat,
                        isFull: covered,
                        toggle: { mode = covered ? .automatic : .expanded },
                        close: closeDetail,
                        ask: { askAboutDetail(!layout.canSplitChat) }
                    )
                    detailContent(detail, navigation: navigation)
                        .id(detail.id)
                        .frame(width: detailWidth)
                        .frame(maxHeight: .infinity)
                        .background(Color.paper)
                        .clipped()
                        .overlay(alignment: .leading) {
                            if placement == .alongside {
                                Rectangle()
                                    .fill(Color(uiColor: .separator))
                                    .frame(width: divider)
                                    .offset(x: -divider)
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)
                            }
                        }
                        .opacity(visible ? 1 : 0)
                        .disabled(!visible)
                        .allowsHitTesting(visible)
                        .accessibilityHidden(!visible)
                }
            }
            .background { Color.paper.opacity(0.92).ignoresSafeArea(.container, edges: .bottom) }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: placement)
            .onChange(of: covered, initial: true) { _, covered in
                if covered { dismissKeyboard() }
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    @ViewBuilder
    private func detailContent(_ detail: PadChatDetail, navigation: PadChatDetailNavigation) -> some View {
        switch detail {
        case .space(let address, let opening, _):
            ArtifactPage(item: address, space: opening, botId: botId, api: api,
                         updates: panel.spaceUpdates[opening.id], chatNavigation: navigation)
        case .reply(let title, let text, _):
            PadLongReader(title: title, text: text, navigation: navigation)
        }
    }
}

@MainActor
struct PadChatDetailNavigation {
    let canSplit: Bool
    let isFull: Bool
    let toggle: () -> Void
    let close: () -> Void
    let ask: () -> Void

    func header<Actions: View>(title: String, kind: String, @ViewBuilder actions: () -> Actions) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                if !canSplit {
                    Button("返回对话", systemImage: "chevron.backward", action: close)
                        .keyboardShortcut(.cancelAction)
                }
                VStack(alignment: .leading, spacing: 2) {
                    if kind != title {
                        Text(kind).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .padding(.leading, 8)
                Spacer(minLength: 2)
                actions()
                Button("在对话中提问", systemImage: "bubble.left", action: ask)
                if canSplit {
                    Button(isFull ? "返回并排" : "全屏", systemImage: isFull ? "rectangle.split.2x1" : "arrow.up.left.and.arrow.down.right", action: toggle)
                    Button("关闭详情", systemImage: "xmark", action: close)
                        .keyboardShortcut(.cancelAction)
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(PadChatDetailButtonStyle())
            .padding(.horizontal, 4)
            .padding(.vertical, 4)
            Divider()
        }
        .background(Color(uiColor: .secondarySystemBackground))
    }
}

private struct PadChatDetailButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(Color.accentColor)
            .frame(width: 44, height: 44)
            .background {
                if configuration.isPressed { Circle().fill(Color.accentColor.opacity(0.1)) }
            }
            .contentShape(.rect)
            .opacity(enabled ? 1 : 0.45)
    }
}
