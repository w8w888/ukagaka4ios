import SwiftUI
import PhotosUI
import Combine
import UIKit
import Translation
import WidgetKit

/// A ghost running live in the app (Stage_Plan.md): its characters animated by their shell's SERIKO, its scripts
/// played by `ScriptPlayer`, and what it says coming from its `brain` (its engine, or its imported lines).
@MainActor
final class StageModel: ObservableObject {
    let ghost: String
    let shell: String
    @Published private(set) var characters: [StageCharacter]
    private let assets: StageAssets
    private let sound: StageSound
    /// Surfaces the shell has images for, for trying them out
    let surfaces: [Int]
    let player = ScriptPlayer()
    /// Each character's balloon (StageBalloonStyle), again when the stage's balloon for the ghost changes
    @Published private(set) var styles: [Int: StageBalloonStyle]
    var brain: StageBrain?
    /// A translated ghost's words in English, when that's applied
    let translation: StageTranslation?
    /// Opens a web page (the view's openURL)
    var openURL: (URL) -> Void = { _ in }
    /// \![change,ghost,name] (false) / \![call,ghost,name] (true): another ghost takes this one's place, or joins it
    var onChangeGhost: (String, Bool) -> Void = { _, _ in }
    /// The ghost closed itself (\-, after its goodbye)
    var onQuit: () -> Void = {}
    /// It has greeted, coming on (its greeting, "" when it said nothing): the stage tells the others (OnOtherGhostBooted)
    var onBooted: (String) -> Void = { _ in }
    /// The ghost changed its shell (\![change,shell] or its menu): the stage reloads it in the new one
    var onShellChanged: (String) -> Void = { _ in }
    /// \![raiseother] / \![notifyother]: (ghost, event, references, notify only)
    var onRaiseOther: (String, String, [String], Bool) -> Void = { _, _, _, _ in }
    /// The character whose menu is open (two fingers, or the Ghosts menu), if any
    @Published var menuFor: StageMenuRequest?
    /// Takes the ghost off the stage (its menu offers it when there are others out)
    var onRemove: (() -> Void)?
    /// Its page in the Ghost Library (the menu's About This Ghost…)
    var onAbout: (() -> Void)?

    private var ticker: Task<Void, Never>?
    private var battery = StageBattery()
    private var timers: [Task<Void, Never>] = []
    private var forwarding: AnyCancellable?
    /// Extra balloons (bln.dll) showing, and the ghost's bln.txt once read
    @Published private(set) var extraBalloons: [StageBln.Shown] = []
    private var blnDefinitions: (definitions: [String: StageBln.Definition], folder: URL)??
    private var blnObserver: NSObjectProtocol?

    init?(ghost: String, defaults: UserDefaults? = GhostFactory.sharedDefaults, groupURL: URL? = GhostFactory.containerURL) {
        let shell = StageAssets.shell(for: ghost, defaults: defaults)
        guard let assets = StageAssets(ghost: ghost, shell: shell, groupURL: groupURL)
                ?? StageAssets(ghost: ghost, shell: "master", groupURL: groupURL) else { return nil }
        self.ghost = GhostFactory.normalize(ghost)
        self.shell = assets.shell
        self.assets = assets
        sound = StageSound(ghost: ghost)
        let now = Date()
        let made = [StageCharacter(index: 0, assets: assets, now: now), StageCharacter(index: 1, assets: assets, now: now)]
            .filter { $0.index == 0 || $0.exists }
        characters = made
        let files = (try? FileManager.default.contentsOfDirectory(atPath: assets.directory.path)) ?? []
        surfaces = files.compactMap { name -> Int? in
            guard name.hasPrefix("surface"), name.hasSuffix(".png") else { return nil }
            return Int(name.dropFirst("surface".count).dropLast(".png".count))
        }.sorted()
        styles = [0: StageBalloonStyle(ghost: ghost, character: 0, defaults: defaults),
                  1: StageBalloonStyle(ghost: ghost, character: 1, defaults: defaults)]
        // An English edition speaks English itself
        translation = GhostEngineSession.hasEnglishEdition(ghost, groupURL: groupURL) ? nil : StageTranslation(ghost: ghost, groupURL: groupURL)
        let size = defaults?.double(forKey: Self.sizeKey(ghost)) ?? 0
        stageSize = size > 0 ? min(max(size, Self.sizeRange.lowerBound), Self.sizeRange.upperBound) : 1
        dressUp = ShellDressUp.load(shellDir: assets.directory)
        if let saved = defaults?.dictionary(forKey: Self.dressUpKey(ghost, assets.shell)) as? [String: [Int]] {
            worn = Dictionary(uniqueKeysWithValues: saved.compactMap { key, ids in Int(key).map { ($0, Set(ids)) } })
        } else {
            worn = Dictionary(uniqueKeysWithValues: Set(dressUp.parts.map(\.character)).map { ($0, dressUp.defaults(character: $0)) })
        }
        for character in made { character.player.worn = worn[character.index] ?? [] }
        for (key, value) in defaults?.dictionary(forKey: Self.placesKey(ghost)) as? [String: [Double]] ?? [:] {
            if let index = Int(key), value.count == 2 { places[index] = CGSize(width: value[0], height: value[1]) }
        }
        player.characters = Dictionary(uniqueKeysWithValues: made.map { ($0.index, $0) })
        if let translation { player.translate = { translation.english($0) } }
        // The view watches the model; pass the player's changes on
        forwarding = player.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
        player.onTimer = { [weak self] delay, repeats, event, references in self?.schedule(delay, repeats, event, references) }
        player.onChangeShell = { [weak self] name in self?.changeShell(name) }
        player.onChangeGhost = { [weak self] name, call in self?.onChangeGhost(name, call) }
        player.onQuit = { [weak self] in self?.onQuit() }
        player.onRaiseOther = { [weak self] ghost, event, references, notify in self?.onRaiseOther(ghost, event, references, notify) }
        player.onExecute = { [weak self] command, arguments in self?.execute(command, arguments) }
        // bln.dll, called by this ghost's engine
        let folder = GhostEngineSession.folder(for: ghost)?.standardizedFileURL.path
        blnObserver = NotificationCenter.default.addObserver(forName: StageBln.notification, object: nil, queue: .main) { [weak self] note in
            guard let master = note.userInfo?["ghost"] as? URL, master.standardizedFileURL.path == folder,
                  let arguments = note.userInfo?["arguments"] as? [String] else { return }
            MainActor.assumeIsolated { self?.bln(arguments) }
        }
        player.onCharacter = { [weak self] n in self?.bringOut(n) }
        player.onSound = { [weak self] command, file in self?.sound.handle(command, file) }
        player.onSurfaceChange = { [weak self] _, _ in
            guard let self else { return }
            let surfaces = [0, 1].map { self.character($0).map { String($0.player.surface) } ?? "-1" }
            Task { await self.brain?.notify("OnSurfaceChange", references: surfaces) }
        }
        player.onBalloonTimeout = { [weak self] in self?.raise("OnBalloonTimeout") }
        player.onBalloonClose = { [weak self] in self?.raise("OnBalloonClose") }
        player.onChoiceTimeout = { [weak self] in self?.raise("OnChoiceTimeout") }
        player.onHearOthers = { [weak self] value in self?.brain?.setHearsOtherGhosts(value) }
        player.onBind = { [weak self] character, category, part, value in self?.bind(character: character, category: category, part: part, value: value) }
    }

    func character(_ index: Int) -> StageCharacter? { characters.first { $0.index == index } }

    /// Where character `index`'s balloon goes: the offset from its shell's top corner (shell pixels; the surface's own,
    /// else the shell's, or what a script set) and its side ("left" of the main character, "right" of the others,
    /// unless a script set one)
    func balloonPlacement(_ index: Int) -> (offset: CGPoint, align: String) {
        let placement = player.placements[index] ?? ScriptPlayer.BalloonPlacement()
        let shell = character(index).map { $0.assets.balloonOffset(character: index, surface: $0.player.surface) } ?? .zero
        return (placement.offset(shell: shell), placement.align ?? (index == 0 ? "left" : "right"))
    }

    /// A character past the main two (\p[2] and up) comes on stage
    private func bringOut(_ n: Int) {
        guard character(n) == nil else { return }
        let added = StageCharacter(index: n, assets: assets)
        added.player.worn = worn[n] ?? []
        characters.append(added)
        player.characters[n] = added
    }

    /// An event the stage raises itself (timeouts, balloons closed): whatever the ghost says to it plays, if anything
    private func raise(_ event: String, _ references: [String] = []) {
        Task { [weak self] in
            guard let self, let script = await brain?.event(event, references: references), Self.shows(script) else { return }
            play(script)
        }
    }

    /// The characters shown now
    var shownCharacters: [StageCharacter] { characters.filter { $0.index < 2 || $0.player.surface >= 0 } }

    /// Points per shell pixel, the same for both characters so they keep their proportions: what fits them side by side
    /// (their visible parts), times the size the user picked for this ghost on the stage, kept so each still fits
    func scale(in size: CGSize) -> CGFloat {
        let shown = shownCharacters
        let side = shown.map(\.visibleWidth).reduce(0, +)
        let tallest = Double(shown.map(\.size.height).max() ?? 1)
        let fit = min(size.width * 0.96 / max(side, 1), size.height * 0.52 / max(tallest, 1), 1.6)
        let most = min(size.width / max(shown.map(\.visibleWidth).max() ?? 1, 1), size.height * 0.8 / max(tallest, 1))
        return min(fit * stageSize, max(most, fit))
    }

    /// How big the ghost is on the stage, from 0.5 to 2 times what fits (its menu's slider). The stage's own: the
    /// widget's character sizes are its layout's.
    @Published var stageSize: Double {
        didSet { GhostFactory.sharedDefaults?.set(stageSize, forKey: Self.sizeKey(ghost)) }
    }
    static func sizeKey(_ ghost: String) -> String { "stageSize.\(GhostFactory.normalize(ghost))" }

    /// The shell's dress-up (MAYUNA), and the parts each character wears, kept per ghost and shell. The widget shows
    /// the shell's defaults (drawn in at import).
    let dressUp: ShellDressUp
    @Published private(set) var worn: [Int: Set<Int>] = [:]
    static func dressUpKey(_ ghost: String, _ shell: String) -> String { "stageDressUp.\(GhostFactory.normalize(ghost)).\(shell)" }

    /// Puts a part on, or takes it off (its category's rules followed)
    func wear(_ part: ShellDressUp.Part, _ on: Bool) {
        worn[part.character] = dressUp.wearing(part, on, in: worn[part.character] ?? [])
        dressChanged()
    }

    /// \![bind,category,part,value]: a script dresses a character (value 1 or 0, else it switches)
    func bind(character: Int, category: String, part name: String, value: String?) {
        let candidates = dressUp.parts(character: character).filter { $0.category == category }
        if name.isEmpty {
            // No part named: the category comes off
            for part in candidates { worn[character]?.remove(part.id) }
            dressChanged()
            return
        }
        guard let part = candidates.first(where: { $0.name == name }) else { return }
        let on = value.map { $0 == "1" || $0.lowercased() == "true" } ?? !(worn[character] ?? []).contains(part.id)
        wear(part, on)
    }

    private func dressChanged() {
        for character in characters { character.player.worn = worn[character.index] ?? [] }
        let saved = Dictionary(uniqueKeysWithValues: worn.map { (String($0.key), Array($0.value).sorted()) })
        GhostFactory.sharedDefaults?.set(saved, forKey: Self.dressUpKey(ghost, shell))
    }

    /// Where the user moved each character (press, hold and drag), in the shell's pixels from its usual place, so it
    /// keeps its spot at any size. Kept per ghost.
    @Published private(set) var places: [Int: CGSize] = [:]
    static func placesKey(_ ghost: String) -> String { "stagePlaces.\(GhostFactory.normalize(ghost))" }
    /// When a character was last moved: the drag that moved it isn't also a stroke
    private(set) var lastMove = Date.distantPast

    func move(_ character: Int, by pixels: CGSize, within bounds: CGSize) {
        var place = (places[character] ?? .zero)
        place.width = min(max(place.width + pixels.width, -bounds.width), bounds.width)
        // Not below the floor, not above the top of the stage
        place.height = min(max(place.height + pixels.height, -bounds.height), 0)
        places[character] = place
        lastMove = Date()
        savePlaces()
    }

    /// Every character back where it stands at first
    func putBack() {
        places = [:]
        savePlaces()
    }

    private func savePlaces() {
        let saved = Dictionary(uniqueKeysWithValues: places.map { (String($0.key), [Double($0.value.width), Double($0.value.height)]) })
        GhostFactory.sharedDefaults?.set(saved, forKey: Self.placesKey(ghost))
    }
    static let sizeRange: ClosedRange<Double> = 0.5...2

    // MARK: Running

    /// The ghost greets you (unless `greet` is off: back from a moment away), then its clock starts. `instead`: the event
    /// it comes on with, when it's switched to, called or takes a deleted ghost's place (StageBoot).
    func start(greet: Bool = true, instead: StageBoot? = nil) {
        guard ticker == nil else { return }
        // App Settings > Time of Day: without greetings a ghost comes on quietly, but its introduction still plays once
        let greets = greet && (TimeOfDay.greets() || !(GhostFactory.sharedDefaults?.bool(forKey: "firstBootPlayed.\(ghost)") ?? false))
        ticker = Task { [weak self] in
            if greets || instead != nil {
                let greeting = await self?.brain?.boot(instead: instead)
                self?.play(greeting)
                self?.onBooted(greeting ?? "")
            } else {
                await self?.brain?.resume()
            }
            var seconds = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                // Quiet hours: no random talk or time signal (taps and the rest still answer)
                let canTalk = !player.isPlaying && !isPreparing && player.input == nil && !player.waitingForClick && !TimeOfDay.isQuiet(Date())
                seconds += 1
                restoreSurfaces(idle: canTalk && player.balloons.isEmpty)
                // The battery, every half minute: the ghost hears when it runs low (SSP's OnBatteryLow / Critical)
                if seconds % 30 == 0, canTalk, let event = battery.check(), let script = await brain?.event(event.id, references: event.references),
                   Self.shows(script) {
                    play(script)
                    continue
                }
                if let script = await brain?.tick(canTalk: canTalk, now: Date()) { play(script) }
            }
        }
    }

    /// Seconds with nothing playing and no balloon up, toward OnSurfaceRestore
    private var idleSeconds = 0
    /// How long a ghost is left in an expression before it goes back to its usual one (SSP's surface restore)
    static let surfaceLife = 20

    /// After `surfaceLife` idle seconds, as SSP does: OnSurfaceRestore (Reference0 and 1 the main character's and the
    /// partner's surfaces). A ghost that answers sets its own expressions; otherwise each character goes back to its
    /// usual surface. Once per spell of idleness.
    private func restoreSurfaces(idle: Bool) {
        guard idle else { idleSeconds = 0; return }
        idleSeconds += 1
        guard idleSeconds == Self.surfaceLife else { return }
        let changed = characters.filter { $0.defaultSurface >= 0 && $0.player.surface != $0.defaultSurface }
        guard !changed.isEmpty else { return }
        let references = [character(0)?.player.surface ?? 0, character(1)?.player.surface ?? 10].map(String.init)
        Task { [weak self] in
            guard let self else { return }
            if let script = await brain?.event("OnSurfaceRestore", references: references), !script.isEmpty {
                play(script, passOn: false)
            } else {
                for character in changed { character.setSurface(character.defaultSurface) }
            }
        }
    }

    /// Waits until the script playing has finished (at most `limit` seconds), then `reading` seconds more, so what it
    /// said can be read before something else happens (another ghost arriving, a shell change, a farewell)
    func finishedPlaying(limit: Double = 20, reading: Double = 1.5) async {
        let start = Date()
        try? await Task.sleep(for: .milliseconds(200))
        while player.isPlaying || isPreparing, Date().timeIntervalSince(start) < limit {
            try? await Task.sleep(for: .milliseconds(200))
        }
        if reading > 0 { try? await Task.sleep(for: .seconds(reading)) }
    }

    /// Plays the ghost's answer to `event` and waits for it to be read: whether it answered. For an event that comes
    /// before something it's about (OnGhostChanging, OnShellChanging, OnVanishSelected): the answer.
    func answerAndWait(_ event: String, references: [String]) async -> String? {
        guard let script = await brain?.event(event, references: references), Self.shows(script) else { return nil }
        play(script)
        await finishedPlaying()
        return script
    }

    /// Stops the clock, the timers and the script, and lets the ghost close (it saves). Returns its goodbye when
    /// `showGoodbye`.
    func stop(showGoodbye: Bool) async -> String? {
        ticker?.cancel(); ticker = nil
        timers.forEach { $0.cancel() }; timers = []
        player.stop()
        sound.stop()
        extraBalloons = []
        if let blnObserver { NotificationCenter.default.removeObserver(blnObserver) }
        // A stuck engine can't hold up the app: after a few seconds the stage lets go of it
        guard let brain else { return nil }
        guard let goodbye = await Self.within(Self.closeLimit, { await brain.close(showGoodbye: showGoodbye) }) else {
            brain.abandon()
            return nil
        }
        return showGoodbye ? goodbye : nil
    }

    /// How long a ghost gets to close
    static let closeLimit: Double = 3

    /// What `work` gives, or nil when it takes longer than `seconds` (it carries on, but nothing waits for it)
    static func within<T>(_ seconds: Double, _ work: @escaping () async -> T) async -> T? {
        let once = StageOnce()
        return await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
            Task { @MainActor in
                let result = await work()
                if !once.done { once.done = true; continuation.resume(returning: result) }
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(seconds))
                if !once.done { once.done = true; continuation.resume(returning: nil) }
            }
        }
    }

    /// The ghost said something: the stage tells the other ghosts out (OnOtherGhostTalk), with what it is to them
    var onSpoke: (_ script: String, _ speaker: StageSpeaker) -> Void = { _, _ in }

    /// Another ghost on the stage said `script`: a ghost that wants to hear it (SSP's `otherghosttalk`, from its
    /// resource or its own \![set,otherghosttalk]) may answer, when it isn't talking itself. Its answer isn't passed on
    /// in turn, so two ghosts can't keep each other going.
    func heard(_ script: String, from speaker: StageSpeaker) {
        Task { [weak self] in
            guard let self, await brain?.hearsOtherGhosts() == true else { return }
            let answer = await brain?.event("OnOtherGhostTalk", references: speaker.references(script: script))
            if let answer, Self.shows(answer), !player.isPlaying { play(answer, passOn: false) }
        }
    }

    /// Tells the other ghosts what this one said, once it's known which event it answered
    private func passOn(_ script: String) {
        Task { [weak self] in
            guard let self else { return }
            let speaker = await brain?.speaker() ?? StageSpeaker(ghost: ghost, sakura: ghost)
            onSpoke(script, speaker)
        }
    }

    /// Counts scripts handed to `play`: one that waited for its translation isn't played over a newer one
    private var playCount = 0
    /// Set while a script waits for its translation (the ghost isn't free to start talking)
    private(set) var isPreparing = false

    /// Plays a script (a translated ghost's, once its new words are translated), and logs what it says (the
    /// Conversation Log, marked as the stage's)
    func play(_ script: String?, passOn: Bool = true) {
        guard let script else { return }
        playCount += 1
        if let translation, translation.isServing {
            let texts = ScriptToken.tokens(script).compactMap { token -> String? in
                switch token {
                case .text(let text): return text
                case .choice(let label, _, _): return label
                default: return nil
                }
            }
            if !translation.missing(texts).isEmpty {
                let count = playCount
                isPreparing = true
                Task { [weak self] in
                    await translation.prepare(texts)
                    guard let self, count == playCount else { return }
                    isPreparing = false
                    show(script, passOn: passOn)
                }
                return
            }
        }
        isPreparing = false
        show(script, passOn: passOn)
    }

    private func show(_ script: String, passOn: Bool) {
        player.play(script)
        if passOn { self.passOn(script) }
        let line = SakuraScript.conversation(SakuraScript.prepareEngineScript(script), keepChoiceArguments: true)
        let now = Date()
        // The widget holds the ghost's place while the stage has it: it shows what's said here (beside the app, on iPad)
        if brain is EngineBrain, !SakuraScript.visibleText(line.charA_text + line.charB_text).isEmpty {
            GhostEngineSession.setStageLine(line, ghost: ghost, at: now)
            WidgetCenter.shared.reloadAllTimelines()
        }
        ConversationLog.append(line.orderedTurns.compactMap { turn in
            let text = FontStyle.plain(SakuraScript.balloon(in: turn.text).text)
                .replacingOccurrences(of: "\\[(?:SURF|SET|CALC|WAIT):[^\\]]*\\]|\\[PAGE\\]", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return LoggedLine(date: now, ghost: ghost, speaker: max(turn.character, 0),
                              text: translation?.english(text) ?? text, source: "stage")
        })
    }

    func tapped(character: Int, part: String) {
        Task { [weak self] in self?.play(await self?.brain?.tap(character: character, part: part)) }
    }

    /// Two fingers on a character, a right click: the ghost's own answer, else the stage's menu for it
    func rightClicked(character: Int, part: String) {
        Task { [weak self] in
            guard let self else { return }
            if let script = await brain?.rightClick(character: character, part: part), Self.shows(script) { play(script) }
            else { menuFor = StageMenuRequest(character: character) }
        }
    }

    /// Opens the stage's menu for the ghost (from the Ghosts menu)
    func openMenu() { menuFor = StageMenuRequest(character: 0) }

    func communicate(_ text: String) {
        Task { [weak self] in self?.play(await self?.brain?.communicate(text)) }
    }

    /// Whether a script shows anything (text or choices)
    static func shows(_ script: String) -> Bool {
        let line = SakuraScript.conversation(SakuraScript.prepareEngineScript(script), keepChoiceArguments: true)
        return !SakuraScript.visibleText(line.charA_text + line.charB_text).isEmpty || line.choices != nil
    }

    /// An event from outside the ghost (another ghost's \![raiseother], SSTP): what it says plays. Whether it answered.
    @discardableResult
    func receive(_ event: String, references: [String]) async -> Bool {
        guard let script = await brain?.event(event, references: references), Self.shows(script) else { return false }
        play(script)
        return true
    }

    /// bln.dll: `ID text` shows that extra balloon (one of an ID at a time), `clear` takes them all away
    func bln(_ arguments: [String]) {
        guard let first = arguments.first else { return }
        if first.lowercased() == "clear" { extraBalloons = []; return }
        if blnDefinitions == nil { blnDefinitions = GhostEngineSession.folder(for: ghost).flatMap { StageBln.load(master: $0) } }
        guard let loaded = blnDefinitions ?? nil, let definition = loaded.definitions[first] else { return }
        let image = definition.skin.flatMap { StageBln.skin($0, folder: loaded.folder, ghost: ghost) }
        let shown = StageBln.Shown(id: first, definition: definition, text: StageBln.plain(arguments.dropFirst().joined(separator: " ")),
                                   image: image, since: Date())
        extraBalloons.removeAll { $0.id == first }
        extraBalloons.append(shown)
        // Its life; without one it stays until `bln clear` (or a tap)
        guard let life = definition.life else { return }
        let since = shown.since
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(life))
            self?.extraBalloons.removeAll { $0.id == first && $0.since == since }
        }
    }

    /// Sound turned off: what's playing stops, its music too
    func silence() { sound.stop() }

    /// An extra balloon tapped: it goes, unless it says not to
    func tappedExtra(_ shown: StageBln.Shown) {
        if shown.definition.clickErase { extraBalloons.removeAll { $0.id == shown.id } }
    }

    /// \![execute,http-…]: the request goes out, and the ghost hears how it went (OnExecuteHTTPComplete, …)
    private func execute(_ command: String, _ arguments: [String]) {
        guard let execution = StageNetwork.Execution(command, arguments),
              let master = GhostEngineSession.folder(for: ghost) else { return }
        Task { [weak self] in
            let (event, references) = await StageNetwork.execute(execution, master: master)
            await self?.receive(event, references: references)
        }
    }

    /// An event the ghost is told without answering (\![notifyother], SSTP's NOTIFY with nothing to say)
    func tell(_ event: String, references: [String]) async { await brain?.notify(event, references: references) }

    /// The names others can call the ghost by: its folder's, its own (descript.txt `name`) and its main character's
    func names() async -> Set<String> {
        var names: Set<String> = [ghost.lowercased()]
        if let speaker = await brain?.speaker() { names.insert(speaker.ghost.lowercased()); names.insert(speaker.sakura.lowercased()) }
        return names
    }

    /// A key pressed on a hardware keyboard (OnKeyPress: the key, its Windows key code)
    func keyPressed(_ references: [String]) { raise("OnKeyPress", references) }

    /// A mouse wheel or trackpad scrolled over a character (OnMouseWheel), `notches` up (positive) or down
    func wheeled(character: Int, part: String, notches: Int) {
        raise("OnMouseWheel", ["0", "0", String(notches * 120), String(character), part, "", "mouse"])
    }

    func stroked(character: Int, part: String) {
        Task { [weak self] in self?.play(await self?.brain?.stroke(character: character, part: part)) }
    }

    func follow(_ link: StageLink) {
        if case .url(let url) = link { openURL(url); return }
        Task { [weak self] in self?.play(await self?.brain?.choose(link)) }
    }

    func answer(_ input: StageInput, text: String?) {
        player.inputDone()
        Task { [weak self] in self?.play(await self?.brain?.answer(input: input, text: text)) }
    }

    /// \![timerraise,ms,repeat,event,…]: the event after `delay`, `repeats` times (0: until the stage closes)
    private func schedule(_ delay: Double, _ repeats: Int, _ event: String, _ references: [String]) {
        timers.append(Task { [weak self] in
            var left = repeats <= 0 ? 1000 : repeats
            while left > 0, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(max(delay, 0.1)))
                guard let self, !Task.isCancelled else { return }
                play(await brain?.raise(event, references: references))
                left -= 1
            }
        })
    }

    /// The ghost changes clothes (\![change,shell] or its menu): the setting the widget and Settings use, then the
    /// stage reloads it
    func changeShell(_ name: String) {
        guard name != shell else { return }
        Task { [weak self] in
            guard let self else { return }
            // As SSP does, first OnShellChanging (Reference0 the new shell's name, 1 its folder), its answer played,
            // after what's being said now (a script's \![change,shell] comes partway through it)
            await finishedPlaying(reading: 0)
            let folder = GhostFactory.containerURL?.appendingPathComponent("Ghosts/\(ghost)/shells/\(name)").path ?? ""
            _ = await answerAndWait("OnShellChanging", references: [name, folder])
            var map = GhostFactory.sharedDefaults?.dictionary(forKey: "ghostShellMap") as? [String: String] ?? [:]
            map[ghost] = name
            GhostFactory.sharedDefaults?.set(map, forKey: "ghostShellMap")
            onShellChanged(name)
        }
    }

    /// The stage's balloon for the ghost changed (StageBalloonStyle.choiceKey)
    func reloadStyles() {
        styles = [0: StageBalloonStyle(ghost: ghost, character: 0), 1: StageBalloonStyle(ghost: ghost, character: 1)]
    }

    /// The user picked another balloon for the ghost: it shows, and the ghost hears (OnBalloonChange: Reference0 the
    /// balloon's name, 1 its folder; none for the plain bubble)
    func balloonChanged() {
        reloadStyles()
        let name = styles[0]?.balloon ?? ""
        let folder = name.isEmpty || name == "None" ? "" : GhostFactory.containerURL?.appendingPathComponent("Balloons/\(name)").path ?? ""
        raise("OnBalloonChange", [name == "None" ? "" : name, folder])
    }

    /// The shells installed for the ghost
    var shells: [String] {
        guard let g = GhostFactory.containerURL else { return [] }
        let dir = g.appendingPathComponent("Ghosts/\(ghost)/shells")
        return ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
    }
}

/// The device's battery, as SSP tells ghosts about it: OnBatteryLow once it's at 20% or less, OnBatteryCritical at 10%
/// or less, each once as it gets there, and not while charging (Reference0 the percent left, Reference1 the seconds
/// left, unknown here)
struct StageBattery {
    static let low = 20, critical = 10
    private var told = 100

    /// The event due now, if any
    mutating func check(level: Float? = nil, charging: Bool? = nil) -> (id: String, references: [String])? {
        let device = UIDevice.current
        if level == nil { device.isBatteryMonitoringEnabled = true }
        let level = level ?? device.batteryLevel
        let charging = charging ?? (device.batteryState == .charging || device.batteryState == .full)
        guard level >= 0 else { return nil }
        let percent = Int((level * 100).rounded())
        if charging || percent > Self.low { told = 100; return nil }
        let id = percent <= Self.critical ? "OnBatteryCritical" : "OnBatteryLow"
        let threshold = percent <= Self.critical ? Self.critical : Self.low
        guard told > threshold else { return nil }
        told = threshold
        return (id, [String(percent), "-1"])
    }
}

/// Whether something has happened yet (`StageModel.within`)
final class StageOnce { var done = false }

/// The characters and their balloons, laid out for the space given. Shared by the stage and the welcome tour.
struct StageStage: View {
    @ObservedObject var stage: StageModel
    var active = true
    /// Room kept free at the top (the toolbar)
    var topInset: CGFloat = 56
    /// A character being moved, and how far so far (points)
    @State private var moving: (index: Int, by: CGSize)?
    @State private var stageSize: CGSize = .zero
    /// Each balloon's size, as last laid out (placing balloons beside their characters)
    @State private var balloonSizes: [Int: CGSize] = [:]
    /// The characters' row and the stacked balloons, as last laid out (narrow: balloons above the characters)
    @State private var charactersHeight: CGFloat = 0
    @State private var balloonsHeight: CGFloat = 0

    /// The stage width from which balloons go beside their characters, as on a desktop (iPad, landscape); narrower,
    /// they're stacked above
    static let besideWidth: CGFloat = 640

    var body: some View {
        GeometryReader { geo in
            // The width left inside the stage's side padding (20 each side) and the characters' row (8 each side); never
            // taller than the room below the top bar
            let below = max(geo.size.height - topInset, 1)
            let tallest = Double(stage.shownCharacters.map(\.size.height).max() ?? 1)
            let scale = min(stage.scale(in: CGSize(width: geo.size.width - 56, height: geo.size.height)), below / max(tallest, 1))
            let player = stage.player
            let beside = geo.size.width >= Self.besideWidth
            ZStack(alignment: .bottom) {
                // The partner from the left, the main character from the right (on top, where they meet); only what
                // they draw takes room, their see-through margins may overlap
                ZStack(alignment: .bottom) {
                    HStack(alignment: .bottom, spacing: 0) {
                        // Characters past the main two stand to the left of the partner
                        ForEach(stage.characters.filter { $0.index >= 2 && $0.player.surface >= 0 }.sorted { $0.index > $1.index }, id: \.index) { extra in
                            tappable(extra, scale: scale)
                        }
                        if let kero = stage.character(1) { tappable(kero, scale: scale) }
                    }
                    .frame(maxWidth: .infinity, alignment: .bottomLeading)
                    if let sakura = stage.character(0) {
                        tappable(sakura, scale: scale).frame(maxWidth: .infinity, alignment: .bottomTrailing)
                    }
                }
                .padding(.horizontal, 8)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { charactersHeight = $0 }
                // Narrow: the balloons above the characters, the main character's over on the right, the partner's on the
                // left. Without room for both, they overlap the characters rather than go up under the top bar.
                if !beside {
                    VStack(spacing: 10) {
                        ForEach(shownBalloons, id: \.self) { index in
                            HStack {
                                if index == 0 { Spacer(minLength: 0) }
                                balloonView(index, width: (geo.size.width - 40) * 0.8, stageWidth: geo.size.width)
                                if index != 0 { Spacer(minLength: 0) }
                            }
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { balloonsHeight = $0 }
                    .padding(.bottom, max(0, min(charactersHeight + 10, below - balloonsHeight)))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.top, topInset)
                }
            }
            .padding(.horizontal, 20)
            // Extra balloons (bln.dll), at the stage's corners or beside a character
            .overlayPreferenceValue(StageCharacterFrames.self) { frames in
                if !stage.extraBalloons.isEmpty {
                    GeometryReader { proxy in
                        StageBlnLayer(shown: stage.extraBalloons, scale: min(scale, 1), frames: frames.mapValues { proxy[$0] },
                                      onTap: { stage.tappedExtra($0) })
                    }
                }
            }
            // Wide: each balloon beside its character, where the shell puts it (its balloon offsets)
            .overlayPreferenceValue(StageCharacterFrames.self) { frames in
                if beside {
                    GeometryReader { proxy in
                        ForEach(shownBalloons, id: \.self) { index in
                            let width = min(380, geo.size.width * 0.42)
                            let size = balloonSizes[index] ?? CGSize(width: width, height: 120)
                            let (offset, align) = stage.balloonPlacement(index)
                            let frame = frames[index].map { proxy[$0] }
                                ?? CGRect(x: index == 0 ? proxy.size.width : 0, y: topInset, width: 0, height: 0)
                            let origin = Self.balloonOrigin(size: size, beside: frame, offset: CGPoint(x: offset.x * scale, y: offset.y * scale),
                                                            align: align, in: proxy.size, top: topInset)
                            balloonView(index, width: width, stageWidth: geo.size.width)
                                .onGeometryChange(for: CGSize.self) { $0.size } action: { balloonSizes[index] = $0 }
                                .offset(x: origin.x, y: origin.y)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        }
                    }
                }
            }
            .animation(.easeOut(duration: 0.2), value: player.balloons.keys.sorted())
            .contentShape(Rectangle())
            .onTapGesture { player.tap() }
            .onAppear { stageSize = geo.size }
            .onChange(of: geo.size) { _, size in stageSize = size }
            // On its own view: two sheets on one view don't both work
            .sheet(item: $stage.menuFor) { request in
                StageGhostMenu(stage: stage, character: request.character, onRemove: stage.onRemove)
                    .presentationDetents([.medium, .large])
            }
        }
        .sheet(item: Binding(get: { stage.player.input }, set: { if $0 == nil, let input = stage.player.input { stage.answer(input, text: nil) } })) { input in
            StageInputSheet(input: input, ghost: stage.ghost) { text in stage.answer(input, text: text) }
                .presentationDetents([.height(240)])
        }
    }

    /// The balloons showing, by character
    private var shownBalloons: [Int] {
        stage.player.balloons.keys.sorted().filter { index in
            guard let balloon = stage.player.balloons[index] else { return false }
            return !balloon.hidden && !balloon.isEmpty && stage.styles[min(index, 1)] != nil
        }
    }

    @ViewBuilder
    private func balloonView(_ index: Int, width: CGFloat, stageWidth: CGFloat) -> some View {
        if let balloon = stage.player.balloons[index], let style = stage.styles[min(index, 1)] {
            StageBalloonView(balloon: balloon, links: stage.player.links, character: min(index, 1), style: style,
                             width: width, waitingForClick: stage.player.waitingForClick && index == 0,
                             fontSize: 15 * min(max(stageWidth / 390, 0.6), 1.15), ghost: stage.ghost,
                             onLink: { stage.follow($0) })
        }
    }

    /// Where a balloon of `size` goes beside a character drawn at `frame` (its whole surface image), as SSP places it:
    /// left of it (the balloon's top right corner at the image's top left), right of it (top left at top right), above
    /// it (center, top: bottom middle at top middle) or below it (bottom), moved by `offset` (points: x in towards the
    /// character, y down). One that doesn't fit on its side goes on the other; all are kept inside `bounds`, below `top`.
    static func balloonOrigin(size: CGSize, beside frame: CGRect, offset: CGPoint, align: String, in bounds: CGSize, top: CGFloat) -> CGPoint {
        let left = frame.minX - size.width + offset.x, right = frame.maxX - offset.x
        var x: CGFloat, y = frame.minY + offset.y
        switch align {
        case "right": x = right + size.width > bounds.width && left >= 0 ? left : right
        case "center", "top": x = frame.midX - size.width / 2 + offset.x; y = frame.minY - size.height + offset.y
        case "bottom": x = frame.midX - size.width / 2 + offset.x; y = frame.maxY + offset.y
        default: x = left < 0 && right + size.width <= bounds.width ? right : left
        }
        // Clear of the screen's edges
        let margin: CGFloat = 16
        x = min(max(x, margin), max(bounds.width - size.width - margin, margin))
        y = min(max(y, top), max(bounds.height - size.height, top))
        return CGPoint(x: x, y: y)
    }

    /// A character that reacts where it's tapped (its shell's hit regions) and to being stroked
    private func tappable(_ character: StageCharacter, scale: CGFloat) -> some View {
        let margins = character.margins
        return StageCharacterView(character: character, scale: scale, active: active)
            .anchorPreference(key: StageCharacterFrames.self, value: .bounds) { [character.index: $0] }
            // Touches count on what's drawn, not on the margins around it
            .contentShape(Rectangle().size(width: character.visibleWidth * scale, height: character.size.height * scale)
                .offset(x: margins.left * scale))
            // One element for VoiceOver and UI tests: "Nini-tan" (the main character) or "Nini-tan, character 2"; activating
            // it is a tap, and its menu is the ghost's menu
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(character.index == 0 ? stage.ghost : "\(stage.ghost), character \(character.index + 1)")
            .accessibilityIdentifier("character.\(stage.ghost).\(character.index)")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { stage.tapped(character: character.index, part: "") }
            .accessibilityAction(named: "Menu") { stage.rightClicked(character: character.index, part: "") }
            .twoFingerTap { location in
                stage.rightClicked(character: character.index, part: part(of: character, at: location, scale: scale))
            }
            .wheel { location, notches in
                stage.wheeled(character: character.index, part: part(of: character, at: location, scale: scale), notches: notches)
            }
            .gesture(
                SpatialTapGesture().onEnded { value in
                    stage.tapped(character: character.index, part: part(of: character, at: value.location, scale: scale))
                }
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 12).onEnded { value in
                    let part = part(of: character, at: value.location, scale: scale)
                    if !part.isEmpty, moving == nil, Date().timeIntervalSince(stage.lastMove) > 0.5 {
                        stage.stroked(character: character.index, part: part)
                    }
                }
            )
            // Press, hold and drag: the character moves, and keeps its spot
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.4)
                    .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
                    .onChanged { value in
                        if case .second(true, let drag) = value { moving = (character.index, drag?.translation ?? .zero) }
                    }
                    .onEnded { value in
                        if case .second(true, let drag?) = value, scale > 0 {
                            stage.move(character.index, by: CGSize(width: drag.translation.width / scale, height: drag.translation.height / scale),
                                       within: CGSize(width: stageSize.width / scale, height: stageSize.height * 0.6 / scale))
                        }
                        moving = nil
                    }
            )
            .scaleEffect(moving?.index == character.index ? 1.04 : 1, anchor: .bottom)
            .animation(.spring(duration: 0.25), value: moving?.index)
            .offset(x: (stage.places[character.index]?.width ?? 0) * scale + (moving?.index == character.index ? moving!.by.width : 0),
                    y: (stage.places[character.index]?.height ?? 0) * scale + (moving?.index == character.index ? moving!.by.height : 0))
            .padding(.leading, -margins.left * scale)
            .padding(.trailing, -margins.right * scale)
    }

    /// The hit region under a point, by the surface shown now ("" for none)
    private func part(of character: StageCharacter, at point: CGPoint, scale: CGFloat) -> String {
        let (dx, dy) = character.player.offset
        return character.assets.part(atX: point.x / scale - dx, y: point.y / scale - dy,
                                     surface: character.player.surface, player: character.player) ?? ""
    }
}

/// Keys pressed on a hardware keyboard, as SSP gives them to a ghost in OnKeyPress: Reference0 the key ("a", "1",
/// "up", "return", …), Reference1 its Windows key code
enum StageKeys {
    static let named: [(key: KeyEquivalent, name: String, code: Int)] = [
        (.upArrow, "up", 38), (.downArrow, "down", 40), (.leftArrow, "left", 37), (.rightArrow, "right", 39),
        (.return, "return", 13), (.escape, "escape", 27), (.space, "space", 32), (.tab, "tab", 9),
        (.delete, "back", 8), (.deleteForward, "delete", 46), (.home, "home", 36), (.end, "end", 35),
        (.pageUp, "prior", 33), (.pageDown, "next", 34),
    ]

    /// Nil for what isn't a key of its own (a modifier alone)
    static func references(_ key: KeyEquivalent, characters: String) -> [String]? {
        if let found = named.first(where: { $0.key == key }) { return [found.name, String(found.code)] }
        guard let c = (characters.isEmpty ? String(key.character) : characters).lowercased().first, !c.isNewline,
              let ascii = c.asciiValue, ascii >= 32 else { return nil }
        // Letters and digits have their own codes (the capital's); others none of ours
        let code = c.isLetter || c.isNumber ? Int(Character(c.uppercased()).asciiValue ?? 0) : 0
        return [String(c), String(code)]
    }
}

/// Each character's frame on the stage (its whole surface image), for the balloons placed beside them
struct StageCharacterFrames: PreferenceKey {
    static let defaultValue: [Int: Anchor<CGRect>] = [:]
    static func reduce(value: inout [Int: Anchor<CGRect>], nextValue: () -> [Int: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Answers an input box the ghost opened
struct StageInputSheet: View {
    let input: StageInput
    let ghost: String
    /// What the ghost said when it asked, when that isn't on screen (a question from the widget)
    var question: String? = nil
    let onDone: (String?) -> Void
    @State private var text = ""
    @State private var date = Date()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let question, !question.isEmpty {
                    Section("\(ghost) said") { Text(question) }
                }
                switch input.kind {
                case "dateinput":
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                case "timeinput":
                    DatePicker("Time", selection: $date, displayedComponents: .hourAndMinute)
                case "passwordinput":
                    SecureField("Answer", text: $text)
                default:
                    TextField("Answer", text: $text).submitLabel(.done).onSubmit(done)
                }
            }
            .navigationTitle("\(ghost) asks")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { onDone(nil); dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("OK", action: done) }
            }
        }
        .onAppear { text = input.text }
    }

    private func done() {
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        switch input.kind {
        case "dateinput": onDone("\(c.year ?? 0),\(c.month ?? 0),\(c.day ?? 0)")
        case "timeinput": onDone("\(c.hour ?? 0),\(c.minute ?? 0),\(c.second ?? 0)")
        default: onDone(text)
        }
        dismiss()
    }
}

/// A soft backdrop that follows light and dark mode
/// Behind the stage (App Settings > Stage): the meadow photo unless another is chosen (a soft gradient, a colour, a
/// photo), or the widget's background when it's set to match. A little dimmer in Dark Mode. With Day and Night on, it
/// takes the light of the time of day (DayCycle).
struct StageBackground: View {
    static let syncKey = "stageBackgroundSync", styleKey = "stageBackground", colorKey = "stageBackgroundColorHex"
    /// Bumped when a new photo is saved, so the stage shows it
    static let photoVersionKey = "stageBackgroundPhotoVersion"
    /// The meadow photo; saved as "bliss", the picture it replaced, so a choice saved before keeps working
    static let meadow = "bliss", gradient = "gradient", color = "color", photo = "photo"
    static let defaultColor = "#3A6EA5"
    static let photoFile = "stageBg.jpg"

    private static let store = GhostFactory.sharedDefaults
    @AppStorage(syncKey, store: store) private var sync = false
    @AppStorage(styleKey, store: store) private var style = meadow
    @AppStorage(colorKey, store: store) private var colorHex = defaultColor
    @AppStorage(photoVersionKey, store: store) private var photoVersion = 0.0
    // The widget's, when the stage matches it
    @AppStorage("widgetBackground", store: store) private var widgetBackground = "image"
    @AppStorage("useCustomBg", store: store) private var widgetUsesPhoto = false
    @AppStorage("widgetBackgroundColorHex", store: store) private var widgetColorHex = defaultColor
    @AppStorage(DayCycle.stageKey, store: store) private var dayCycle = true
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { geo in
            TimelineView(.periodic(from: .now, by: 60)) { context in
                content
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .colorMultiply(dayCycle ? DayCycle.light(at: context.date).color : .white)
                    .animation(.easeInOut(duration: 2), value: dayCycle ? DayCycle.light(at: context.date) : .day)
                    .overlay(scheme == .dark ? Color.black.opacity(0.3) : Color.clear)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        let shown: (style: String, color: String, photo: URL?) = sync ? widgetsLook : (style, colorHex, style == Self.photo ? Self.photoURL : nil)
        switch shown.style {
        case Self.gradient:
            LinearGradient(colors: scheme == .dark ? [Color(red: 0.11, green: 0.12, blue: 0.16), Color(red: 0.05, green: 0.05, blue: 0.08)]
                                                   : [Color(red: 0.93, green: 0.95, blue: 0.99), Color(red: 0.98, green: 0.96, blue: 0.93)],
                           startPoint: .top, endPoint: .bottom)
        case Self.color:
            Color(hex: shown.color)
        default:
            if let url = shown.photo, let image = Self.image(at: url, version: photoVersion) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image("meadow").resizable().scaledToFill()
            }
        }
    }

    /// The widget's background as the stage shows it: its picture (the meadow or its photo), its colour, or the soft
    /// gradient for none and glass (which only mean something on the home screen)
    private var widgetsLook: (style: String, color: String, photo: URL?) {
        switch widgetBackground {
        case "color": return (Self.color, widgetColorHex, nil)
        case "none", "glass": return (Self.gradient, widgetColorHex, nil)
        default: return (Self.photo, widgetColorHex, widgetUsesPhoto ? GhostFactory.containerURL?.appendingPathComponent("customBg.png") : nil)
        }
    }

    static var photoURL: URL? { GhostFactory.containerURL?.appendingPathComponent(photoFile) }
    static var hasPhoto: Bool { photoURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }

    /// Read once per photo (the stage redraws often)
    private static var cache: (key: String, image: UIImage)?
    private static func image(at url: URL, version: Double) -> UIImage? {
        let key = "\(url.path)|\(version)|\(((try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
        if let cache, cache.key == key { return cache.image }
        guard let image = UIImage(contentsOfFile: url.path) else { return nil }
        cache = (key, image)
        return image
    }

    /// Saves a photo chosen for the stage (at most 2400 pixels on its long side, as JPEG)
    @MainActor static func savePhoto(_ item: PhotosPickerItem?) async {
        guard let data = try? await item?.loadTransferable(type: Data.self), let image = UIImage(data: data), let url = photoURL else { return }
        let scale = min(2400 / max(image.size.width, 1), 2400 / max(image.size.height, 1), 1)
        let output = scale < 1 ? (image.preparingThumbnail(of: CGSize(width: image.size.width * scale, height: image.size.height * scale)) ?? image) : image
        guard let jpeg = output.jpegData(compressionQuality: 0.85) else { return }
        try? jpeg.write(to: url, options: .atomic)
        store?.set(Date().timeIntervalSince1970, forKey: photoVersionKey)
    }
}
