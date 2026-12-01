import CoreText
import SwiftUI

struct NoteTypography: Equatable {
    let category: UIContentSizeCategory

    func font(_ style: UIFont.TextStyle = .body, bold: Bool = false,
              italic: Bool = false, code: Bool = false) -> UIFont {
        let traits = UITraitCollection(preferredContentSizeCategory: category)
        let size = UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).pointSize
        if code {
            let mono = UIFont.monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular)
            if italic, let descriptor = mono.fontDescriptor.withSymbolicTraits(mono.fontDescriptor.symbolicTraits.union(.traitItalic)) {
                return UIFont(descriptor: descriptor, size: size)
            }
            return mono
        }
        let weight = bold ? 700 : 400
        let variation = UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String)
        let axes = [0x77676874: weight]
        let chinese = UIFontDescriptor(fontAttributes: [.name: "SourceHanSerifCNVF-ExtraLight", variation: axes])
        let descriptor = UIFontDescriptor(fontAttributes: [
            .name: italic ? "Newsreader16pt-Italic" : "Newsreader16pt-Regular",
            variation: axes,
            .cascadeList: [chinese]
        ])
        return UIFont(descriptor: descriptor, size: size)
    }

    func apply(to text: inout AttributedString, style: UIFont.TextStyle, bold: Bool) {
        for run in text.runs {
            let intent = run.inlinePresentationIntent ?? []
            text[run.range].font = Font(font(style, bold: bold || intent.contains(.stronglyEmphasized),
                                             italic: intent.contains(.emphasized), code: intent.contains(.code)))
        }
    }
}
