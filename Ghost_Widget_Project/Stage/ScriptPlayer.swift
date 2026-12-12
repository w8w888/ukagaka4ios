import Foundation
import Combine

/// Something in a balloon the user can tap
enum StageLink: Equatable {
    /// \q[label,id,…]
    case choice(label: String, id: String, arguments: [String])
    /// \_a[id,…]words\_a
    case anchor(words: String, id: String, arguments: [String])
    /// \j / \![open,browser], or an anchor or choice to a web address
    case url(URL)
}

/// An input box the ghost opened (\![open,inputbox,…]): the stage asks the user for real
struct StageInput: Identifiable, Equatable {
    /// The box's id, as the ghost named it
    let id: String
    /// inputbox, passwordinput, dateinput, timeinput, sliderinput, …
    let kind: String
    /// What the box starts with (the old syntax's third argument, or `--text=`)
    let text: String
    /// Who asked (the speaker when the box opened)
    let character: Int
}

/// Plays scripts on the stage, over time (Stage_Plan.md phase C): text appears at SSP's pace and the script's own
/// waits, into each character's balloon, with surfaces, animations, fonts, balloon changes, choices, anchors, links
/// and input boxes. A new script replaces the one playing, as on a desktop baseware.
@MainActor
final class ScriptPlayer: ObservableObject {
    /// A run of text in a balloon, all in one style; `link` indexes `links`
    struct Piece: Equatable {
        var text: String
        var style: FontStyle
        var link: Int?
        /// A shorter (or taller) line break (\n[half], \n[percent]), in percent
        var gap: Int?
        /// A picture in the text (\_b[file,inline]): the ghost's file
        var image: String?
    }

    /// A picture at a spot in the balloon (\_b[file,x,y]), in the balloon's pixels
    struct BalloonImage: Equatable {
        var file: String
        var x: Double
        var y: Double
    }

    struct Balloon: Equatable {
        var pieces: [Piece] = []
        var images: [BalloonImage] = []
        /// \b[n]
        var balloonID = 0
        /// \b[-1]
        var hidden = false
        var isEmpty: Bool { images.isEmpty && pieces.allSatisfy { $0.image == nil && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
    }

    /// Where a script put a character's balloon (\![set,balloonoffset], \![set,balloonalign]); kept until the ghost
    /// leaves, as in SSP
    struct BalloonPlacement: Equatable {
        /// In the shell's pixels; nil keeps the shell's own, `relative` adds to it
        var x: Double?
        var y: Double?
        var relativeX = false
        var relativeY = false
        /// left, right, center, top, bottom; nil (or none) for the usual side
        var align: String?

        /// The offset to use, given the shell's own
        func offset(shell: CGPoint) -> CGPoint {
            CGPoint(x: x.map { relativeX ? shell.x + $0 : $0 } ?? shell.x, y: y.map { relativeY ? shell.y + $0 : $0 } ?? shell.y)
        }
    }

    @Published private(set) var balloons: [Int: Balloon] = [:]
    @Published private(set) var placements: [Int: BalloonPlacement] = [:]
    @Published private(set) var links: [StageLink] = []
    @Published private(set) var waitingForClick = false
    @Published private(set) var input: StageInput?
    @Published private(set) var isPlaying = false

    /// Time per character printed (SSP's default talk speed)
    var characterDelay: TimeInterval = 0.05
    /// How long balloons stay after a script with no choices ends
    var balloonTimeout: TimeInterval = 15

    /// The characters the script moves (surfaces, animations, talking mouths)
    var characters: [Int: StageCharacter] = [:]
    var onTimer: (_ delay: Double, _ repeats: Int, _ event: String, _ references: [String]) -> Void = { _, _, _, _ in }
    var onChangeShell: (String) -> Void = { _ in }
    /// \![execute,http-…]: the command and its arguments
    var onExecute: (String, [String]) -> Void = { _, _ in }
    /// \![raiseother] / \![notifyother]: (ghost, event, references, notify only)
    var onRaiseOther: (String, String, [String], Bool) -> Void = { _, _, _, _ in }
    var onChangeGhost: (String, Bool) -> Void = { _, _ in }
    /// A character's surface changed (\s): the ghost gets OnSurfaceChange
    var onSurfaceChange: (_ character: Int, _ surface: Int) -> Void = { _, _ in }
    /// \_v, \8, \![sound,…]
    var onSound: (_ command: String, _ file: String) -> Void = { _, _ in }
    /// \p[n] for a character past the main two: the stage brings it out (with the surface asked for, if any yet)
    var onCharacter: (_ index: Int) -> Void = { _ in }
    /// Balloons left after a script went away on their own (OnBalloonTimeout), or were tapped away (OnBalloonClose)
    var onBalloonTimeout: () -> Void = {}
    var onBalloonClose: () -> Void = {}
    /// Choices nobody picked within the script's \![set,choicetimeout] (OnChoiceTimeout)
    var onChoiceTimeout: () -> Void = {}
    /// \![bind,…]: the speaker changes clothes (character, category, part, value)
    var onBind: (Int, String, String, String?) -> Void = { _, _, _, _ in }
    /// \![set,otherghosttalk,…]: whether the ghost hears other ghosts talk from now on
    var onHearOthers: (String) -> Void = { _ in }
    /// Puts what the ghost says into the language applied (StageTranslation), piece by piece; nil leaves it as written
    var translate: ((String) -> String)?
    /// The script finished playing (or was replaced); whether it left choices up
    var onFinished: (_ leftChoices: Bool) -> Void = { _ in }
    /// The script ended with the ghost closing (\-), once it has played
    var onQuit: () -> Void = {}

    private var task: Task<Void, Never>?
    private var click: CheckedContinuation<Void, Never>?
    private var hide: Task<Void, Never>?

    // MARK: Playing

    /// Plays `script`, replacing whatever is playing
    func play(_ script: String) {
        stop()
        let tokens = ScriptToken.tokens(script)
        isPlaying = true
        task = Task { [weak self] in
            await self?.run(tokens)
        }
    }

    /// Stops the script playing, leaving the balloons as they are
    func stop() {
        task?.cancel(); task = nil
        hide?.cancel(); hide = nil
        resumeClick()
        input = nil
        isPlaying = false
    }

    /// Clears the balloons and the links in them
    func clearBalloons() {
        balloons = [:]
        links = []
    }

    /// A tap on the stage: carries on past \x, or dismisses balloons left after a script
    func tap() {
        if waitingForClick { resumeClick() } else if !isPlaying, !balloons.isEmpty,
                  !links.contains(where: { if case .choice = $0 { return true } else { return false } }) {
            hide?.cancel(); hide = nil
            clearBalloons()
            onBalloonClose()
        }
    }

    /// The input box was answered or closed; the stage passes the answer to the ghost
    func inputDone() { input = nil }

    private func resumeClick() {
        waitingForClick = false
        click?.resume(); click = nil
    }

    private func run(_ tokens: [ScriptToken]) async {
        let started = Date()
        var speaker = 0
        // Who printed text last: a character who speaks again after the other starts a new line in their balloon
        var lastTextSpeaker: Int?
        var quick = false
        var quits = false
        // This script's own timeouts (\![set,…]), in seconds; 0 for none
        var choiceTimeout: Double = 0
        var balloonTimeout = self.balloonTimeout
        // How far down each balloon's text cursor is, in balloon pixels, for \_l
        var cursorY = [Int: Double]()
        var styles = [Int: FontStyle]()
        // The anchor being read: its link index and the words so far
        var anchor: (start: Int, id: String, arguments: [String], words: String)?
        if tokens.first != .appendMode { clearBalloons() }

        func append(_ piece: Piece) {
            var balloon = balloons[speaker] ?? Balloon()
            if piece.gap == nil, piece.image == nil, let last = balloon.pieces.last, last.gap == nil, last.image == nil,
               last.style == piece.style, last.link == piece.link {
                balloon.pieces[balloon.pieces.count - 1].text += piece.text
            } else {
                balloon.pieces.append(piece)
            }
            balloons[speaker] = balloon
        }
        func pause(_ seconds: Double) async {
            guard seconds > 0, !quick else { return }
            try? await Task.sleep(for: .seconds(seconds))
        }

        for token in tokens {
            if Task.isCancelled { return }
            switch token {
            case .text(let original):
                let text = translate?(original) ?? original
                let style = styles[speaker] ?? FontStyle()
                if let last = lastTextSpeaker, last != speaker, let balloon = balloons[speaker], !balloon.isEmpty,
                   balloon.pieces.last?.gap == nil, !(balloon.pieces.last?.text.hasSuffix("\n") ?? true) {
                    append(Piece(text: "\n", style: style, link: nil))
                }
                if !text.trimmingCharacters(in: .whitespaces).isEmpty { lastTextSpeaker = speaker }
                for character in text {
                    if Task.isCancelled { return }
                    append(Piece(text: String(character), style: style, link: anchor.map { $0.start }))
                    anchor?.words.append(character)
                    if !character.isWhitespace { characters[speaker]?.player.talk(characters: 1, now: Date()) }
                    await pause(characterDelay)
                }
            case .speaker(let n):
                speaker = n
                if n >= 2, characters[n] == nil { onCharacter(n) }
            case .surface(let id):
                if id >= 0, let character = characters[speaker] {
                    character.setSurface(id)
                    onSurfaceChange(speaker, character.player.surface)
                }
            case .startAnimation(let id):
                characters[speaker]?.player.start(id, now: Date())
            case .animation(let args):
                animate(args, speaker: speaker)
            case .wait(let seconds):
                await pause(seconds)
            case .waitSinceStart(let seconds):
                await pause(seconds - Date().timeIntervalSince(started))
            case .quick(let on):
                quick = on ?? !quick
            case .newline(let percent):
                append(Piece(text: "\n", style: styles[speaker] ?? FontStyle(), link: nil, gap: percent))
                cursorY[speaker, default: 0] += 16 * Double(percent ?? 100) / 100
            case .clear:
                balloons[speaker]?.pieces = []
                balloons[speaker]?.images = []
            case .clearAll:
                clearBalloons()
            case .waitForClick:
                waitingForClick = true
                await withCheckedContinuation { click = $0 }
            case .choice(let original, let id, let arguments):
                let label = translate?(original) ?? original
                let link: StageLink = id.hasPrefix("http://") || id.hasPrefix("https://")
                    ? .url(URL(string: id) ?? URL(string: "about:blank")!) : .choice(label: label, id: id, arguments: arguments)
                links.append(link)
                append(Piece(text: label, style: styles[speaker] ?? FontStyle(), link: links.count - 1))
            case .anchorStart(let id, let arguments):
                links.append(.anchor(words: "", id: id, arguments: arguments))
                anchor = (links.count - 1, id, arguments, "")
            case .anchorEnd:
                if let a = anchor {
                    links[a.start] = a.id.hasPrefix("http://") || a.id.hasPrefix("https://")
                        ? .url(URL(string: a.id) ?? URL(string: "about:blank")!) : .anchor(words: a.words, id: a.id, arguments: a.arguments)
                }
                anchor = nil
            case .font(let args):
                var style = styles[speaker] ?? FontStyle()
                style.apply(args)
                styles[speaker] = style
            case .balloon(let id):
                var balloon = balloons[speaker] ?? Balloon()
                if id < 0 { balloon.hidden = true } else { balloon.hidden = false; balloon.balloonID = id }
                balloons[speaker] = balloon
            case .link(let url):
                links.append(.url(url))
                append(Piece(text: "🔗 " + (url.host ?? url.absoluteString), style: styles[speaker] ?? FontStyle(), link: links.count - 1))
            case .input(let kind, let id, let arguments):
                input = StageInput(id: id, kind: kind, text: Self.initialText(arguments), character: speaker)
            case .timerRaise(let delay, let repeats, let event, let references):
                onTimer(delay, repeats, event, references)
            case .changeShell(let name):
                onChangeShell(name)
            case .execute(let command, let arguments):
                onExecute(command, arguments)
            case .raiseOther(let ghost, let event, let references, let notify):
                onRaiseOther(ghost, event, references, notify)
            case .changeGhost(let name, let call):
                onChangeGhost(name, call)
            case .appendMode:
                break
            case .image(let file, let inline, let x, let y):
                if inline {
                    append(Piece(text: "", style: styles[speaker] ?? FontStyle(), link: anchor.map { $0.start }, image: file))
                } else {
                    var balloon = balloons[speaker] ?? Balloon()
                    balloon.images.append(BalloonImage(file: file, x: x, y: y))
                    balloons[speaker] = balloon
                }
            case .bind(let category, let part, let value):
                onBind(speaker, category, part, value)
            case .option("otherghosttalk", let value):
                onHearOthers(value)
            case .option("balloonalign", let value):
                let align = value.lowercased()
                placements[speaker, default: BalloonPlacement()].align = align == "none" ? nil : align
            case .balloonOffset(let x, let y):
                var placement = placements[speaker] ?? BalloonPlacement()
                func read(_ text: String) -> (Double?, Bool) {
                    let t = text.trimmingCharacters(in: .whitespaces)
                    return t.hasPrefix("@") ? (Double(t.dropFirst()), true) : (Double(t), false)
                }
                (placement.x, placement.relativeX) = read(x)
                (placement.y, placement.relativeY) = read(y)
                placements[speaker] = placement
            case .option(let name, let value):
                let seconds = max(Double(value) ?? 0, 0) / 1000
                if name == "choicetimeout" { choiceTimeout = seconds } else { balloonTimeout = seconds > 0 ? seconds : 24 * 3600 }
            case .cursor(let x, let y):
                // An approximation of SSP's pixel cursor: moving down starts new lines, moving across adds spaces
                let lineHeight = 16.0
                let current = cursorY[speaker] ?? 0
                if let target = Self.cursorValue(y, from: current), target > current + 1 {
                    for _ in 0..<min(Int(((target - current) / lineHeight).rounded(.up)), 6) {
                        append(Piece(text: "\n", style: styles[speaker] ?? FontStyle(), link: nil))
                    }
                    cursorY[speaker] = target
                }
                if let across = Self.cursorValue(x, from: 0), across > 0 {
                    append(Piece(text: String(repeating: " ", count: min(Int(across / 7), 40)), style: styles[speaker] ?? FontStyle(), link: nil))
                }
            case .sound(let command, let file):
                onSound(command, file)
            case .end:
                break
            case .quit:
                quits = true
            }
        }
        if Task.isCancelled { return }
        for character in characters.values { character.player.scriptEnded(now: Date()) }
        isPlaying = false
        let leftChoices = links.contains { if case .choice = $0 { return true } else { return false } } || input != nil
        onFinished(leftChoices)
        if quits {
            // Long enough to read the goodbye
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { onQuit() }
            return
        }
        // Balloons with nothing to answer go away after a while, as on a desktop; choices only when the script set a
        // timeout for them
        if !leftChoices {
            hide = Task { [weak self] in
                try? await Task.sleep(for: .seconds(balloonTimeout))
                guard !Task.isCancelled, let self, !balloons.isEmpty else { return }
                clearBalloons()
                onBalloonTimeout()
            }
        } else if choiceTimeout > 0 {
            hide = Task { [weak self] in
                try? await Task.sleep(for: .seconds(choiceTimeout))
                guard !Task.isCancelled, let self else { return }
                clearBalloons()
                onChoiceTimeout()
            }
        }
    }

    /// \![anim,start,n] / stop,n / clear,n / clear (all)
    private func animate(_ args: [String], speaker: Int) {
        guard let player = characters[speaker]?.player, let what = args.first?.lowercased() else { return }
        let id = args.count > 1 ? Int(args[1]) : nil
        switch what {
        case "start": if let id { player.start(id, now: Date()) }
        case "stop", "clear": if let id { player.stop(id) } else { player.stopAll() }
        default: break
        }
    }

    /// A \_l coordinate: absolute pixels, or relative to `current` with @; nil when empty or unreadable
    nonisolated static func cursorValue(_ text: String, from current: Double) -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("@") { return Double(t.dropFirst()).map { current + $0 } }
        return Double(t)
    }

    /// The text an input box starts with: its third argument (after the time), or `--text=…`
    nonisolated static func initialText(_ arguments: [String]) -> String {
        if let option = arguments.first(where: { $0.hasPrefix("--text=") }) { return String(option.dropFirst("--text=".count)) }
        return arguments.count > 1 && !arguments[1].hasPrefix("--") ? arguments[1] : ""
    }
}
