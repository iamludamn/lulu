import SwiftUI
import UIKit

struct VoicePresentation<Atmosphere: View, Controls: View>: UIViewControllerRepresentable {
    let isPresented: Bool
    let duration: TimeInterval
    var respectsBottomSafeArea = false
    let atmosphere: Atmosphere?
    let controls: Controls?

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.respectsBottomSafeArea = respectsBottomSafeArea
        return controller
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.update(isPresented: isPresented, duration: duration, atmosphere: atmosphere, controls: controls)
    }

    final class Controller: UIViewController {
        private let atmosphere = UIHostingController<Atmosphere?>(rootView: nil)
        private let controls = UIHostingController<Controls?>(rootView: nil)
        private var isPresented = false
        private var revision = 0
        private let fadeKey = "voiceOpacity"
        var respectsBottomSafeArea = false

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
            view.accessibilityElementsHidden = true
            embed(atmosphere, top: view.topAnchor, bottom: view.bottomAnchor)
            embed(controls, top: view.safeAreaLayoutGuide.topAnchor,
                  bottom: respectsBottomSafeArea ? view.safeAreaLayoutGuide.bottomAnchor : view.bottomAnchor)
            atmosphere.view.isUserInteractionEnabled = false
        }

        func update(isPresented: Bool, duration: TimeInterval, atmosphere: Atmosphere?, controls: Controls?) {
            if isPresented {
                self.atmosphere.rootView = atmosphere
                self.controls.rootView = controls
            }
            guard isPresented != self.isPresented else { return }
            self.isPresented = isPresented
            revision += 1
            let revision = revision
            view.isUserInteractionEnabled = isPresented
            view.accessibilityElementsHidden = !isPresented
            if isPresented {
                self.atmosphere.view.layer.removeAnimation(forKey: fadeKey)
                setOpacity(1, of: self.atmosphere.view.layer)
                fade(self.controls.view.layer, from: 0, to: 1, duration: duration)
            } else {
                self.controls.view.layer.removeAnimation(forKey: fadeKey)
                setOpacity(0, of: self.controls.view.layer)
                self.controls.rootView = nil
                fade(self.atmosphere.view.layer, from: 1, to: 0, duration: duration) { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self, self.revision == revision else { return }
                        self.atmosphere.rootView = nil
                    }
                }
            }
        }

        private func embed(_ child: UIHostingController<some View>, top: NSLayoutYAxisAnchor, bottom: NSLayoutYAxisAnchor) {
            addChild(child)
            child.safeAreaRegions = []
            child.view.backgroundColor = .clear
            child.view.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child.view)
            NSLayoutConstraint.activate([
                child.view.topAnchor.constraint(equalTo: top),
                child.view.bottomAnchor.constraint(equalTo: bottom),
                child.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                child.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            ])
            child.didMove(toParent: self)
        }

        private func setOpacity(_ opacity: Float, of layer: CALayer) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.opacity = opacity
            CATransaction.commit()
        }

        private func fade(_ layer: CALayer, from: Float, to: Float, duration: TimeInterval, completion: (() -> Void)? = nil) {
            let animation = CABasicAnimation(keyPath: "opacity")
            animation.fromValue = from
            animation.toValue = to
            animation.duration = duration
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            CATransaction.setCompletionBlock(completion)
            layer.opacity = to
            layer.add(animation, forKey: fadeKey)
            CATransaction.commit()
        }
    }
}

struct PadVoiceControls: View {
    let voice: VoiceCall
    let hangUp: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var position = ScrollPosition(idType: UUID.self, edge: .bottom)

    private let ink = Color(red: 0.18, green: 0.29, blue: 0.38)

    var body: some View {
        GeometryReader { proxy in
            let metrics = PadLayout(width: proxy.size.width, height: proxy.size.height,
                                    accessibilityText: typeSize.isAccessibilitySize)
            let compact = metrics.voiceMode == .compact
            let landscape = metrics.voiceMode == .landscape
            let flow = landscape
                ? AnyLayout(HStackLayout(spacing: 48))
                : AnyLayout(VStackLayout(spacing: compact ? 8 : 24))
            VStack(spacing: compact ? 8 : 20) {
                flow {
                    status(compact: compact)
                        .frame(maxWidth: landscape ? 288 : metrics.voiceTranscriptWidth)
                        .layoutPriority(1)
                    transcript
                        .frame(maxWidth: metrics.voiceTranscriptWidth, maxHeight: .infinity)
                }
                .frame(maxWidth: 936, maxHeight: .infinity)
                actions(size: compact ? 48 : 68)
                    .layoutPriority(2)
            }
            .padding(.horizontal, compact ? 16 : 28)
            .padding(.top, compact ? 6 : 32)
            .padding(.bottom, compact ? 8 : 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func status(compact: Bool) -> some View {
        VStack(spacing: compact ? 2 : 10) {
            if !compact {
                Text("lu")
                    .font(.system(.largeTitle, design: .rounded, weight: .medium))
                    .accessibilityHidden(true)
            }
            Text(voice.muted && voice.ready ? "已静音" : voice.status)
                .font(compact ? .headline : .title2)
                .multilineTextAlignment(.center)
                .contentTransition(.opacity)
                .accessibilityAddTraits(.isHeader)
        }
        .foregroundStyle(ink)
    }

    private var transcript: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(voice.lines) { line in
                    CallTranscriptRow(mine: line.mine, text: line.text, oppositeMargin: 28)
                }
            }
            .scrollTargetLayout()
            .padding(.vertical, 8)
        }
        .scrollPosition($position)
        .defaultScrollAnchor(.bottom)
        .onChange(of: voice.lines.last?.id) { _, id in
            if let id { position.scrollTo(id: id, anchor: .bottom) }
        }
    }

    private func actions(size: CGFloat) -> some View {
        HStack(spacing: 32) {
            Button { voice.setMuted(!voice.muted) } label: {
                Image(systemName: voice.muted ? "mic.slash.fill" : "mic.fill")
                    .frame(width: size, height: size)
                    .modifier(VoiceGlassCircle())
            }
            .accessibilityLabel(voice.muted ? "取消静音" : "静音")
            .disabled(!voice.ready)
            Button(action: hangUp) {
                Image(systemName: "phone.down.fill")
                    .foregroundStyle(Color(red: 0.56, green: 0.14, blue: 0.16))
                    .frame(width: size, height: size)
                    .modifier(VoiceGlassCircle())
            }
            .accessibilityLabel("关闭语音对话")
            .keyboardShortcut(.cancelAction)
        }
        .font(.title2)
        .foregroundStyle(ink)
        .buttonStyle(.plain)
    }
}
