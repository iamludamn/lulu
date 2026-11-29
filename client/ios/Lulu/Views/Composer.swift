import LuluKit
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

struct Composer: View {
    @Binding var draft: String
    let store: BotStore
    let transcription: VoiceTranscription
    let onTranscribed: (String, Bool) -> Void
    let busy: Bool
    let placeholder: String
    var focused: FocusState<Bool>.Binding
    let onSend: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.padLayout) private var pad
    @State private var listening = false
    @State private var showPreparation = false
    private enum VoiceTarget { case send, text, cancel }
    @Namespace private var inputSpace
    @State private var inputFrame = CGRect.zero
    @State private var microphoneFrame = CGRect.zero
    @State private var voiceTarget: VoiceTarget = .send
    @State private var notice: String?
    @State private var noticeTask: Task<Void, Never>?

    private var canSend: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var tapRecording: Bool { !listening && (transcription.starting || transcription.recording) }

    private var voiceHint: String? {
        if listening {
            switch voiceTarget {
            case .send: return "松开发送"
            case .text: return "松手转文字"
            case .cancel: return "松手取消"
            }
        }
        if transcription.starting { return showPreparation ? "正在准备录音…" : nil }
        if transcription.recording { return "轻点停止并转写" }
        return transcription.processing ? "正在识别…" : notice
    }

    var body: some View {
        let controls = HStack(alignment: .bottom, spacing: 8) {
            HStack(alignment: .bottom, spacing: 6) {
                TextField("", text: $draft, axis: .vertical)
                    .font(.body)
                    .lineLimit(1...6)
                    .focused(focused)
                    .accessibilityLabel(placeholder)
                    .padding(.leading, 18)
                    .padding(.vertical, 13)
                    .overlay(alignment: .leading) {
                        if draft.isEmpty {
                            Group {
                                if transcription.recording {
                                    RecordingWaveform(levels: transcription.levels)
                                        .frame(height: 28)
                                } else {
                                    Text(placeholder)
                                        .font(.body)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .padding(.leading, 18)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                        }
                    }
                if canSend {
                    sendButton
                    .padding(7)
                    .transition(.asymmetric(
                        insertion: reduceMotion ? .opacity : .scale.combined(with: .opacity),
                        removal: .identity
                    ))
                    .accessibilityLabel(busy ? "追加" : "发送")
                }
            }
            .padding(.trailing, canSend ? 0 : 14)
            .frame(minHeight: 48)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24, style: .continuous))
            .overlay {
                if listening && voiceTarget == .text {
                    RoundedRectangle(cornerRadius: 24)
                        .strokeBorder(Color.accentColor, lineWidth: 1.5)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(inputSpace)) } action: { inputFrame = $0 }
            .allowsHitTesting(!listening)
            .accessibilityHidden(listening)
            .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: canSend)
            microphone
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(inputSpace)) } action: { microphoneFrame = $0 }
        }
        GlassEffectContainer(spacing: 6) { controls }
        .coordinateSpace(name: inputSpace)
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
        .overlay(alignment: .top) {
            if let voiceHint {
                Text(voiceHint)
                    .font(.caption)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .glassEffect(.regular, in: .capsule)
                    .offset(y: -48)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: listening)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: voiceTarget)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: notice)
        .onChange(of: transcription.error) { _, error in
            if let error {
                listening = false
                voiceTarget = .send
                showNotice(error)
            }
        }
        .task(id: transcription.starting) {
            showPreparation = false
            guard transcription.starting else { return }
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            guard !Task.isCancelled, transcription.starting else { return }
            showPreparation = true
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { revokeListening() }
        }
        .onDisappear { revokeListening() }
    }

    @ViewBuilder
    private var sendButton: some View {
        let button = Button(action: onSend) {
            Image(systemName: "arrow.up")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Color.accentColor, in: .circle)
        }
        .buttonStyle(.plain)
        if pad != nil {
            button.keyboardShortcut(.return, modifiers: .command)
        } else {
            button
        }
    }

    private func showNotice(_ message: String) {
        noticeTask?.cancel()
        notice = message
        noticeTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { notice = nil }
        }
    }

    private var microphone: some View {
        ZStack {
            if transcription.processing {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: tapRecording ? "stop.fill" : "mic.fill")
                    .font(.system(size: 19, weight: .medium))
            }
        }
        .foregroundStyle(listening || tapRecording ? .primary : .secondary)
        .frame(width: 48, height: 48)
        .accessibilityHidden(true)
        .overlay {
            VoiceInteraction(
                isEnabled: !transcription.processing,
                isTapRecording: tapRecording,
                onTap: toggleTranscription,
                onHold: beginListening,
                onDrag: updateListening,
                onRelease: finishListening,
                onCancel: cancelListening
            )
        }
        .glassEffect(.regular.interactive(), in: .circle)
    }

    private func toggleTranscription() {
        guard !listening, !transcription.processing else { return }
        if transcription.starting {
            transcription.cancel()
        } else if tapRecording {
            transcription.finish { text in onTranscribed(text, false) }
        } else {
            startTranscription()
        }
    }

    private func beginListening() {
        guard !tapRecording, !transcription.processing else { return }
        listening = true
        startTranscription()
    }

    private func startTranscription() {
        noticeTask?.cancel()
        notice = nil
        showPreparation = false
        transcription.start(store)
    }

    private func updateListening(_ location: CGPoint) {
        guard listening else { return }
        let next = target(at: location)
        guard next != voiceTarget else { return }
        voiceTarget = next
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func finishListening(_ location: CGPoint) {
        guard listening else { return }
        switch target(at: location) {
        case .send:
            transcription.finish { text in onTranscribed(text, true) }
        case .text:
            transcription.finish { text in onTranscribed(text, false) }
        case .cancel: transcription.cancel(); showNotice("已取消")
        }
        listening = false
        voiceTarget = .send
    }

    private func cancelListening() {
        guard listening else { return }
        transcription.cancel()
        listening = false
        voiceTarget = .send
        showNotice("已取消")
    }

    private func revokeListening() {
        transcription.cancel()
        listening = false
        voiceTarget = .send
        showPreparation = false
        noticeTask?.cancel()
        notice = nil
    }

    private func target(at location: CGPoint) -> VoiceTarget {
        let point = CGPoint(x: microphoneFrame.minX + location.x, y: microphoneFrame.minY + location.y)
        let circle = Circle().path(in: microphoneFrame)
        if circle.contains(point) { return .send }
        let input = RoundedRectangle(cornerRadius: 24).path(in: inputFrame)
        return input.contains(point) ? .text : .cancel
    }
}

struct ComposerKeyboardAvoidance: ViewModifier {
    let focused: Bool
    @State private var keyboardTop: CGFloat?
    @State private var containerBottom: CGFloat?

    func body(content: Content) -> some View {
        content
            .padding(.bottom, overlap)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: {
                containerBottom = $0
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { notification in
                guard let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
                      let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                        .first(where: { $0.activationState == .foregroundActive })?.keyWindow else { return }
                let keyboardFrame = window.convert(frame, from: window.screen.coordinateSpace)
                let coversBottom = keyboardFrame.maxY >= window.bounds.maxY - 1 && keyboardFrame.minY < window.bounds.maxY
                keyboardTop = coversBottom ? keyboardFrame.minY : nil
            }
    }

    private var overlap: CGFloat {
        guard focused, let keyboardTop, let containerBottom else { return 0 }
        return max(0, containerBottom - keyboardTop)
    }
}

private struct VoiceInteraction: UIViewRepresentable {
    let isEnabled: Bool
    let isTapRecording: Bool
    let onTap: () -> Void
    let onHold: () -> Void
    let onDrag: (CGPoint) -> Void
    let onRelease: (CGPoint) -> Void
    let onCancel: () -> Void

    func makeUIView(context: Context) -> Surface {
        Surface(self)
    }

    func updateUIView(_ view: Surface, context: Context) {
        view.interaction = self
        view.isUserInteractionEnabled = isEnabled
        view.accessibilityTraits = isEnabled ? .button : [.button, .notEnabled]
        view.accessibilityLabel = isTapRecording ? "停止录音并转写" : "语音输入"
        view.accessibilityHint = isTapRecording ? nil : "轻点开始录音，按住可直接发送"
    }

    final class Surface: UIView {
        var interaction: VoiceInteraction
        private let impact = UIImpactFeedbackGenerator(style: .medium)

        init(_ interaction: VoiceInteraction) {
            self.interaction = interaction
            super.init(frame: .zero)
            backgroundColor = .clear
            isAccessibilityElement = true

            let tap = TouchDownTapGestureRecognizer(target: self, action: #selector(tapped))
            tap.onTouchDown = { [weak self] in
                guard let self, self.interaction.isEnabled else { return }
                self.impact.impactOccurred()
            }
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
            hold.minimumPressDuration = 0.35
            tap.require(toFail: hold)
            addGestureRecognizer(tap)
            addGestureRecognizer(hold)
        }

        required init?(coder: NSCoder) { return nil }

        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            hypot(point.x - bounds.midX, point.y - bounds.midY) <= min(bounds.width, bounds.height) / 2
        }

        override func accessibilityActivate() -> Bool {
            guard interaction.isEnabled else { return false }
            interaction.onTap()
            return true
        }

        @objc private func tapped() {
            guard interaction.isEnabled else { return }
            interaction.onTap()
        }

        @objc private func held(_ gesture: UILongPressGestureRecognizer) {
            let point = gesture.location(in: self)
            switch gesture.state {
            case .began:
                guard interaction.isEnabled else { return }
                interaction.onHold()
                interaction.onDrag(point)
            case .changed:
                interaction.onDrag(point)
            case .ended:
                interaction.onRelease(point)
            case .cancelled, .failed:
                interaction.onCancel()
            default:
                break
            }
        }
    }
}

private final class TouchDownTapGestureRecognizer: UITapGestureRecognizer {
    var onTouchDown: (() -> Void)?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        onTouchDown?()
        super.touchesBegan(touches, with: event)
    }
}
