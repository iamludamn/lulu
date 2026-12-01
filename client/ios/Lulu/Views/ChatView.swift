import LuluKit
import SwiftUI
import UIKit

struct ChatView: View {
    let bot: BotSummary
    let store: BotStore
    let transcription: VoiceTranscription
    let api: Api
    let containerBottomInset: CGFloat
    @Binding var draft: String
    var composing: FocusState<Bool>.Binding
    let onKept: (Page) -> Void
    @Binding var reading: ChatRow?
    let onReaderFrame: (ReaderFrame) -> Void
    @State private var bottomState = ChatBottomState()
    @State private var scrollPosition = ScrollPosition(idType: String.self, edge: .bottom)
    @State private var composerBottom: CGFloat?
    @State private var sent = 0
    @State private var keeping: Set<String> = []
    @State private var floor: String?
    @State private var revealAnchor: RevealAnchor?
    @State private var metrics = Metrics()
    @State private var detail: PadChatDetail?
    @State private var detailMode = PadLayout.ChatDetailMode.closed
    @State private var objectContext: ChatObjectContext?
    @Environment(\.topInset) private var topInset
    @Environment(\.openArtifact) private var openArtifact
    @Environment(\.openSpace) private var openSpace
    @Environment(\.artifactDownloads) private var downloads
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.padLayout) private var pad

    private static let bottom = "bottom"
    private static let page = 40
    private static let suggestions = ["今天有什么安排？", "把我关心的数据做成组件", "总结一下你记住了我什么"]

    private var snapshot: BotStore.Snapshot { store.snapshot }
    private var busy: Bool { snapshot.link == .online && live(of: snapshot.view).busy }
    private var stopping: Bool {
        snapshot.requests.contains {
            if case .abort = $0.command.kind { return $0.state == .sending }
            return false
        }
    }
    private var reconnecting: Bool { snapshot.link == .offline }

    var body: some View {
        let rows = chatRows(snapshot, entries: store.transcriptEntries, keeping: keeping, showsKeptCards: pad != nil)
        let start = startIndex(in: rows)
        let firstMessage = firstHistoryRowID(in: rows, startingAt: start)
        let measuredRow = revealAnchor?.id ?? firstMessage
        let transcript = ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 4) {
                    if start > 0 || snapshot.view?.before != nil {
                        historyControl(rows, start: start, firstMessage: firstMessage)
                    }
                    ForEach(rows[start...]) { row in
                        MessageRow(row: row, store: store, botId: bot.id, api: api, expanded: pad == nil && row.id == reading?.id,
                                   detailSelected: detailMode != .closed && detail?.source == row.artifactSourceID,
                                   onRead: read, onOpen: openArtifact,
                                   onSpace: showSpace, onKept: onKept) { hold in
                            if hold { keeping.insert(row.id) }
                            else { keeping.remove(row.id) }
                        }
                        .equatable()
                            .padding(.bottom, row.tail && row.id != rows.last?.id ? (pad == nil ? 12 : 16) : 0)
                            .background {
                                if row.id == measuredRow {
                                    Color.clear
                                        .allowsHitTesting(false)
                                        .onGeometryChange(for: RevealAnchor.self) { proxy in
                                            RevealAnchor(id: row.id, y: proxy.frame(in: .global).minY)
                                        } action: { anchor in updateRevealAnchor(anchor) }
                                }
                            }
                            .transition(reduceMotion ? .identity : .opacity.animation(.easeOut(duration: 0.2)))
                    }
                    Color.clear.frame(height: 1)
                        .id(Self.bottom)
                        .onGeometryChange(for: CGFloat?.self) { pad == nil ? $0.frame(in: .global).maxY : nil } action: { y in
                            if let y { metrics.bottomMarkerY = y; updateBottomState() }
                        }
                }
                .scrollTargetLayout(isEnabled: pad != nil)
                .padding(.horizontal, 16)
                .padding(.top, topInset + 8)
                .padding(.bottom, 8)
                .frame(maxWidth: pad?.chatWidth ?? 720)
                .frame(maxWidth: .infinity)
                .background { ChatScrollAnchor(metrics: metrics) }
            }
            .scrollPosition($scrollPosition)
            .onScrollGeometryChange(for: ScrollLayout.self) { geometry in
                ScrollLayout(content: geometry.contentSize, viewport: geometry.containerSize, bottomInset: geometry.contentInsets.bottom)
            } action: { _, _ in
                settleLatest()
            }
            .onScrollGeometryChange(for: CGFloat?.self) { geometry in
                guard pad != nil else { return nil }
                let latest = geometry.contentSize.height + geometry.contentInsets.bottom - geometry.containerSize.height
                return max(0, latest - geometry.contentOffset.y)
            } action: { _, distance in
                if let distance {
                    metrics.padDistanceFromLatest = distance
                    updateBottomState()
                }
            }
            .defaultScrollAnchor(.bottom)
            .defaultScrollAnchor(pad == nil ? .bottom : .top, for: .alignment)
            .defaultScrollAnchor(revealAnchor == nil && bottomState.pinned ? .bottom : nil, for: .sizeChanges)
            .scrollClipDisabled(pad == nil)
            .scrollDismissesKeyboard(.interactively)
            .onScrollPhaseChange { _, phase in
                metrics.dragging = phase == .interacting || phase == .decelerating
                if phase == .interacting { revealAnchor = nil }
                if phase == .idle { settleLatest() }
            }
            .onChange(of: composing.wrappedValue) { _, _ in revealAnchor = nil }
            .onChange(of: rows.count > Self.page, initial: true) { _, long in
                if long, floor == nil { floor = firstMessage }
            }
            .onChange(of: store.historyLoad) { previous, current in
                guard previous == .loading else { return }
                if current == .idle, start > 0 { revealEarlier(rows, start) }
                if case .failed = current { revealAnchor = nil }
            }
            .onChange(of: sent) {
                settleLatest()
            }
            .overlay(alignment: .bottom) {
                if bottomState.showJump {
                    Button {
                        let scrollView = metrics.scrollView
                        scrollView?.stopScrollingAndZooming()
                        let viewportHeight = scrollView?.bounds.height ?? 0
                        let animate = !reduceMotion && distanceFromLatest <= viewportHeight
                        followLatest()
                        withAnimation(animate ? .easeOut(duration: 0.26) : nil) {
                            proxy.scrollTo(Self.bottom, anchor: .bottom)
                        }
                    } label: {
                        Image(systemName: "arrow.down").font(.headline).frame(width: 44, height: 44)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("回到最新消息")
                    .accessibilityHint("滚动到对话最底部")
                    .padding(.bottom, 12)
                    .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: bottomState.showJump)
        }
        .overlay { gate(rows) }
        .overlay(alignment: .top) {
            if reconnecting && (snapshot.view != nil || !rows.isEmpty) {
                HStack(spacing: 6) {
                    Image(systemName: "wifi.exclamationmark")
                    Text("正在重连…")
                }
                .font(.caption.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .glassEffect(.regular, in: .capsule)
                .padding(.top, topInset + 4)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: reconnecting)
        Group {
            if pad != nil {
                PadChatWorkspace(detail: detail, mode: $detailMode, botId: bot.id, api: api, panel: snapshot.panel,
                                 dismissKeyboard: { composing.wrappedValue = false }, closeDetail: closeDetail,
                                 askAboutDetail: askAboutDetail) {
                    VStack(spacing: 0) {
                        transcript.clipped()
                        if snapshot.halt == nil { inputBar }
                    }
                }
            } else {
                transcript.safeAreaInset(edge: .bottom, spacing: 0) {
                    if snapshot.halt == nil { inputBar }
                }
            }
        }
        .overlay {
            if pad == nil, snapshot.halt == nil, let composerBottom {
                GeometryReader { proxy in
                    let height = max(0, proxy.frame(in: .global).maxY - composerBottom)
                    ChatInputShield()
                        .frame(height: height)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
                .ignoresSafeArea(.container, edges: .bottom)
            }
        }
        .overlayPreferenceValue(LongBubbleBounds.self) { bounds in
            GeometryReader { proxy in
                if pad == nil, let row = reading, row.body != nil, let anchor = bounds[row.id] {
                    Color.clear
                        .onGeometryChange(for: ReaderFrame.self) { _ in
                            let offset = proxy.frame(in: .global).origin
                            return ReaderFrame(id: row.id,
                                               origin: proxy[anchor].offsetBy(dx: offset.x, dy: offset.y),
                                               canvas: proxy.size)
                        } action: { onReaderFrame($0) }
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: sent)
        .sensoryFeedback(.impact(weight: .light), trigger: reading?.id) { _, new in new != nil }
        .sensoryFeedback(.selection, trigger: detailMode == .closed ? nil : detail?.id) { _, new in new != nil }
        .sensoryFeedback(.success, trigger: busy) { old, new in old && !new }
        .onChange(of: snapshot.halt) { _, halt in
            if halt != nil {
                closeDetail()
                detail = nil
            }
        }
    }

    private var inputControls: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let context = objectContext {
                Button {
                    objectContext = nil
                } label: {
                    HStack(spacing: 8) {
                        Text("关于\(context.title)")
                            .lineLimit(1)
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.bold))
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .foregroundStyle(Color.accentColor)
                    .background(Color.accentColor.opacity(0.1), in: .capsule)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("移除\(context.title)的上下文")
                .accessibilityHint("移除后，发送的消息会省略这项引用")
                .padding(.horizontal, 16)
            }
            if busy {
                Button {
                    store.abort()
                } label: {
                    Label(stopping ? "正在停止…" : "停止生成", systemImage: "stop.fill")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .frame(minHeight: pad == nil ? 32 : 44)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .disabled(stopping)
                .padding(.leading, 16)
                .padding(.bottom, 4)
            }
            Composer(draft: $draft, store: store, transcription: transcription, onTranscribed: transcribed,
                     busy: busy, placeholder: placeholder, focused: composing, onSend: send)
        }
    }

    @ViewBuilder
    private var inputBar: some View {
        if let pad {
            inputControls
                .frame(maxWidth: pad.chatWidth)
                .padding(.top, objectContext == nil ? 8 : 0)
                .modifier(PadComposerKeyboardAvoidance(focused: composing.wrappedValue))
                .frame(maxWidth: .infinity)
                .overlay(alignment: .top) { Divider() }
        } else {
            inputControls
                .background {
                    GeometryReader { proxy in
                        let bottom = max(containerBottomInset, proxy.safeAreaInsets.bottom)
                        ChatEdgeBackdrop(edge: .bottom, fade: 96)
                            .frame(height: proxy.size.height + bottom + 40)
                            .offset(y: -40)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                .background {
                    ChatInputShield()
                        .ignoresSafeArea(.container, edges: .bottom)
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    metrics.composerTop = frame.minY
                    composerBottom = frame.maxY
                    updateBottomState()
                    settleLatest()
                }
                .modifier(ComposerKeyboardAvoidance(focused: composing.wrappedValue))
        }
    }

    private func settleLatest() {
        guard bottomState.pinned, !metrics.dragging, revealAnchor == nil else { return }
        scrollPosition.scrollTo(edge: .bottom)
    }

    private func followLatest() {
        revealAnchor = nil
        metrics.dragging = false
        bottomState.followLatest()
    }

    private var distanceFromLatest: CGFloat {
        if pad != nil { return metrics.padDistanceFromLatest }
        guard metrics.composerTop > 0 else { return 0 }
        return max(0, metrics.bottomMarkerY - metrics.composerTop + 8)
    }

    private func updateBottomState() {
        var next = bottomState
        next.update(distance: distanceFromLatest, userScrolling: metrics.dragging)
        if bottomState != next { bottomState = next }
    }

    private var placeholder: String { "给 \(bot.name) 发消息" }

    private func startIndex(in rows: [ChatRow]) -> Int {
        guard let floor, let index = rows.firstIndex(where: { $0.id == floor }) else {
            return max(0, rows.count - Self.page)
        }
        return index > 0 && rows[index - 1].role == .stamp ? index - 1 : index
    }

    private func firstHistoryRowID(in rows: [ChatRow], startingAt index: Int) -> String? {
        rows[index...].first { $0.role != .stamp && !$0.typing }?.id
    }

    private func revealEarlier(_ rows: [ChatRow], _ start: Int) {
        floor = firstHistoryRowID(in: rows, startingAt: max(0, start - Self.page))
    }

    private func preserveMessage(_ id: String?) {
        guard let anchor = metrics.visibleAnchor, anchor.id == id else { return }
        metrics.scrollView?.stopScrollingAndZooming()
        revealAnchor = anchor
    }

    private func updateRevealAnchor(_ anchor: RevealAnchor) {
        metrics.visibleAnchor = anchor
        guard let revealAnchor, revealAnchor.id == anchor.id, let scroll = metrics.scrollView else { return }
        let shift = anchor.y - revealAnchor.y
        guard abs(shift) >= 0.5 else { return }
        let minimum = -scroll.adjustedContentInset.top
        let maximum = max(minimum, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
        let offset = scroll.contentOffset
        let target = min(maximum, max(minimum, offset.y + shift))
        guard abs(target - offset.y) >= 0.5 else { return }
        scroll.setContentOffset(CGPoint(x: offset.x, y: target), animated: false)
    }

    private func transcribed(_ text: String, sendImmediately: Bool) {
        if sendImmediately {
            submit(text, clearDraft: false)
        } else {
            draft += text
            composing.wrappedValue = true
        }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        submit(text, clearDraft: true)
    }

    private func submit(_ text: String, clearDraft: Bool) {
        guard !text.isEmpty else { return }
        followLatest()
        store.submit(objectContext?.message(text) ?? text)
        sent += 1
        if clearDraft { draft = "" }
    }

    private func read(_ row: ChatRow) {
        if pad == nil {
            reading = row
        } else if let body = row.body {
            openDetail(.reply(title: longReplyTitle(body), text: body, row: row))
        }
    }

    private func showSpace(_ address: ArtifactAddress, _ opening: SpaceOpening, _ source: String) {
        if pad == nil || !address.isHTML {
            openSpace(address, opening, source)
        } else {
            openDetail(.space(address: address, opening: opening, source: source))
        }
    }

    private func openDetail(_ detail: PadChatDetail) {
        downloads?.cancel()
        self.detail = detail
        detailMode = .automatic
        objectContext = detail.context
    }

    private func closeDetail() {
        detailMode = .closed
        objectContext = nil
    }

    private func askAboutDetail(returnToChat: Bool) {
        guard let detail else { return }
        detailMode = returnToChat ? .closed : .automatic
        objectContext = detail.context
        composing.wrappedValue = true
    }

    private func historyControl(_ rows: [ChatRow], start: Int, firstMessage: String?) -> some View {
        let history = store.historyLoad
        let remote = start == 0
        return VStack(spacing: 6) {
            Button {
                if remote {
                    store.loadEarlier()
                    guard store.historyLoad == .loading else { return }
                    preserveMessage(firstMessage)
                    floor = firstMessage
                } else {
                    preserveMessage(firstMessage)
                    revealEarlier(rows, start)
                }
            } label: {
                HStack(spacing: 6) {
                    if remote, history == .loading {
                        ProgressView().controlSize(.mini)
                        Text("正在加载更早的消息…")
                    } else if remote, case .failed = history {
                        Text("重试加载更早的消息")
                    } else {
                        Text("更早的消息")
                    }
                }
                .font(.caption.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .buttonStyle(.glass)
            .tint(.primary)
            .disabled(remote && history == .loading)
            if remote, case .failed(let reason) = history {
                Text("早期消息加载失败：\(reason)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    @ViewBuilder
    private func gate(_ rows: [ChatRow]) -> some View {
        if rows.isEmpty {
            if snapshot.view != nil {
                welcome
            } else if reconnecting {
                ContentUnavailableView {
                    Label("暂时无法连接 lulu", systemImage: "wifi.exclamationmark")
                } description: {
                    Text("正在尝试重新连接。")
                }
                .allowsHitTesting(false)
            }
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("你好，我是 \(bot.name)").font(.largeTitle.weight(.bold))
                Text("交给我的事，我会记住并替你跟进。").font(.title3).foregroundStyle(Color.primary.opacity(0.85))
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Self.suggestions, id: \.self) { text in
                    Button {
                        draft = text
                        composing.wrappedValue = true
                    } label: {
                        Text(text).font(.subheadline.weight(.medium)).padding(.horizontal, 4).padding(.vertical, 4)
                    }
                    .buttonStyle(.glass)
                    .tint(.primary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, pad == nil ? 24 : 16)
        .frame(maxWidth: pad?.chatWidth ?? .infinity)
        .frame(maxWidth: .infinity)
    }
}

private struct ScrollLayout: Equatable {
    let content: CGSize
    let viewport: CGSize
    let bottomInset: CGFloat
}

private struct RevealAnchor: Equatable {
    let id: String
    let y: CGFloat
}

private final class Metrics {
    weak var scrollAnchor: UIView?

    var scrollView: UIScrollView? {
        var ancestor = scrollAnchor?.superview
        while let view = ancestor {
            if let scrollView = view as? UIScrollView { return scrollView }
            ancestor = view.superview
        }
        return nil
    }

    var visibleAnchor: RevealAnchor?
    var bottomMarkerY: CGFloat = 0
    var composerTop: CGFloat = 0
    var padDistanceFromLatest: CGFloat = 0
    var dragging = false
}

private struct ChatScrollAnchor: UIViewRepresentable {
    let metrics: Metrics

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        metrics.scrollAnchor = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}
