import SwiftUI
import WidgetKit
import AppIntents

struct GhostWidgetEntryView : View {
    var entry: Provider.Entry
    /// This widget's ghost's own layout (GhostLayout); settings it doesn't have come from the global ones
    let layout: [String: Any]
    /// The surface each character shows, decoded once per render: the characters, their tap areas and the choice
    /// menu's placement all use it, and decoding each time cost the widget memory and time
    let shownA: (name: String, image: UIImage)?
    let shownB: (name: String, image: UIImage)?
    /// A third character's surface (\p[2] and up), when one is on screen and the shell has a picture for it
    let shownC: UIImage?

    init(entry: Provider.Entry) {
        self.entry = entry
        let defaults = GhostFactory.sharedDefaults
        if let saved = GhostLayout.load(entry.ghost, defaults: defaults) {
            self.layout = saved
        } else if entry.ghost == GhostDialogueStore.shared.ghostName {
            // The app's ghost: the global settings are its layout (from before layouts were kept per ghost)
            self.layout = [:]
        } else {
            // Another ghost (chosen in Edit Widget) that has never had a layout: not the app ghost's look
            self.layout = GhostLayout.starting(for: entry.ghost, defaults: defaults)
        }
        let shell = Self.shell(for: entry.ghost)
        self.shownA = Self.shownSurface(entry.conversation.charA_surface, character: 0, ghost: entry.ghost, shell: shell)
        // B is only needed while he's on screen, or to place a choice menu by him
        let needB = entry.charBVisible || !(entry.conversation.choices ?? []).isEmpty
        self.shownB = needB ? Self.shownSurface(entry.conversation.charB_surface, character: 1, ghost: entry.ghost, shell: shell) : nil
        self.shownC = entry.third.flatMap { third in
            (third.surface ?? Self.defaultSurface(character: third.index, ghost: entry.ghost, shell: shell))
                .flatMap { GhostFactory.getGhost(name: entry.ghost).getSurface(name: $0, shell: shell, groupURL: GhostFactory.containerURL, bundle: Bundle.main) }
        }
    }

    /// The surface the shell starts character `n` on (descript.txt `char2.seriko.defaultsurface`, …), if it says
    static func defaultSurface(character n: Int, ghost: String, shell: String) -> String? {
        let key = "\(ghost)/\(shell)/\(n)"
        if let known = defaultSurfaces[key] { return known }
        let found = readDefaultSurface(character: n, ghost: ghost, shell: shell)
        defaultSurfaces[key] = .some(found)
        return found
    }
    /// Read once per timeline (each entry is drawn on its own)
    private static var defaultSurfaces = [String: String?]()

    private static func readDefaultSurface(character n: Int, ghost: String, shell: String) -> String? {
        guard let g = GhostFactory.containerURL,
              let data = try? Data(contentsOf: g.appendingPathComponent("Ghosts/\(ghost)/shells/\(shell)/descript.txt")) else { return nil }
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .shiftJIS) ?? ""
        let key = "char\(n).seriko.defaultsurface,"
        guard let line = text.components(separatedBy: .newlines).first(where: { $0.lowercased().hasPrefix(key) }),
              let id = Int(line.dropFirst(key.count).trimmingCharacters(in: .whitespaces)) else { return nil }
        return "surface\(id)"
    }

    func layoutValue<T>(_ key: String, _ fallback: T) -> T {
        (layout[key] as? T) ?? (GhostFactory.sharedDefaults?.object(forKey: key) as? T) ?? fallback
    }
    
    var charAScale: Double { layoutValue("charAScale", 1.0) }
    var charBScale: Double { layoutValue("charBScale", 1.0) }
    var charAx: Double { layoutValue("charAx", 10.0) }
    var charAy: Double { layoutValue("charAy", 0.0) }
    var charBx: Double { layoutValue("charBx", 15.0) }
    var charBy: Double { layoutValue("charBy", 0.0) }
    var masterStackOrder: String { layoutValue("masterStackOrder", "Bubbles over Characters") }
    var charStackOrder: String { layoutValue("charStackOrder", "A over B") }
    var bubbleStackOrder: String { layoutValue("bubbleStackOrder", "B over A") }
    
    var bubbleOpacityA: Double { layoutValue("bubbleOpacityA", 0.75) }
    var fontSizeA: Double { layoutValue("fontSizeA", 11.0) }
    var bubblePaddingA: Double { layoutValue("bubblePaddingA", 16.0) }
    var fontColorHexA: String { layoutValue("fontColorHexA", "#000000") }
    var bubbleColorHexA: String { layoutValue("bubbleColorHexA", "#FFFFFF") }
    var cornerRadiusA: Double { layoutValue("cornerRadiusA", 20.0) }
    var showTailA: Bool { layoutValue("showTailA", true) }
    // Mirrors the balloon image (its tail points the other way), or puts the drawn bubble's tail on the other side
    var flipBalloonA: Bool { layoutValue("flipBalloonA", false) }
    var bubbleAx: Double { layoutValue("bubbleAx", 0.0) }
    var bubbleAy: Double { layoutValue("bubbleAy", 0.0) }
    
    var bubbleOpacityB: Double { layoutValue("bubbleOpacityB", 0.75) }
    var fontSizeB: Double { layoutValue("fontSizeB", 11.0) }
    var bubblePaddingB: Double { layoutValue("bubblePaddingB", 16.0) }
    var fontColorHexB: String { layoutValue("fontColorHexB", "#000000") }
    var bubbleColorHexB: String { layoutValue("bubbleColorHexB", "#FFFFFF") }
    var cornerRadiusB: Double { layoutValue("cornerRadiusB", 20.0) }
    var showTailB: Bool { layoutValue("showTailB", true) }
    var flipBalloonB: Bool { layoutValue("flipBalloonB", false) }
    var bubbleBx: Double { layoutValue("bubbleBx", 0.0) }
    var bubbleBy: Double { layoutValue("bubbleBy", 156.0) }
    // Per character; the app copies the old shared bubbleMaxWidth/Height into these
    var bubbleMaxWidthA: Double { layoutValue("bubbleMaxWidthA", 220.0) }
    var bubbleMaxHeightA: Double { layoutValue("bubbleMaxHeightA", 300.0) }
    var bubbleMaxWidthB: Double { layoutValue("bubbleMaxWidthB", 220.0) }
    var bubbleMaxHeightB: Double { layoutValue("bubbleMaxHeightB", 300.0) }
    // Legacy balloon per character; "None" = the drawn bubble using the colour/corner/tail settings
    var activeBalloonA: String { layoutValue("activeBalloonA", "None") }
    var activeBalloonB: String { layoutValue("activeBalloonB", "None") }
    var balloonInsetA: Double { layoutValue("balloonInsetA", 20.0) }
    var balloonInsetB: Double { layoutValue("balloonInsetB", 20.0) }
    // Keep Balloon Shape: draw balloon images at their own proportions, sized by balloonScale, instead of stretching them
    var balloonFixedA: Bool { layoutValue("balloonFixedA", true) }
    var balloonFixedB: Bool { layoutValue("balloonFixedB", true) }
    var balloonScaleA: Double { layoutValue("balloonScaleA", 0.5) }
    var balloonScaleB: Double { layoutValue("balloonScaleB", 0.5) }
    var textOffsetX_A: Double { layoutValue("textOffsetX_A", 0.0) }
    var textOffsetY_A: Double { layoutValue("textOffsetY_A", 0.0) }
    var textOffsetX_B: Double { layoutValue("textOffsetX_B", 0.0) }
    var textOffsetY_B: Double { layoutValue("textOffsetY_B", 0.0) }

    /// fullColor normally; accented or vibrant when the home screen uses the Clear or Tinted look. Then iOS replaces the
    /// background with Liquid Glass and draws content in one tint colour, except images marked full colour (the
    /// characters and balloon images are).
    @Environment(\.widgetRenderingMode) var renderingMode

    /// A drawn bubble's fill: its colour normally; in the Clear/Tinted looks a faint fill, since iOS tints every
    /// shape the same colour as the text and a solid bubble would hide it
    func drawnFill(_ hex: String) -> Color { renderingMode == .fullColor ? Color(hex: hex) : Color.white.opacity(0.2) }
    @AppStorage("showTapAreas", store: GhostFactory.sharedDefaults) var showTapAreas = false
    /// Behavior > Fade Between Messages: balloons and expressions fade from one message to the next
    @AppStorage("fadeMessages", store: GhostFactory.sharedDefaults) var fadeMessages = true
    var fade: AnyTransition { fadeMessages ? .opacity : .identity }

    /// The shell applied for the active ghost in the app.
    var activeShell: String { Self.shell(for: entry.ghost) }

    static func shell(for ghost: String) -> String {
        let defaults = GhostFactory.sharedDefaults
        let map = defaults?.dictionary(forKey: "ghostShellMap") as? [String: String]
        return map?[ghost] ?? "master"
    }

    /// The surface a character actually shows: the one asked for, or their default pose (surface0 / surface10) when the
    /// shell has no image for it (e.g. ghosts written for another shell), so the character doesn't vanish.
    static func shownSurface(_ requested: String, character: Int, ghost ghostName: String, shell: String) -> (name: String, image: UIImage)? {
        let ghost = GhostFactory.getGhost(name: ghostName)
        let groupURL = GhostFactory.containerURL
        func surface(_ name: String) -> UIImage? { ghost.getSurface(name: name, shell: shell, groupURL: groupURL, bundle: Bundle.main) }
        if let image = surface(requested) { return (requested, image) }
        let fallback = character == 0 ? "surface0" : "surface10"
        if let image = surface(fallback) { return (fallback, image) }
        return nil
    }

    // MARK: Touch

    /// Invisible tap areas over each character's hit regions (head, face, ... from the shell's surfaces.txt). Drawn above
    /// the full-widget "next" button so these taps win; tapping anywhere else still advances the conversation. Only parts
    /// the ghost has a reaction for get an area, except on a ghost running on its engine, which decides for itself.
    /// Areas are placed at absolute positions with .position: widget button hit areas follow layout, and .offset (which
    /// the sprites use) only moves the drawing, so offset areas weren't where they appeared.
    @ViewBuilder func touchLayer() -> some View {
        let groupURL = GhostFactory.containerURL
        let ghostName = entry.ghost
        let onEngine = GhostEngineSession.isActive(ghostName)
        // On its engine, every part and both characters can be tapped
        let reactions = Set(GhostDictionary.loadEvents("touch.json", ghostName: ghostName, groupURL: groupURL).keys)
            .union(onEngine ? ["touch.0", "touch.1"] : [])
        if !reactions.isEmpty {
            let regions = GhostDictionary.loadHitRegions(ghostName: ghostName, shell: activeShell, groupURL: groupURL)
            let tapB = entry.charBVisible ? shownB : nil
            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    // Same placement as charAView (bottom-trailing, then offset) and charBView (bottom-leading, then offset)
                    if let image = shownA?.image {
                        let width = 250 * charAScale
                        let height = image.size.height * width / max(image.size.width, 1)
                        touchAreas(character: 0, image: image, origin: CGPoint(x: geo.size.width - width + charAx, y: geo.size.height - height + charAy),
                                   width: width, regions: regions[shownA?.name ?? ""] ?? [], reactions: reactions, everyPart: onEngine)
                    }
                    if let image = tapB?.image {
                        let width = 140 * charBScale
                        let height = image.size.height * width / max(image.size.width, 1)
                        touchAreas(character: 1, image: image, origin: CGPoint(x: charBx, y: geo.size.height - charBy - height),
                                   width: width, regions: regions[tapB?.name ?? ""] ?? [], reactions: reactions, everyPart: onEngine)
                    }
                }
            }
        }
    }

    /// Tap areas for one character whose sprite's top-left is at `origin` (widget coordinates) and is `width` wide.
    /// Region coordinates are in the surface image's pixels. A character with no regions but a whole-character
    /// reaction is tappable all over. With `everyPart`, every region is tappable.
    @ViewBuilder func touchAreas(character: Int, image: UIImage, origin: CGPoint, width: CGFloat, regions: [HitRegion], reactions: Set<String>, everyPart: Bool = false) -> some View {
        let scale = width / max(image.size.width, 1)
        let anywhere = reactions.contains("touch.\(character)")
        let tappable = regions.filter { everyPart || anywhere || reactions.contains("touch.\(character).\($0.part.lowercased())") }
        if regions.isEmpty && anywhere {
            touchButton(character: character, part: "")
                .frame(width: width, height: image.size.height * scale)
                .position(x: origin.x + width / 2, y: origin.y + image.size.height * scale / 2)
        }
        ForEach(tappable, id: \.self) { region in
            let w = CGFloat(region.right - region.left) * scale, h = CGFloat(region.bottom - region.top) * scale
            touchButton(character: character, part: region.part)
                .frame(width: w, height: h)
                .position(x: origin.x + CGFloat(region.left) * scale + w / 2, y: origin.y + CGFloat(region.top) * scale + h / 2)
        }
    }

    func touchButton(character: Int, part: String) -> some View {
        // "Show Tap Areas" (Behavior settings) tints them so their placement can be checked on the home screen
        Button(intent: TouchIntent(character: character, part: part, ghost: entry.ghost)) {
            (showTapAreas ? Color.red.opacity(0.3) : Color.clear).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    /// The widget's background (its container background). A view of its own, so it reads the rendering mode where it's
    /// drawn: read from here, outside the widget's view tree, it would always be the default.
    func backgroundView() -> some View { WidgetBackground(date: entry.date) }

    var body: some View {
        if entry.needsSetup { setupView() } else { ghostView() }
    }

    /// Before the app has been opened: there's no ghost to show yet. No buttons, so a tap opens the app.
    func setupView() -> some View {
        VStack(spacing: 8) {
            Image(systemName: "sparkles").font(.system(size: 28, weight: .semibold))
            Text("Almost ready").font(.system(size: 17, weight: .bold, design: .rounded))
            Text("Open Ukagaka Widget once to finish setting up. Your ghosts will appear here.")
                .font(.system(size: 13, design: .rounded)).multilineTextAlignment(.center)
        }
        .foregroundColor(Color(hex: "#2B2B2B"))
        .padding(20)
        .frame(maxWidth: 260)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.9)))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    func ghostView() -> some View {
        ZStack {
            if masterStackOrder == "Characters over Bubbles" { bubblesStack().zIndex(0); charactersStack().zIndex(1) }
            else { charactersStack().zIndex(0); bubblesStack().zIndex(1) }
            Button(intent: NextTopicIntent(ghost: entry.ghost)) { Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle()) }.buttonStyle(.plain).zIndex(100)
            touchLayer().zIndex(101)
            choiceButtons().zIndex(102)
        }
        // Between timeline entries: balloons and expressions fade (Fade Between Messages), else switch at once
        .contentTransition(fadeMessages ? .opacity : .identity)
        .animation(fadeMessages ? .easeInOut(duration: 0.45) : nil, value: entry.date)
    }
    
    // Choice menu (Balloons > Choice Menu)
    /// "B" (over Character B, the default), "A" (over Character A) or "center"; menuX/menuY move it from there
    var menuPosition: String { layoutValue("menuPosition", ChoiceMenuLayout.defaultPosition) }
    var menuX: Double { layoutValue("menuX", 0.0) }
    var menuY: Double { layoutValue("menuY", 0.0) }
    var menuWidth: Double { layoutValue("menuWidth", ChoiceMenuLayout.defaultWidth) }
    var menuFontSize: Double { layoutValue("menuFontSize", ChoiceMenuLayout.defaultFontSize) }
    /// "balloonA", "balloonB" or "custom" (see ChoiceMenuLayout.colors)
    var menuColors: String { layoutValue("menuColors", "balloonA") }
    var menuTextColorHex: String { layoutValue("menuTextColorHex", "#000000") }
    var menuButtonColorHex: String { layoutValue("menuButtonColorHex", "#FFFFFF") }
    var menuOpacity: Double { layoutValue("menuOpacity", 1.0) }

    /// The ghost's choices as buttons, placed and coloured by the Choice Menu settings
    @ViewBuilder func choiceButtons() -> some View {
        if let all = entry.conversation.choices, !all.isEmpty {
            let choices = Array(all.prefix(5))
            let colors = ChoiceMenuLayout.colors(style: menuColors, customText: menuTextColorHex, customButton: menuButtonColorHex,
                                                 balloonA: activeBalloonA, fontHexA: fontColorHexA, bubbleHexA: bubbleColorHexA,
                                                 balloonB: activeBalloonB, fontHexB: fontColorHexB, bubbleHexB: bubbleColorHexB)
            GeometryReader { geo in
                let a = ChoiceMenuLayout.characterFrame("A", x: charAx, y: charAy, width: 250 * charAScale,
                                                        image: shownA?.image, widget: geo.size)
                let b = ChoiceMenuLayout.characterFrame("B", x: charBx, y: charBy, width: 140 * charBScale,
                                                        image: shownB?.image, widget: geo.size)
                let anchor = ChoiceMenuLayout.anchor(position: menuPosition, widget: geo.size, characterA: a, characterB: b)
                let menu = ChoiceMenuLayout.size(choices: choices.count, fontSize: menuFontSize, width: menuWidth)
                VStack(spacing: ChoiceMenuLayout.buttonSpacing) {
                    ForEach(Array(choices.enumerated()), id: \.offset) { _, choice in
                        let label = Text(choice.label)
                            .font(.system(size: menuFontSize, weight: .semibold, design: .rounded))
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundColor(Color(hex: colors.text))
                            .padding(.horizontal, 14).padding(.vertical, 6)
                            .background(Capsule().fill(drawnFill(colors.fill)).opacity(menuOpacity).shadow(color: .black.opacity(0.2), radius: 3, x: 0, y: 1))
                            .overlay(Capsule().stroke(Color.black.opacity(0.15), lineWidth: 1))
                        // A ghost's link (\j, \![open,browser], an anchor to a web address) opens the page
                        if SakuraScript.isLink(choice), let url = URL(string: choice.id) {
                            Link(destination: url) { label }
                        } else {
                            Button(intent: ChoiceIntent(id: choice.id, ghost: entry.ghost)) { label }
                                .buttonStyle(.plain)
                        }
                    }
                }
                .frame(width: menuWidth)
                // .position, not .offset: button tap areas follow layout, and an offset only moves the drawing
                .position(ChoiceMenuLayout.center(anchor: anchor, offset: CGSize(width: menuX, height: menuY), menu: menu, widget: geo.size))
            }
            .unredacted()
        }
    }

    // Each keyed by what it shows, so a new expression or message fades in over the old one
    func a() -> some View { charAView().id(shownA?.name).transition(fade) }
    func b() -> some View { charBView().id(shownB?.name).transition(fade) }
    func balloonA() -> some View { bubbleAView().id(entry.conversation.charA_text).transition(fade) }
    func balloonB() -> some View { bubbleBView().id(entry.conversation.charB_text).transition(fade) }

    @ViewBuilder func charactersStack() -> some View { ZStack { charCView().id(entry.third?.surface).transition(fade); if charStackOrder == "A over B" { if entry.charBVisible { b() }; a() } else { a(); if entry.charBVisible { b() } } } }
    @ViewBuilder func bubblesStack() -> some View { ZStack { if bubbleStackOrder == "A over B" { if entry.showCharB { balloonB() }; balloonA() } else { balloonA(); if entry.showCharB { balloonB() } } ; bubbleCView().id(entry.third?.text).transition(fade) } }

    // A third character (\p[2] and up): beside Character B, a little smaller, with a balloon in B's style above it
    var charCWidth: Double { 120 * charBScale }
    var charCx: Double { charBx + 140 * charBScale + 4 }

    @ViewBuilder func charCView() -> some View {
        if let image = shownC {
            VStack { Spacer(); HStack { Image(uiImage: image).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFit().frame(width: charCWidth, alignment: .bottomLeading).offset(x: charCx, y: -charBy).unredacted(); Spacer() } }
        }
    }

    @ViewBuilder func bubbleCView() -> some View {
        if let third = entry.third, !third.text.isEmpty {
            let said = SakuraScript.balloon(in: third.text).text
            let height = shownC.map { $0.size.height * charCWidth / max($0.size.width, 1) } ?? 0
            VStack {
                Spacer()
                HStack {
                    BalloonText(text: said, size: fontSizeB, color: Color(hex: fontColorHexB), minimumScale: 0.7)
                        .padding(.horizontal, bubblePaddingB)
                        .padding(.vertical, bubblePaddingB - 2)
                        .background(
                            RoundedRectangle(cornerRadius: cornerRadiusB).fill(drawnFill(bubbleColorHexB))
                                .opacity(bubbleOpacityB).shadow(color: .black.opacity(0.15), radius: 4, x: 0, y: 2)
                        )
                        .unredacted()
                        .frame(maxWidth: min(bubbleMaxWidthB, 200), alignment: .bottomLeading)
                        .truncationMode(.tail)
                        .offset(x: charCx, y: -charBy - height * 0.8)
                    Spacer()
                }
            }
            .padding(.bottom, 12)
        }
    }
    
    @ViewBuilder func charAView() -> some View {
        if let charAImage = shownA?.image {
            VStack { Spacer(); HStack { Spacer(); Image(uiImage: charAImage).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFit().frame(width: 250 * charAScale, alignment: .bottomTrailing).offset(x: charAx, y: charAy).unredacted() } }
        }
    }

    @ViewBuilder func charBView() -> some View {
        if let charBImage = shownB?.image {
            VStack { Spacer(); HStack { Image(uiImage: charBImage).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFit().frame(width: 140 * charBScale, alignment: .bottomLeading).offset(x: charBx, y: -charBy).unredacted(); Spacer() } }
        }
    }
    
    /// What each character says in this message, and the balloon number it's said in (\b[n]; 0 the usual one)
    var saidA: (balloon: Int, text: String) { let b = SakuraScript.balloon(in: entry.conversation.charA_text); return (b.id ?? 0, b.text) }
    var faceA: (variant: Int, mirror: Bool) { BalloonManager.shared.facing(name: activeBalloonA, character: "A", variant: saidA.balloon, flip: flipBalloonA) }
    var saidB: (balloon: Int, text: String) { let b = SakuraScript.balloon(in: entry.conversation.charB_text); return (b.id ?? 0, b.text) }
    var faceB: (variant: Int, mirror: Bool) { BalloonManager.shared.facing(name: activeBalloonB, character: "B", variant: saidB.balloon, flip: flipBalloonB) }

    @ViewBuilder func bubbleAView() -> some View {
        VStack {
            HStack {
                if !entry.conversation.charA_text.isEmpty, balloonFixedA, let img = BalloonManager.shared.getBalloonImage(name: activeBalloonA, character: "A", variant: faceA.variant) {
                    // Keep Balloon Shape: the image at its own proportions, text in its text area
                    FixedBalloon(image: img, textArea: BalloonManager.shared.textArea(name: activeBalloonA, character: "A", variant: faceA.variant), scale: balloonScaleA, flip: faceA.mirror, opacity: bubbleOpacityA) {
                        BalloonText(text: saidA.text, size: fontSizeA, color: Color(hex: fontColorHexA))
                            .offset(x: textOffsetX_A, y: textOffsetY_A)
                    }.unredacted()
                } else if !entry.conversation.charA_text.isEmpty {
                    BalloonText(text: saidA.text, size: fontSizeA, color: Color(hex: fontColorHexA), minimumScale: 0.7)
                        .offset(x: textOffsetX_A, y: textOffsetY_A)
                        .padding(.horizontal, bubblePaddingA)
                        .padding(.vertical, bubblePaddingA - 2)
                        .background(
                            Group {
                                if let img = BalloonManager.shared.getBalloonImage(name: activeBalloonA, character: "A", variant: faceA.variant) {
                                    Image(uiImage: img)
                                        .resizable(capInsets: EdgeInsets(top: balloonInsetA, leading: balloonInsetA, bottom: balloonInsetA, trailing: balloonInsetA), resizingMode: .stretch)
                                        .widgetAccentedRenderingMode(.fullColor)
                                        .scaleEffect(x: faceA.mirror ? -1 : 1, y: 1)
                                        .opacity(bubbleOpacityA)
                                } else {
                                    ZStack(alignment: flipBalloonA ? .bottomLeading : .bottomTrailing) {
                                        RoundedRectangle(cornerRadius: cornerRadiusA).fill(drawnFill(bubbleColorHexA))
                                        if showTailA { PreviewTail(alignRight: !flipBalloonA).fill(drawnFill(bubbleColorHexA)).frame(width: 16, height: 14).offset(x: flipBalloonA ? 16 : -16, y: 13) }
                                    }.compositingGroup().opacity(bubbleOpacityA).shadow(color: .black.opacity(0.15), radius: 4, x: 0, y: 2)
                                }
                            }
                        )
                        .unredacted()
                        .frame(maxWidth: bubbleMaxWidthA, maxHeight: bubbleMaxHeightA, alignment: .topLeading)
                        .truncationMode(.tail)
                }
                Spacer()
            }
            Spacer()
        }.padding(.top, 25).padding(.leading, 20).padding(.trailing, 20).offset(x: bubbleAx, y: bubbleAy)
    }
    
    @ViewBuilder func bubbleBView() -> some View {
        VStack {
            Spacer()
            HStack {
                if !entry.conversation.charB_text.isEmpty, balloonFixedB, let img = BalloonManager.shared.getBalloonImage(name: activeBalloonB, character: "B", variant: faceB.variant) {
                    // Keep Balloon Shape: the image at its own proportions, text in its text area
                    FixedBalloon(image: img, textArea: BalloonManager.shared.textArea(name: activeBalloonB, character: "B", variant: faceB.variant), scale: balloonScaleB, flip: faceB.mirror, opacity: bubbleOpacityB) {
                        BalloonText(text: saidB.text, size: fontSizeB, color: Color(hex: fontColorHexB))
                            .offset(x: textOffsetX_B, y: textOffsetY_B)
                    }.unredacted()
                } else if !entry.conversation.charB_text.isEmpty {
                    BalloonText(text: saidB.text, size: fontSizeB, color: Color(hex: fontColorHexB), minimumScale: 0.7)
                        .offset(x: textOffsetX_B, y: textOffsetY_B)
                        .padding(.horizontal, bubblePaddingB)
                        .padding(.vertical, bubblePaddingB - 2)
                        .background(
                            Group {
                                if let img = BalloonManager.shared.getBalloonImage(name: activeBalloonB, character: "B", variant: faceB.variant) {
                                    Image(uiImage: img)
                                        .resizable(capInsets: EdgeInsets(top: balloonInsetB, leading: balloonInsetB, bottom: balloonInsetB, trailing: balloonInsetB), resizingMode: .stretch)
                                        .widgetAccentedRenderingMode(.fullColor)
                                        .scaleEffect(x: faceB.mirror ? -1 : 1, y: 1)
                                        .opacity(bubbleOpacityB)
                                } else {
                                    ZStack(alignment: flipBalloonB ? .bottomTrailing : .bottomLeading) {
                                        RoundedRectangle(cornerRadius: cornerRadiusB).fill(drawnFill(bubbleColorHexB))
                                        if showTailB { PreviewTail(alignRight: flipBalloonB).fill(drawnFill(bubbleColorHexB)).frame(width: 16, height: 14).offset(x: flipBalloonB ? -16 : 16, y: 13) }
                                    }.compositingGroup().opacity(bubbleOpacityB).shadow(color: .black.opacity(0.15), radius: 4, x: 0, y: 2)
                                }
                            }
                        )
                        .unredacted()
                        .frame(maxWidth: bubbleMaxWidthB, maxHeight: bubbleMaxHeightB, alignment: .topLeading)
                        .truncationMode(.tail)
                }
                Spacer()
            }.padding(.leading, 30).padding(.bottom, 150)
        }.offset(x: bubbleBx, y: bubbleBy)
    }
}

/// Behind the widget (Look > Background): the meadow photo, the user's photo, a colour, nothing, or glass (iOS 26). With
/// Day and Night on (App Settings > Time of Day), the meadow, the photo or the colour take the light of the entry's time.
struct WidgetBackground: View {
    let date: Date
    @AppStorage("useCustomBg", store: GhostFactory.sharedDefaults) var useCustomBg = false
    /// "image" (the meadow, or the user's photo with useCustomBg), "color", "none" or "glass" (experimental: whether it
    /// shows depends on iOS, since the widget is drawn without the wallpaper behind it)
    @AppStorage("widgetBackground", store: GhostFactory.sharedDefaults) var widgetBackground = "image"
    @AppStorage("widgetBackgroundColorHex", store: GhostFactory.sharedDefaults) var widgetBackgroundColorHex = "#3A6EA5"
    @AppStorage(DayCycle.widgetKey, store: GhostFactory.sharedDefaults) var dayCycle = true
    @Environment(\.widgetRenderingMode) var renderingMode

    var body: some View {
        // Liquid Glass needs iOS 26; before that a glass setting shows the picture instead
        if widgetBackground == "glass", #available(iOS 26, *) {
            Rectangle().fill(Color.white.opacity(0.05)).glassEffect(.regular, in: Rectangle())
        } else if widgetBackground == "color" {
            Color(hex: widgetBackgroundColorHex).overlay(light)
        } else if widgetBackground == "none" {
            Color.clear
        } else if useCustomBg, let g = GhostFactory.containerURL, let image = UIImage(contentsOfFile: g.appendingPathComponent("customBg.png").path) {
            Image(uiImage: image).resizable().scaledToFill().overlay(light)
        } else {
            Image("meadow").resizable().scaledToFill().overlay(light)
        }
    }

    /// The light at the entry's time, laid over the background (DayCycle.Light.overlay: widgets draw neither
    /// colorMultiply nor blend modes); none in the Clear and Tinted looks, where iOS draws its own background
    @ViewBuilder var light: some View {
        if dayCycle, renderingMode == .fullColor {
            let overlay = DayCycle.light(at: date).overlay
            overlay.color.opacity(overlay.opacity)
        }
    }
}
