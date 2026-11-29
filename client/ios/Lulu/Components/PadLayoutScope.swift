import SwiftUI

extension EnvironmentValues {
    @Entry var padLayout: PadLayout? = nil
}

struct PadLayoutScope<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var container = CGSize.zero
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .environment(\.padLayout, PadLayout(width: container.width, height: container.height,
                                               accessibilityText: typeSize.isAccessibilitySize))
            .background {
                Color.clear
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { container = $0 }
                    .ignoresSafeArea(.keyboard, edges: .bottom)
            }
    }
}

enum PadSheetStyle {
    case form, page
}

private struct PadSheet: ViewModifier {
    let style: PadSheetStyle
    let phoneDetents: Set<PresentationDetent>?
    @Environment(\.padLayout) private var layout
    @Environment(\.verticalSizeClass) private var heightClass

    func body(content: Content) -> some View {
        if let layout {
            sized(content)
                .presentationDetents([.large])
                .presentationCompactAdaptation(horizontal: .automatic, vertical: .sheet)
                .presentationDragIndicator(layout.shortHeight || heightClass == .compact ? .hidden : .automatic)
        } else if let phoneDetents {
            content.presentationDetents(phoneDetents)
        } else {
            content
        }
    }

    @ViewBuilder
    private func sized(_ content: Content) -> some View {
        switch style {
        case .form: content.presentationSizing(.form)
        case .page: content.presentationSizing(.page)
        }
    }
}

private struct PadFormColumn: ViewModifier {
    @Environment(\.padLayout) private var layout

    func body(content: Content) -> some View {
        if let layout {
            content
                .frame(maxWidth: layout.formWidth)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { Color(uiColor: .systemGroupedBackground).ignoresSafeArea() }
        } else {
            content
        }
    }
}

extension View {
    func padSheet(_ style: PadSheetStyle, phoneDetents: Set<PresentationDetent>? = nil) -> some View {
        modifier(PadSheet(style: style, phoneDetents: phoneDetents))
    }

    func padFormColumn() -> some View {
        modifier(PadFormColumn())
    }
}
