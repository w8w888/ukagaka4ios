import SwiftUI

/// A balloon's text with the ghost's font changes (\f, `FontStyle`) drawn: bold, italic, underline, strike-through,
/// colour, size, font, raised and lowered text, and each line's alignment. Shared by the widget and the stage.
enum StyledText {
    /// Text in a style, over a balloon font of `size`. Unless `always`, a plain style leaves the font to the view.
    static func attributed(_ text: String, style: FontStyle, size: Double, always: Bool = false) -> AttributedString {
        var part = AttributedString(text)
        if always || style.bold || style.italic || style.scale != nil || style.face != nil || style.position != 0 {
            // Raised and lowered text is smaller, as in SSP
            let points = size * (style.scale ?? 1) * (style.position == 0 ? 1 : 0.7)
            var font = style.face.map { Font.custom($0, size: points) } ?? .system(size: points, design: .rounded)
            if style.bold { font = font.bold() }
            if style.italic { font = font.italic() }
            part.font = font
        }
        if style.position != 0 { part.baselineOffset = style.position > 0 ? size * 0.35 : -size * 0.15 }
        if style.underline { part.underlineStyle = .single }
        if style.strike { part.strikethroughStyle = .single }
        if let hex = style.color { part.foregroundColor = Color(hex: hex) }
        return part
    }

    /// A balloon's text (with its FONT and GAP markers) as one attributed string
    static func attributed(_ text: String, size: Double) -> AttributedString {
        FontStyle.runs(text).reduce(into: AttributedString()) { $0 += attributed($1.text, style: $1.style, size: size) }
    }

    /// Whether any line of the text is aligned other than to the left
    static func isAligned(_ text: String) -> Bool {
        FontStyle.runs(text).contains { $0.style.align != nil }
    }

    /// The text line by line, each with the alignment of the style it starts in
    static func paragraphs(_ text: String, size: Double) -> [(text: AttributedString, align: String?)] {
        var out = [(text: AttributedString, align: String?)]()
        var current = AttributedString(), align: String?, started = false
        for run in FontStyle.runs(text) {
            for (i, line) in run.text.components(separatedBy: "\n").enumerated() {
                if i > 0 { out.append((current, align)); current = AttributedString(); align = nil; started = false }
                guard !line.isEmpty else { continue }
                if !started { align = run.style.align; started = true }
                current += attributed(line, style: run.style, size: size)
            }
        }
        if started || out.isEmpty { out.append((current, align)) }
        return out
    }

    static func textAlignment(_ align: String?) -> TextAlignment { align == "center" ? .center : align == "right" ? .trailing : .leading }
    static func frameAlignment(_ align: String?) -> Alignment { align == "center" ? .center : align == "right" ? .trailing : .leading }
}

/// A balloon's text in the widget: one Text when nothing is aligned (as it always was), else line by line, each in its
/// own alignment (\f[align,center] menu headings)
struct BalloonText: View {
    let text: String
    let size: Double
    let color: Color
    var minimumScale: CGFloat = 0.5

    var body: some View {
        if StyledText.isAligned(text) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(StyledText.paragraphs(text, size: size).enumerated()), id: \.offset) { _, line in
                    Text(line.text.characters.isEmpty ? AttributedString(" ") : line.text)
                        .multilineTextAlignment(StyledText.textAlignment(line.align))
                        .frame(maxWidth: .infinity, alignment: StyledText.frameAlignment(line.align))
                }
            }
            .font(.system(size: size, weight: .regular, design: .rounded))
            .foregroundColor(color)
            .minimumScaleFactor(minimumScale)
        } else {
            Text(StyledText.attributed(text, size: size))
                .font(.system(size: size, weight: .regular, design: .rounded))
                .foregroundColor(color)
                .minimumScaleFactor(minimumScale)
                .multilineTextAlignment(.leading)
        }
    }
}
