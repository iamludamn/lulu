import SwiftUI

struct NoteComposer: View {
    let transcription: VoiceTranscription
    let voiceAvailable: Bool
    let dictating: Bool
    let uploading: Bool
    let onAttach: () -> Void
    let onMicrophone: () -> Void
    let onCancelVoice: () -> Void
    @Environment(\.padLayout) private var pad

    private var controlSize: CGFloat { pad == nil ? noteToolbarButtonSize : 44 }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onAttach) {
                Group {
                    if uploading { ProgressView().controlSize(.small) }
                    else { Image(systemName: "paperclip").font(.system(size: 17, weight: .medium)) }
                }
                .foregroundStyle(.primary)
                .frame(width: controlSize, height: controlSize)
                .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .disabled(dictating || uploading)
            .accessibilityLabel(uploading ? "正在上传附件" : "插入附件")

            if dictating {
                dictationPill
            } else {
                Spacer(minLength: 0)
            }

            Button(action: onMicrophone) {
                Image(systemName: dictating ? "stop.fill" : "mic.fill")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(transcription.recording ? Color.red : Color.primary)
                    .opacity(voiceAvailable || dictating ? 1 : 0.55)
                    .frame(width: controlSize, height: controlSize)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .disabled(uploading || (dictating ? !transcription.recording : !voiceAvailable))
            .accessibilityLabel(dictating ? "完成听写" : "开始听写")
            .accessibilityHint(!voiceAvailable && !dictating ? "离线时可用键盘听写" : "")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 7)
    }

    private var dictationPill: some View {
        HStack(spacing: 0) {
            Group {
                if transcription.recording {
                    RecordingWaveform(levels: transcription.levels, spacing: 1.5)
                        .accessibilityLabel("正在听写")
                } else {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                            .accessibilityHidden(true)
                        Text(transcription.processing ? "正在定稿" : "正在连接")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.leading, 8)

            Button(action: onCancelVoice) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: pad == nil ? 36 : 44, height: pad == nil ? 36 : 44)
                    .contentShape(.circle)
            }
            .buttonStyle(PressHighlight(shape: Circle(), amount: 0.12))
            .accessibilityLabel("结束听写并保留已转写文字")
            .padding(.trailing, 2)
        }
        .frame(height: controlSize)
        .contentShape(.capsule)
        .glassEffect(.regular, in: .capsule)
    }
}
