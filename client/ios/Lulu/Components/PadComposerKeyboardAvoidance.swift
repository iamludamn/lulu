import SwiftUI
import UIKit

struct PadComposerKeyboardAvoidance: ViewModifier {
    let focused: Bool
    @State private var height: CGFloat = 0
    @State private var clearance: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .padding(.bottom, focused ? clearance : 0)
            .background {
                KeyboardProbe(inputHeight: focused ? height : 0) { clearance = $0 }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

private struct KeyboardProbe: UIViewRepresentable {
    let inputHeight: CGFloat
    let onClearance: (CGFloat) -> Void

    func makeUIView(context: Context) -> Surface { Surface() }

    func updateUIView(_ view: Surface, context: Context) {
        view.inputHeight = inputHeight
        view.onClearance = onClearance
        view.measure()
    }

    static func dismantleUIView(_ view: Surface, coordinator: ()) { view.detach() }

    final class Surface: UIView {
        var inputHeight: CGFloat = 0
        var onClearance: (CGFloat) -> Void = { _ in }
        private let tracker = GuideTracker()
        private var clearance: CGFloat = 0

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if tracker.superview !== window {
                detach()
                if let window {
                    tracker.translatesAutoresizingMaskIntoConstraints = false
                    window.insertSubview(tracker, at: 0)
                    NSLayoutConstraint.activate([
                        tracker.leadingAnchor.constraint(equalTo: window.leadingAnchor),
                        tracker.trailingAnchor.constraint(equalTo: window.trailingAnchor),
                        tracker.topAnchor.constraint(equalTo: window.topAnchor),
                        tracker.bottomAnchor.constraint(equalTo: window.bottomAnchor)
                    ])
                    tracker.onLayout = { [weak self] in self?.measure() }
                }
            }
            measure()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            measure()
        }

        func detach() {
            tracker.onLayout = nil
            tracker.removeFromSuperview()
        }

        func measure() {
            let next = neededClearance()
            guard next != clearance else { return }
            clearance = next
            DispatchQueue.main.async { [weak self] in
                guard let self, self.clearance == next else { return }
                self.onClearance(next)
            }
        }

        private func neededClearance() -> CGFloat {
            guard inputHeight > 0, let window, tracker.window === window else { return 0 }
            let keyboard = tracker.convert(tracker.keyboardLayoutGuide.layoutFrame, to: self)
            let input = CGRect(x: bounds.minX, y: bounds.maxY - inputHeight,
                               width: bounds.width, height: inputHeight)
            guard !input.intersection(keyboard).isEmpty else { return 0 }
            let top = convert(CGPoint(x: 0, y: window.safeAreaInsets.top + 56), from: window).y
            return max(0, min(ceil(input.maxY - keyboard.minY + 8), floor(input.minY - top)))
        }
    }

    private final class GuideTracker: UIView {
        var onLayout: (() -> Void)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            accessibilityElementsHidden = true
            let guide = keyboardLayoutGuide
            guide.followsUndockedKeyboard = true
            guide.usesBottomSafeArea = false
            let marker = UIView()
            marker.translatesAutoresizingMaskIntoConstraints = false
            addSubview(marker)
            NSLayoutConstraint.activate([
                marker.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
                marker.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
                marker.topAnchor.constraint(equalTo: guide.topAnchor),
                marker.bottomAnchor.constraint(equalTo: guide.bottomAnchor)
            ])
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            onLayout?()
        }
    }
}
