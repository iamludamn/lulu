import AVFoundation
import Observation
import LuluKit
import UIKit

@MainActor @Observable
final class VoiceTranscription {
    private enum Phase { case idle, starting, recording, processing }
    private var phase = Phase.idle
    var starting: Bool { phase == .starting }
    var recording: Bool { phase == .recording }
    var processing: Bool { phase == .processing }
    private(set) var levels = Array(repeating: CGFloat.zero, count: 32)
    private var smoothedLevel: CGFloat = 0
    private(set) var error: String?
    private var id: String?
    @ObservationIgnored private var audio: VoiceAudioGraph?
    @ObservationIgnored private weak var store: BotStore?
    @ObservationIgnored private var asrStarted = false
    @ObservationIgnored private var ready = false
    @ObservationIgnored private var pending = Data()
    @ObservationIgnored private var completion: ((String) -> Void)?
    @ObservationIgnored private var dictation: ((String) -> Void)?
    @ObservationIgnored private var partial: ((String) -> Void)?
    @ObservationIgnored private var latest = ""
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var bytes = 0

    private static let byteLimit = 60 * 32_000
    private static let packetSize = 6400

    func start(_ store: BotStore, onPartial: ((String) -> Void)? = nil, onDictation: ((String) -> Void)? = nil) {
        cancel()
        error = nil
        guard store.snapshot.link == .online else {
            error = "连接后可使用语音听写"
            return
        }
        let token = UUID().uuidString
        id = token
        phase = .starting
        self.store = store
        partial = onPartial
        dictation = onDictation
        Task { [weak self] in
            let granted = await AVAudioApplication.requestRecordPermission()
            guard let self, self.isCurrent(token) else { return }
            guard granted else { self.fail("请在系统设置中允许麦克风访问"); return }
            guard let store = self.store, store.snapshot.link == .online else {
                self.fail("连接后可使用语音听写")
                return
            }
            if self.dictation == nil { self.startAudio(token) }
            else { self.startASR(token, store: store) }
        }
    }

    func finish(_ completion: ((String) -> Void)? = nil) {
        guard let token = id, !processing else { return }
        guard recording else {
            fail("录音尚未开始，请稍后重试")
            return
        }
        stopAudio()
        self.completion = completion
        phase = .processing
        flush(final: true)
        setTimeout(.seconds(16), for: token) { $0.fail("语音识别超时，请重试") }
    }

    private func startASR(_ token: String, store: BotStore) {
        asrStarted = true
        store.startASR(token, onEvent: { [weak self] event in self?.receive(event) },
                       onError: { [weak self] message in self?.fail(message) })
        if dictation != nil { setTimeout(.seconds(5), for: token) { $0.fail("语音识别启动超时，请重试") } }
    }

    func cancel() {
        let text = latest
        let save = dictation
        reset()
        if !text.isEmpty { save?(text) }
    }

    private func reset() {
        let previous = id
        id = nil
        stopAudio()
        timeout?.cancel()
        timeout = nil
        if asrStarted, let previous { store?.cancelASR(previous) }
        asrStarted = false
        ready = false
        store = nil
        pending = Data()
        bytes = 0
        latest = ""
        completion = nil
        dictation = nil
        partial = nil
        phase = .idle
    }

    private func isCurrent(_ token: String) -> Bool {
        guard id == token else { return false }
        if UIApplication.shared.applicationState == .background {
            cancel()
            return false
        }
        return true
    }

    private func fail(_ message: String) {
        cancel()
        error = message
    }

    private func setTimeout(_ duration: Duration, for token: String, action: @escaping (VoiceTranscription) -> Void) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: duration) } catch { return }
            guard let self, self.isCurrent(token) else { return }
            action(self)
        }
    }

    private func receive(_ event: JSONValue) {
        guard let id, event["sessionId"]?.string == id, isCurrent(id) else { return }
        switch event["type"]?.string {
        case "asr.ready":
            guard !ready else { return }
            ready = true
            if dictation != nil { startAudio(id) }
            else { flush(final: processing) }
        case "asr.error":
            fail(event["message"]?.string ?? "语音识别失败，请重试")
        case "asr.transcript":
            let text = (event["text"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if event["final"] == .bool(true) {
                let done = dictation ?? completion
                let result = text.isEmpty && dictation != nil ? latest : text
                reset()
                if result.isEmpty { error = "没有听清，请再试一次" }
                else { done?(result) }
            } else if !text.isEmpty {
                latest = text
                partial?(text)
            }
        default: break
        }
    }

    private func flush(final: Bool = false) {
        guard ready, let id else { return }
        while pending.count >= Self.packetSize {
            store?.sendASRAudio(Data(pending.prefix(Self.packetSize)), session: id)
            pending.removeFirst(Self.packetSize)
        }
        if final {
            if !pending.isEmpty {
                store?.sendASRAudio(pending, session: id)
                pending = Data()
            }
            store?.finishASR(id)
        }
    }

    private func startAudio(_ token: String) {
        setTimeout(.seconds(5), for: token) { $0.fail("麦克风启动超时，请重试") }
        let graph = VoiceAudioGraph(mode: .transcription, onInput: { [weak self] data, decibels in
            let level = CGFloat(min(1, max(0, (decibels + 55) / 47)))
            Task { @MainActor [weak self] in
                self?.capture(data, level: level, token: token)
            }
        })
        audio = graph
        graph.enqueue { [weak self] graph in
            do {
                try graph.start()
            } catch {
                let message = "录音启动失败：\(error.localizedDescription)"
                Task { @MainActor [weak self] in
                    guard let self, self.isCurrent(token) else { return }
                    self.fail(message)
                }
            }
        }
    }

    private func capture(_ data: Data, level: CGFloat, token: String) {
        guard isCurrent(token), starting || recording else { return }
        if starting {
            guard let store, store.snapshot.link == .online else {
                fail("连接后可使用语音听写")
                return
            }
            phase = .recording
            if !asrStarted { startASR(token, store: store) }
            setTimeout(.seconds(60), for: token) {
                if $0.dictation != nil { $0.finish() }
                else { $0.fail("录音超时，请控制在 60 秒以内") }
            }
        }
        let smoothing = level > smoothedLevel ? 0.65 : 0.25
        smoothedLevel += (level - smoothedLevel) * smoothing
        levels.removeFirst()
        levels.append(smoothedLevel)
        let count = min(data.count, Self.byteLimit - bytes)
        bytes += count
        pending.append(contentsOf: data.prefix(count))
        flush()
        if bytes == Self.byteLimit {
            if dictation != nil { finish() }
            else { fail("录音已超过 60 秒") }
        }
    }

    private func stopAudio() {
        smoothedLevel = 0
        levels = Array(repeating: 0, count: 32)
        audio?.cancel()
        audio = nil
    }
}
