import SwiftUI
import UIKit

/// How a character's balloon looks on the stage: the balloon the ghost has on the stage (`choiceKey`, from its menu or
/// its page in the Ghost Library), else the balloon and colours the widget uses for that character (the ghost's own
/// layout, else the app's settings)
struct StageBalloonStyle {
    let balloon: String
    let textHex: String
    let bubbleHex: String

    /// The ghost's balloon on the stage: a balloon's name, "None" for the plain bubble; not set, the widget's
    static func choiceKey(_ ghost: String) -> String { "stageBalloon.\(GhostFactory.normalize(ghost))" }

    static func choice(_ ghost: String, defaults: UserDefaults? = GhostFactory.sharedDefaults) -> String? {
        defaults?.string(forKey: choiceKey(ghost))
    }

    /// nil: the same as the widget
    static func setChoice(_ balloon: String?, for ghost: String, defaults: UserDefaults? = GhostFactory.sharedDefaults) {
        if let balloon { defaults?.set(balloon, forKey: choiceKey(ghost)) } else { defaults?.removeObject(forKey: choiceKey(ghost)) }
    }

    /// The balloons that can be chosen (those installed), as the Widget Editor lists them
    static func installed(defaults: UserDefaults? = GhostFactory.sharedDefaults) -> [String] {
        defaults?.stringArray(forKey: "installedBalloons") ?? []
    }

    init(ghost: String, character: Int, defaults: UserDefaults? = GhostFactory.sharedDefaults) {
        if let chosen = Self.choice(ghost, defaults: defaults) {
            balloon = chosen
            bubbleHex = "#FFFFFF"
            textHex = BalloonManager.shared.fontColorHex(name: chosen) ?? "#000000"
            return
        }
        let layout = GhostLayout.load(ghost, defaults: defaults) ?? [:]
        let c = character == 0 ? "A" : "B"
        func value(_ key: String, _ fallback: String) -> String { layout[key] as? String ?? defaults?.string(forKey: key) ?? fallback }
        balloon = value("activeBalloon\(c)", "None")
        bubbleHex = value("bubbleColorHex\(c)", "#FFFFFF")
        // A balloon image's own text colour wins, as in the widget's preview
        textHex = BalloonManager.shared.fontColorHex(name: balloon) ?? value("fontColorHex\(c)", "#000000")
    }
}

/// One character's balloon on the stage, with its text as printed so far. Choices, anchors and links are tappable.
struct StageBalloonView: View {
    let balloon: ScriptPlayer.Balloon
    let links: [StageLink]
    let character: Int
    let style: StageBalloonStyle
    let width: CGFloat
    var waitingForClick = false
    var fontSize: CGFloat = 15
    /// The ghost, whose files the pictures in the balloon are (\_b)
    var ghost: String?
    let onLink: (StageLink) -> Void

    static let linkScheme = "stagelink"

    @State private var position = ScrollPosition(edge: .top)
    /// How far the text is scrolled, how tall it is and how tall its area (points): kept without redrawing the balloon
    /// on every frame of a scroll, only when an arrow comes or goes (`more`)
    @State private var scrolled = Scrolled()
    /// Whether there's text above, and below, what shows
    @State private var more = (up: false, down: false)

    final class Scrolled {
        var offset: CGFloat = 0, content: CGFloat = 0, visible: CGFloat = 0
    }

    var body: some View {
        let letterA = character == 0 ? "A" : "B"
        Group {
            if let image = BalloonManager.shared.getBalloonImage(name: style.balloon, character: letterA, variant: balloon.balloonID) {
                let area = BalloonManager.shared.textArea(name: style.balloon, character: letterA, variant: balloon.balloonID)
                let scale = min(width / max(image.size.width, 1), 1.6)
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                ZStack(alignment: .topLeading) {
                    Image(uiImage: image).resizable().frame(width: size.width, height: size.height)
                    text
                        .frame(width: area.width * size.width, height: area.height * size.height, alignment: .topLeading)
                        .offset(x: area.minX * size.width, y: area.minY * size.height)
                    pictures(scale: scale)
                    arrows(in: size, scale: scale, letter: letterA)
                }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
            } else {
                text
                    .padding(14)
                    .frame(width: width, alignment: .topLeading)
                    .frame(maxHeight: 240, alignment: .topLeading)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(RoundedRectangle(cornerRadius: 18).fill(Color(hex: style.bubbleHex).opacity(0.94)))
                    .overlay(alignment: .topLeading) { pictures(scale: fontSize / FontStyle.baseHeight) }
                    .overlay(alignment: .trailing) { plainArrows }
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
            }
        }
        // Press and hold: copy, translate or share what it says
        .lineActions(plainText)
        .environment(\.openURL, OpenURLAction { url in
            if url.scheme == Self.linkScheme, let i = Int(url.host ?? ""), links.indices.contains(i) { onLink(links[i]) }
            return .handled
        })
        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: character == 0 ? .bottomTrailing : .bottomLeading)))
    }

    private var text: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                // Paragraph by paragraph, each in its own alignment (\f[align])
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                    if let gap = paragraph.gap {
                        Color.clear.frame(height: fontSize * 1.2 * CGFloat(gap) / 100)
                    } else if paragraph.parts.isEmpty {
                        // An empty line keeps its height
                        Color.clear.frame(height: fontSize * 1.2)
                    } else {
                        paragraph.parts.reduce(Text("")) { line, part in
                            switch part {
                            case .text(let text): return line + Text(text)
                            case .image(let image): return line + Text(Image(uiImage: image)).baselineOffset(-fontSize * 0.15)
                            }
                        }
                            .foregroundColor(Color(hex: style.textHex))
                            .multilineTextAlignment(paragraph.align == "center" ? .center : paragraph.align == "right" ? .trailing : .leading)
                            .frame(maxWidth: .infinity, alignment: paragraph.align == "center" ? .center : paragraph.align == "right" ? .trailing : .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Color.clear.frame(height: 1)
            }
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: [CGFloat].self) { [$0.contentOffset.y, $0.contentSize.height, $0.containerSize.height] } action: { _, new in
            (scrolled.offset, scrolled.content, scrolled.visible) = (new[0], new[1], new[2])
            let now = (up: new[0] > 1, down: new[0] + new[2] < new[1] - 1)
            if now != more { more = now }
        }
        // New text scrolls into view, as SSP's balloon does
        .onChange(of: balloon.pieces.count) { position.scrollTo(edge: .bottom) }
        .onChange(of: balloon.pieces.last?.text.count) { position.scrollTo(edge: .bottom) }
    }

    private var canScrollUp: Bool { more.up }
    private var canScrollDown: Bool { more.down }

    /// Scrolls the text a page up (-1) or down (1)
    private func page(_ direction: CGFloat) {
        let target = scrolled.offset + direction * max(scrolled.visible * 0.8, 1)
        withAnimation(.easeOut(duration: 0.2)) { position.scrollTo(y: min(max(target, 0), max(scrolled.content - scrolled.visible, 0))) }
    }

    /// The balloon's own scroll arrows (arrow0, arrow1) where it puts them, while there's more text that way
    @ViewBuilder
    private func arrows(in size: CGSize, scale: CGFloat, letter: String) -> some View {
        if let spots = BalloonManager.shared.arrowPositions(name: style.balloon, character: letter, variant: balloon.balloonID) {
            ForEach([0, 1], id: \.self) { n in
                if n == 0 ? canScrollUp : canScrollDown {
                    let spot = n == 0 ? spots.up : spots.down
                    Group {
                        if let image = BalloonManager.shared.arrowImage(name: style.balloon, n) {
                            Image(uiImage: image).resizable().frame(width: image.size.width * scale, height: image.size.height * scale)
                        } else {
                            Image(systemName: n == 0 ? "chevron.up" : "chevron.down").font(.system(size: fontSize * 0.8, weight: .semibold))
                                .foregroundStyle(Color(hex: style.textHex).opacity(0.6))
                        }
                    }
                    .contentShape(Rectangle().inset(by: -8))
                    .onTapGesture { page(n == 0 ? -1 : 1) }
                    .offset(x: min(spot.x * size.width, size.width - 16), y: min(spot.y * size.height, size.height - 16))
                    .accessibilityLabel(n == 0 ? "Scroll up" : "Scroll down")
                }
            }
        } else {
            plainArrows.frame(width: size.width, height: size.height, alignment: .trailing)
                .padding(.trailing, 6)
        }
    }

    /// Up and down chevrons on the right, for balloons without arrows of their own
    private var plainArrows: some View {
        VStack {
            Image(systemName: "chevron.up").opacity(canScrollUp ? 1 : 0).onTapGesture { page(-1) }
            Spacer(minLength: 0)
            Image(systemName: "chevron.down").opacity(canScrollDown ? 1 : 0).onTapGesture { page(1) }
        }
        .font(.system(size: fontSize * 0.7, weight: .semibold))
        .foregroundStyle(Color(hex: style.textHex).opacity(0.45))
        .padding(.vertical, 10)
        .padding(.trailing, 4)
        .allowsHitTesting(canScrollUp || canScrollDown)
    }

    /// What the balloon says so far, as plain text
    var plainText: String {
        balloon.pieces.map { $0.gap != nil ? "\n" : $0.text }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// One line (or wrapped paragraph) of the balloon: its text and alignment, or a gap (\n[half]) in percent
    struct Paragraph {
        var parts: [Part] = []
        var align: String?
        var gap: Int?
        var started = false

        enum Part {
            case text(AttributedString)
            case image(UIImage)
        }

        mutating func add(_ text: AttributedString) {
            if case .text(let last)? = parts.last { parts[parts.count - 1] = .text(last + text) } else { parts.append(.text(text)) }
        }
    }

    /// The balloon's text split into paragraphs at its line breaks
    var paragraphs: [Paragraph] {
        var out = [Paragraph](), current = Paragraph()
        func close() { out.append(current); current = Paragraph() }
        for piece in balloon.pieces {
            if let gap = piece.gap {
                // \n[half] after a line break: half a line of space. Straight after text it ends the line first,
                // moving down only what's more than a line.
                if current.started {
                    close()
                    if gap > 100 { out.append(Paragraph(gap: gap - 100)) }
                } else {
                    out.append(Paragraph(gap: gap))
                }
                continue
            }
            if let file = piece.image {
                // A picture in the text, at the balloon's scale
                if let image = picture(file, scale: fontSize / FontStyle.baseHeight) {
                    if !current.started { current.align = piece.style.align; current.started = true }
                    current.parts.append(.image(image))
                }
                continue
            }
            let lines = piece.text.components(separatedBy: "\n")
            for (i, line) in lines.enumerated() {
                if i > 0 { close() }
                guard !line.isEmpty else { continue }
                if !current.started { current.align = piece.style.align; current.started = true }
                current.add(styled(ScriptPlayer.Piece(text: line, style: piece.style, link: piece.link)))
            }
        }
        // The last line counts only if it has something in it
        if current.started || out.isEmpty { out.append(current) }
        if waitingForClick {
            var mark = AttributedString(" ▼")
            mark.font = .system(size: fontSize * 0.7)
            mark.foregroundColor = .secondary
            out[out.count - 1].add(mark)
        }
        return out
    }

    /// The pictures placed in the balloon (\_b[file,x,y]), `scale` points per balloon pixel
    private func pictures(scale: CGFloat) -> some View {
        ForEach(Array(balloon.images.enumerated()), id: \.offset) { _, placed in
            if let image = picture(placed.file, scale: scale) {
                Image(uiImage: image).offset(x: placed.x * scale, y: placed.y * scale).allowsHitTesting(false)
            }
        }
    }

    private static let pictureCache = NSCache<NSString, UIImage>()

    /// One of the ghost's pictures (relative to its ghost/master folder, matched as SSP would on Windows), drawn `scale`
    /// times its size
    func picture(_ file: String, scale: CGFloat) -> UIImage? {
        guard let ghost, let path = StageSound.find(file, ghost: ghost)?.path else { return nil }
        let key = "\(path)@\(scale)" as NSString
        if let cached = Self.pictureCache.object(forKey: key) { return cached }
        guard let original = UIImage(contentsOfFile: path) else { return nil }
        let size = CGSize(width: original.size.width * scale, height: original.size.height * scale)
        let scaled = UIGraphicsImageRenderer(size: size).image { _ in original.draw(in: CGRect(origin: .zero, size: size)) }
        Self.pictureCache.setObject(scaled, forKey: key)
        return scaled
    }

    /// A piece of text, styled (FontStyle, as the widget draws it), a link underlined in the accent colour
    private func styled(_ piece: ScriptPlayer.Piece) -> AttributedString {
        var part = StyledText.attributed(piece.text, style: piece.style, size: fontSize, always: true)
        if let link = piece.link {
            part.link = URL(string: "\(Self.linkScheme)://\(link)")
            part.foregroundColor = .accentColor
            part.underlineStyle = .single
        }
        return part
    }
}
