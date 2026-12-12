import SwiftUI

struct PreviewWidget: View {
    var bgCustom: Bool
    var bgImage: UIImage?
    var charAx: Double; var charAy: Double; var charAScale: Double
    var charBx: Double; var charBy: Double; var charBScale: Double
    var masterStackOrder: String; var charStackOrder: String; var bubbleStackOrder: String
    
    var bubbleOpacityA: Double; var fontSizeA: Double; var bubblePaddingA: Double
    var fontColorA: Color; var bubbleColorA: Color; var cornerRadiusA: Double; var showTailA: Bool; var flipBalloonA: Bool
    var bubbleAx: Double; var bubbleAy: Double
    
    var bubbleOpacityB: Double; var fontSizeB: Double; var bubblePaddingB: Double
    var fontColorB: Color; var bubbleColorB: Color; var cornerRadiusB: Double; var showTailB: Bool; var flipBalloonB: Bool
    var bubbleBx: Double; var bubbleBy: Double
    var bubbleMaxWidthA: Double; var bubbleMaxHeightA: Double; var bubbleMaxWidthB: Double; var bubbleMaxHeightB: Double
    var activeBalloonA: String; var activeBalloonB: String; var balloonInsetA: Double; var balloonInsetB: Double
    var balloonFixedA: Bool; var balloonFixedB: Bool; var balloonScaleA: Double; var balloonScaleB: Double
    var textOffsetX_A: Double; var textOffsetY_A: Double
    var textOffsetX_B: Double; var textOffsetY_B: Double
    
    var imageA: UIImage?; var imageB: UIImage?
    var textA: String; var textB: String
    var showCharB: Bool
    /// The real widget's size on this device (see largeWidgetSize), so the preview lays out exactly as the widget does
    var size: CGSize = CGSize(width: 338, height: 354)
    /// "image", "color", "none" or "glass" (see WidgetEditor.backgroundPage). Glass is shown over a sample backdrop and
    /// none over a checkerboard, since the app can't see the home screen behind the widget.
    var background: String = "image"
    var backgroundColor: Color = .blue

    // Editing in the preview. Parts are "bubbleA", "bubbleB", "charA", "charB".
    /// A part was tapped (opens its settings)
    var onSelect: ((String) -> Void)? = nil
    /// A bubble ("A"/"B") was dragged by this distance, in widget points
    var onMoveBubble: ((String, CGSize) -> Void)? = nil
    /// A bubble's resize handle was dragged: its new max width, max height and balloon size
    var onResizeBubble: ((String, Double, Double, Double) -> Void)? = nil
    /// A bubble's frame at Bubble X/Y 0, 0 as last laid out (its size depends on its text), so the settings can keep
    /// the sliders inside the widget
    var onBubbleFrame: ((String, CGRect) -> Void)? = nil
    /// A character ("A"/"B") was dragged to this position X, Y
    var onMoveCharacter: ((String, Double, Double) -> Void)? = nil
    /// A character's resize handle was dragged: its new scale, and its position X, Y kept inside the widget
    var onResizeCharacter: ((String, Double, Double, Double) -> Void)? = nil

    // The choice menu (Balloons > Choice Menu), shown with these labels while its settings are open; nil hides it
    var menuLabels: [String]? = nil
    var menuPosition: String = ChoiceMenuLayout.defaultPosition
    var menuX: Double = 0; var menuY: Double = 0
    var menuWidth: Double = ChoiceMenuLayout.defaultWidth; var menuFontSize: Double = ChoiceMenuLayout.defaultFontSize
    var menuColors: String = "balloonA"; var menuTextColor: Color = .black; var menuButtonColor: Color = .white; var menuOpacity: Double = 1
    /// The menu was dragged: its new X/Y
    var onMoveMenu: ((Double, Double) -> Void)? = nil

    // While a drag is under way the preview moves things itself and reports only the result when it ends: updating
    // the settings on every step redrew the whole settings screen and made dragging stutter.
    @State var moving: [String: CGSize] = [:]
    @State var resizing: [String: CGSize] = [:]
    /// The part ("bubbleA", "charB", ...) showing its outline and resize handle
    @State var selectedPart: String? = nil
    /// Each bubble's frame in the preview as last laid out ("bubbleA"/"bubbleB"); a bubble's size depends on its
    /// text, so it's measured rather than worked out
    @State var frames: [String: CGRect] = [:]
    /// A bubble's frame when the current drag or resize started; moves and resizes are limited to keep it inside
    @State var startFrames: [String: CGRect] = [:]

    /// The large widget's size in points for a screen size, from Apple's published widget sizes (Human Interface
    /// Guidelines > Widgets). iPhone screens not in the list scale the closest smaller one; iPads use the closest one.
    static func largeWidgetSize(screen: CGSize) -> CGSize {
        let w = min(screen.width, screen.height), h = max(screen.width, screen.height)
        // iPad large widgets are square. These are the "canvas" sizes the widget is laid out at; the home screen
        // then draws it a little smaller on most iPads.
        let iPads: [(w: CGFloat, h: CGFloat, side: CGFloat)] = [
            (744, 1133, 305.5), (768, 1024, 305.5), (810, 1080, 320.5), (820, 1180, 342), (834, 1112, 327.5),
            (834, 1194, 342), (954, 1373, 350), (970, 1389, 350), (1024, 1366, 378.5), (1192, 1590, 412)
        ]
        if w >= 600 {
            let closest = iPads.min { (abs($0.w - w), abs($0.h - h)) < (abs($1.w - w), abs($1.h - h)) }!
            return CGSize(width: closest.side, height: closest.side)
        }
        let known: [(w: CGFloat, h: CGFloat, size: CGSize)] = [
            (430, 932, CGSize(width: 364, height: 382)), (428, 926, CGSize(width: 364, height: 382)),
            (414, 896, CGSize(width: 360, height: 379)), (414, 736, CGSize(width: 348, height: 357)),
            (393, 852, CGSize(width: 338, height: 354)), (390, 844, CGSize(width: 338, height: 354)),
            (375, 812, CGSize(width: 329, height: 345)), (375, 667, CGSize(width: 321, height: 324)),
            (360, 780, CGSize(width: 329, height: 345)), (320, 568, CGSize(width: 292, height: 311))
        ]
        if let exact = known.first(where: { $0.w == w && $0.h == h }) { return exact.size }
        let base = known.filter { $0.w <= w }.max { ($0.w, $0.h) < ($1.w, $1.h) } ?? known[0]
        let scale = w / base.w
        return CGSize(width: (base.size.width * scale).rounded(), height: (base.size.height * scale).rounded())
    }
    
    var body: some View {
        Group {
            if background == "color" {
                backgroundColor.frame(width: size.width, height: size.height)
            } else if background == "none" {
                Canvas { context, canvasSize in
                    let cell: CGFloat = 12
                    for row in 0 ..< Int(canvasSize.height / cell) + 1 {
                        for col in 0 ..< Int(canvasSize.width / cell) + 1 where (row + col) % 2 == 0 {
                            context.fill(Path(CGRect(x: CGFloat(col) * cell, y: CGFloat(row) * cell, width: cell, height: cell)), with: .color(.gray.opacity(0.3)))
                        }
                    }
                }
                .background(Color.white)
                .frame(width: size.width, height: size.height)
            } else if background == "glass", #available(iOS 26, *) {
                ZStack {
                    LinearGradient(colors: [.teal, .indigo, .pink], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Rectangle().fill(Color.white.opacity(0.05)).glassEffect(.regular, in: Rectangle())
                }
                .frame(width: size.width, height: size.height)
            } else if let bg = bgImage { Image(uiImage: bg).resizable().scaledToFill().frame(width: size.width, height: size.height) }
            else { Image("meadow").resizable().scaledToFill().frame(width: size.width, height: size.height) }
        }
        .contentShape(Rectangle())
        .onTapGesture { selectedPart = nil }
        .overlay(
            ZStack {
                if masterStackOrder == "Characters over Bubbles" { bubblesStack().zIndex(0); charactersStack().zIndex(1) }
                else { charactersStack().zIndex(0); bubblesStack().zIndex(1) }
                // Over everything, as on the widget
                choiceMenu().zIndex(2)
            }
            // Drags are measured here, not on the moving view, so they don't jitter as it moves
            .coordinateSpace(name: "preview")
        )
        .frame(width: size.width, height: size.height).clipped().cornerRadius(22)
    }

    private func drag(_ onChange: @escaping (CGSize) -> Void, ended: @escaping (CGSize) -> Void) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("preview"))
            .onChanged { onChange($0.translation) }
            .onEnded { ended($0.translation) }
    }

    // MARK: Characters

    @ViewBuilder func charactersStack() -> some View { ZStack { if charStackOrder == "A over B" { if showCharB { charBView() }; charAView() } else { charAView(); if showCharB { charBView() } } } }

    /// A character's base width in the widget (its image is fitted to this width, then scaled)
    func characterBaseWidth(_ character: String) -> Double { Self.characterBaseWidth(character) }

    /// A character's height for a width (its image's proportions)
    func characterHeight(_ character: String, width: Double) -> Double {
        Self.characterHeight(image: character == "A" ? imageA : imageB, width: width)
    }

    static func characterHeight(image: UIImage?, width: Double) -> Double {
        guard let img = image, img.size.width > 0 else { return width }
        return width * Double(img.size.height / img.size.width)
    }

    /// A character's base width in the widget (its image is fitted to this width, then scaled)
    static func characterBaseWidth(_ character: String) -> Double { character == "A" ? 250 : 140 }

    /// The largest scale at which a character fits the widget
    static func characterMaxScale(_ character: String, image: UIImage?, widget: CGSize) -> Double {
        let baseWidth = characterBaseWidth(character)
        return min(3.0, Double(widget.width) / baseWidth, Double(widget.height) / characterHeight(image: image, width: baseWidth))
    }

    /// How much of a character (of its width, and of its height) stays on the widget when it's moved past an edge
    static let minimumVisible = 0.25
    /// A character dragged to within this many points of a widget edge, from either side, snaps flush against it
    static let snapDistance = 8.0

    /// Where a character can be at a scale: past the widget's edges, as long as minimumVisible of it is still on the
    /// widget. A is placed from the bottom right (X moves it right, Y down), B from the bottom left (X moves it right,
    /// Y up); 0, 0 is flush with those edges.
    static func characterRange(_ character: String, scale: Double, image: UIImage?, widget: CGSize) -> (x: ClosedRange<Double>, y: ClosedRange<Double>) {
        let w = characterBaseWidth(character) * scale
        let h = characterHeight(image: image, width: w)
        let width = Double(widget.width), height = Double(widget.height), f = minimumVisible
        if character == "A" {
            return ((f * w - width)...((1 - f) * w), (f * h - height)...((1 - f) * h))
        }
        return ((-(1 - f) * w)...(width - f * w), (-(1 - f) * h)...(height - f * h))
    }

    /// The X and Y settings at which a character is flush with each widget edge (left/right, bottom/top)
    static func characterEdgeStops(_ character: String, scale: Double, image: UIImage?, widget: CGSize) -> (x: [Double], y: [Double]) {
        let w = characterBaseWidth(character) * scale
        let h = characterHeight(image: image, width: w)
        let width = Double(widget.width), height = Double(widget.height)
        if character == "A" { return ([0, w - width], [0, h - height]) }
        return ([0, width - w], [0, height - h])
    }

    /// `value`, moved onto the nearest stop within snapDistance of it
    static func snap(_ value: Double, to stops: [Double]) -> Double {
        stops.filter { abs($0 - value) <= snapDistance }.min { abs($0 - value) < abs($1 - value) } ?? value
    }

    /// A character's scale, including a resize under way. The handle is on the bottom corner away from the side the
    /// character is anchored to, so dragging it outwards grows the character, up to the size that fits the widget.
    func characterScale(_ character: String) -> Double {
        let base = character == "A" ? charAScale : charBScale
        guard let d = resizing["char" + character] else { return base }
        let baseWidth = characterBaseWidth(character)
        let w = baseWidth * base
        let grow = Double(character == "A" ? -d.width : d.width)
        return min(max(base * (w + grow) / w, 0.1), Self.characterMaxScale(character, image: character == "A" ? imageA : imageB, widget: size))
    }

    func characterRange(_ character: String) -> (x: ClosedRange<Double>, y: ClosedRange<Double>) {
        Self.characterRange(character, scale: characterScale(character), image: character == "A" ? imageA : imageB, widget: size)
    }

    /// A character's position while it's being dragged or resized (kept partly on the widget, and snapped flush to
    /// an edge it's close to), else its setting
    func characterPosition(_ character: String) -> (x: Double, y: Double) {
        let key = "char" + character
        let base = character == "A" ? (charAx, charAy) : (charBx, charBy)
        guard moving[key] != nil || resizing[key] != nil else { return base }
        let d = moving[key] ?? .zero
        let range = characterRange(character)
        let stops = Self.characterEdgeStops(character, scale: characterScale(character), image: character == "A" ? imageA : imageB, widget: size)
        // B's Y is a distance up from the bottom, so dragging down lowers it
        let x = base.0 + Double(d.width), y = base.1 + Double(character == "A" ? d.height : -d.height)
        return (Self.snap(min(max(x, range.x.lowerBound), range.x.upperBound), to: stops.x),
                Self.snap(min(max(y, range.y.lowerBound), range.y.upperBound), to: stops.y))
    }

    /// A character's frame on the widget, at its current position and scale
    func characterFrame(_ character: String) -> CGRect {
        let w = characterBaseWidth(character) * characterScale(character)
        let h = characterHeight(character, width: w)
        let p = characterPosition(character)
        let width = Double(size.width), height = Double(size.height)
        let origin = character == "A" ? CGPoint(x: width - w + p.x, y: height - h + p.y) : CGPoint(x: p.x, y: height - h - p.y)
        return CGRect(origin: origin, size: CGSize(width: w, height: h))
    }

    /// A character with its editing: tap to select and open its settings, drag to move it (it can go partly past the
    /// edges, and snaps flush to them), drag the corner handle to resize it.
    @ViewBuilder func editableCharacter(_ img: UIImage, _ c: String) -> some View {
        let key = "char" + c
        let selected = selectedPart == key
        // The handle belongs on the bottom corner away from the anchored side; when that corner is past an edge,
        // it's pulled back onto the widget so it can still be grabbed
        let frame = characterFrame(c)
        let corner = CGPoint(x: c == "A" ? frame.minX + 20 : frame.maxX - 20, y: frame.maxY - 20)
        let handleShift = CGSize(width: min(max(corner.x, 14), size.width - 14) - corner.x, height: min(max(corner.y, 14), size.height - 14) - corner.y)
        Image(uiImage: img).resizable().scaledToFit()
            .frame(width: characterBaseWidth(c) * characterScale(c), alignment: c == "A" ? .bottomTrailing : .bottomLeading)
            .overlay {
                if selected { Rectangle().stroke(Color.accentColor, lineWidth: 1.5).allowsHitTesting(false) }
            }
            // At the bottom, which is on screen even when a tall character's top is cut off
            .overlay(alignment: c == "A" ? .bottomLeading : .bottomTrailing) {
                if selected {
                    Circle().fill(Color.white).overlay(Circle().stroke(Color.accentColor, lineWidth: 2))
                        .frame(width: 20, height: 20)
                        .offset(x: (c == "A" ? 10 : -10) + handleShift.width, y: -10 + handleShift.height)
                        .gesture(drag({ resizing[key] = $0 }, ended: { _ in
                            let p = characterPosition(c)
                            onResizeCharacter?(c, characterScale(c), p.x, p.y)
                            resizing[key] = nil
                        }))
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { selectedPart = key; onSelect?(key) }
            .gesture(drag({ selectedPart = key; moving[key] = $0 }, ended: { _ in
                let p = characterPosition(c)
                onMoveCharacter?(c, p.x, p.y)
                moving[key] = nil
            }))
    }

    @ViewBuilder func charAView() -> some View {
        if let img = imageA {
            let p = characterPosition("A")
            VStack { Spacer(); HStack { Spacer(); editableCharacter(img, "A").offset(x: p.x, y: p.y) } }
        }
    }
    @ViewBuilder func charBView() -> some View {
        if let img = imageB {
            let p = characterPosition("B")
            // Offset rather than padding: past the right or top edge, padding would overflow the layout and shift it
            VStack { Spacer(); HStack { editableCharacter(img, "B").offset(x: p.x, y: -p.y); Spacer() } }
        }
    }

    // MARK: Choice menu

    /// Where the menu is drawn, including a drag under way, and the X/Y that puts it there. The X/Y is where it ended
    /// up, so a drag past an edge doesn't leave an offset that has no effect.
    func menuPlacement(choices: Int) -> (center: CGPoint, offset: CGSize) {
        let anchor = ChoiceMenuLayout.anchor(position: menuPosition, widget: size, characterA: characterFrame("A"), characterB: characterFrame("B"))
        let d = moving["menu"] ?? .zero
        let menu = ChoiceMenuLayout.size(choices: choices, fontSize: menuFontSize, width: menuWidth)
        let center = ChoiceMenuLayout.center(anchor: anchor, offset: CGSize(width: menuX + Double(d.width), height: menuY + Double(d.height)), menu: menu, widget: size)
        return (center, CGSize(width: (center.x - anchor.x).rounded(), height: (center.y - anchor.y).rounded()))
    }

    /// The choice menu as the widget draws it: tap to select it and open its settings, drag to move it.
    @ViewBuilder func choiceMenu() -> some View {
        if let labels = menuLabels, !labels.isEmpty {
            let shown = Array(labels.prefix(5))
            let colors = ChoiceMenuLayout.colors(style: menuColors, customText: menuTextColor.toHex(), customButton: menuButtonColor.toHex(),
                                                 balloonA: activeBalloonA, fontHexA: fontColorA.toHex(), bubbleHexA: bubbleColorA.toHex(),
                                                 balloonB: activeBalloonB, fontHexB: fontColorB.toHex(), bubbleHexB: bubbleColorB.toHex())
            VStack(spacing: ChoiceMenuLayout.buttonSpacing) {
                ForEach(Array(shown.enumerated()), id: \.offset) { _, label in
                    Text(label)
                        .font(.system(size: menuFontSize, weight: .semibold, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundColor(Color(hex: colors.text))
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(Capsule().fill(Color(hex: colors.fill)).opacity(menuOpacity).shadow(color: .black.opacity(0.2), radius: 3, x: 0, y: 1))
                        .overlay(Capsule().stroke(Color.black.opacity(0.15), lineWidth: 1))
                }
            }
            .frame(width: menuWidth)
            .overlay {
                if selectedPart == "menu" { Rectangle().stroke(Color.accentColor, lineWidth: 1.5).padding(-4).allowsHitTesting(false) }
            }
            .contentShape(Rectangle())
            .onTapGesture { selectedPart = "menu"; onSelect?("menu") }
            .gesture(drag({ selectedPart = "menu"; moving["menu"] = $0 }, ended: { _ in
                let p = menuPlacement(choices: shown.count)
                onMoveMenu?(Double(p.offset.width), Double(p.offset.height))
                moving["menu"] = nil
            }))
            .position(menuPlacement(choices: shown.count).center)
        }
    }

    // MARK: Bubbles

    @ViewBuilder func bubblesStack() -> some View { ZStack { if bubbleStackOrder == "A over B" { if showCharB { bubbleBView() }; bubbleAView() } else { bubbleAView(); if showCharB { bubbleBView() } } } }

    /// One character's bubble settings, so both bubbles are drawn by the same code
    struct Bubble {
        var text: String, balloon: String, keepShape: Bool, scale: Double, inset: Double, flip: Bool
        var opacity: Double, fontSize: Double, padding: Double, fontColor: Color, bubbleColor: Color, cornerRadius: Double, showTail: Bool
        var maxWidth: Double, maxHeight: Double, textOffset: CGSize
    }

    func bubble(_ c: String) -> Bubble {
        c == "A"
            ? Bubble(text: textA, balloon: activeBalloonA, keepShape: balloonFixedA, scale: balloonScaleA, inset: balloonInsetA, flip: flipBalloonA,
                     opacity: bubbleOpacityA, fontSize: fontSizeA, padding: bubblePaddingA, fontColor: fontColorA, bubbleColor: bubbleColorA, cornerRadius: cornerRadiusA, showTail: showTailA,
                     maxWidth: bubbleMaxWidthA, maxHeight: bubbleMaxHeightA, textOffset: CGSize(width: textOffsetX_A, height: textOffsetY_A))
            : Bubble(text: textB, balloon: activeBalloonB, keepShape: balloonFixedB, scale: balloonScaleB, inset: balloonInsetB, flip: flipBalloonB,
                     opacity: bubbleOpacityB, fontSize: fontSizeB, padding: bubblePaddingB, fontColor: fontColorB, bubbleColor: bubbleColorB, cornerRadius: cornerRadiusB, showTail: showTailB,
                     maxWidth: bubbleMaxWidthB, maxHeight: bubbleMaxHeightB, textOffset: CGSize(width: textOffsetX_B, height: textOffsetY_B))
    }

    /// Max width, max height and balloon size, including a resize under way
    func resized(_ c: String, _ b: Bubble, image: UIImage?) -> (maxWidth: Double, maxHeight: Double, scale: Double) {
        guard let d = resizing[c] else { return (b.maxWidth, b.maxHeight, b.scale) }
        // B's bubble grows upwards (its handle is at the top), A's downwards
        let dy = Double(c == "A" ? d.height : -d.height)
        // Room to grow without leaving the widget: to the right, and down (A) or up (B)
        var roomX = Double.infinity, roomY = Double.infinity
        if let f = startFrames["bubble" + c] {
            roomX = max(Double(size.width - f.minX), 1)
            roomY = max(Double(c == "A" ? size.height - f.minY : f.maxY), 1)
        }
        // A balloon kept in shape scales with the handle's sideways movement; a drawn or stretched one changes its max size
        if let image = image, b.keepShape {
            let w = Double(image.size.width) * b.scale
            let fits = min(roomX / Double(image.size.width), roomY / Double(image.size.height))
            return (b.maxWidth, b.maxHeight, min(max(b.scale * (w + Double(d.width)) / w, 0.2), min(1.5, fits)))
        }
        return (min(max(b.maxWidth + Double(d.width), 60), min(350, roomX)), min(max(b.maxHeight + dy, 40), min(400, roomY)), b.scale)
    }

    @ViewBuilder func bubbleContent(_ c: String) -> some View {
        let b = bubble(c)
        let image = BalloonManager.shared.getBalloonImage(name: b.balloon, character: c)
        let dims = resized(c, b, image: image)
        if b.keepShape, let img = image {
            // Keep Balloon Shape: the image at its own proportions, text in its text area
            FixedBalloon(image: img, textArea: BalloonManager.shared.textArea(name: b.balloon, character: c), scale: dims.scale, flip: b.flip, opacity: b.opacity) {
                Text(b.text)
                    .font(.system(size: b.fontSize, weight: .regular, design: .rounded))
                    .foregroundColor(b.fontColor)
                    .minimumScaleFactor(0.5)
                    .multilineTextAlignment(.leading)
                    .offset(b.textOffset)
            }
        } else {
            Text(b.text)
                .font(.system(size: b.fontSize, weight: .regular, design: .rounded))
                .offset(b.textOffset)
                .foregroundColor(b.fontColor)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, b.padding)
                .padding(.vertical, b.padding - 2)
                .background(
                    Group {
                        if let img = image {
                            Image(uiImage: img)
                                .resizable(capInsets: EdgeInsets(top: b.inset, leading: b.inset, bottom: b.inset, trailing: b.inset), resizingMode: .stretch)
                                .scaleEffect(x: b.flip ? -1 : 1, y: 1)
                                .opacity(b.opacity)
                        } else {
                            // A's tail is at the bottom right, B's at the bottom left; Flip swaps them
                            let tailRight = (c == "A") != b.flip
                            ZStack(alignment: tailRight ? .bottomTrailing : .bottomLeading) {
                                RoundedRectangle(cornerRadius: b.cornerRadius).fill(b.bubbleColor)
                                if b.showTail {
                                    PreviewTail(alignRight: tailRight).fill(b.bubbleColor).frame(width: 16, height: 14).offset(x: tailRight ? -16 : 16, y: 13)
                                }
                            }
                            .compositingGroup().opacity(b.opacity).shadow(color: .black.opacity(0.15), radius: 4, x: 0, y: 2)
                        }
                    }
                )
                .frame(maxWidth: dims.maxWidth, maxHeight: dims.maxHeight, alignment: .topLeading)
                .truncationMode(.tail)
        }
    }

    /// A bubble with its editing: tap to select and open its settings, drag to move, drag the corner handle to resize.
    /// When selected it's outlined, and a drawn bubble also shows the box it can grow to (its max width/height).
    @ViewBuilder func editableBubble(_ c: String) -> some View {
        let b = bubble(c)
        let selected = selectedPart == "bubble" + c
        let drawn = !(b.keepShape && b.balloon != "None" && BalloonManager.shared.getBalloonImage(name: b.balloon, character: c) != nil)
        let limits = resized(c, b, image: nil)
        bubbleContent(c)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("preview")) } action: { frame in
                frames["bubble" + c] = frame
                let live = moving[c] ?? .zero
                let x = (c == "A" ? bubbleAx : bubbleBx) + Double(live.width), y = (c == "A" ? bubbleAy : bubbleBy) + Double(live.height)
                onBubbleFrame?(c, frame.offsetBy(dx: -x, dy: -y))
            }
            .overlay(alignment: c == "A" ? .topLeading : .bottomLeading) {
                if selected && drawn {
                    Rectangle().stroke(Color.white.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .frame(width: limits.maxWidth, height: limits.maxHeight)
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                if selected { Rectangle().stroke(Color.accentColor, lineWidth: 1.5).allowsHitTesting(false) }
            }
            .overlay(alignment: c == "A" ? .bottomTrailing : .topTrailing) {
                if selected {
                    Circle().fill(Color.white).overlay(Circle().stroke(Color.accentColor, lineWidth: 2))
                        .frame(width: 20, height: 20)
                        .offset(x: 10, y: c == "A" ? 10 : -10)
                        .gesture(drag({
                            if resizing[c] == nil { startFrames["bubble" + c] = frames["bubble" + c] }
                            resizing[c] = $0
                        }, ended: { _ in
                            let r = resized(c, b, image: BalloonManager.shared.getBalloonImage(name: b.balloon, character: c))
                            onResizeBubble?(c, r.maxWidth, r.maxHeight, r.scale)
                            resizing[c] = nil
                        }))
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { selectedPart = "bubble" + c; onSelect?("bubble" + c) }
            .gesture(drag({
                selectedPart = "bubble" + c
                if moving[c] == nil { startFrames["bubble" + c] = frames["bubble" + c] }
                moving[c] = keptInside("bubble" + c, $0)
            }, ended: { d in
                onMoveBubble?(c, keptInside("bubble" + c, d))
                moving[c] = nil
            }))
    }

    /// A drag limited so the bubble (as it was when the drag started) stays inside the widget
    func keptInside(_ key: String, _ t: CGSize) -> CGSize {
        guard let f = startFrames[key] else { return t }
        let dx = min(max(t.width, -f.minX), max(size.width - f.maxX, -f.minX))
        let dy = min(max(t.height, -f.minY), max(size.height - f.maxY, -f.minY))
        return CGSize(width: dx, height: dy)
    }

    @ViewBuilder func bubbleAView() -> some View {
        let live = moving["A"] ?? .zero
        VStack {
            HStack {
                if !textA.isEmpty { editableBubble("A") }
                Spacer()
            }
            Spacer()
        }
        .padding(.top, 25).padding(.leading, 20).padding(.trailing, 20)
        .offset(x: bubbleAx + Double(live.width), y: bubbleAy + Double(live.height))
    }

    @ViewBuilder func bubbleBView() -> some View {
        let live = moving["B"] ?? .zero
        VStack {
            Spacer()
            HStack {
                if !textB.isEmpty { editableBubble("B") }
                Spacer()
            }.padding(.leading, 30).padding(.bottom, 150)
        }
        .offset(x: bubbleBx + Double(live.width), y: bubbleBy + Double(live.height))
    }
}
