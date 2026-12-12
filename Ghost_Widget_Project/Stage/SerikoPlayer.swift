import Foundation

/// What one character of a shell shows over time: its surface and the SERIKO animations running on it (blinking,
/// idle motion, talking mouths, ones a script starts). Pure logic driven by the clock it's given, so it can be stepped
/// frame by frame in tests; `StageCharacterView` draws its `layers`.
final class SerikoPlayer {
    /// One picture to draw: a surface at an offset from the character's top-left, in the shell's pixels
    struct Layer: Equatable {
        var surface: Int
        var x: Double
        var y: Double
        var method: String
    }

    private struct Run {
        var animation: SerikoAnimation
        /// The pattern that shows next, and when
        var next: Int
        var due: Date
    }

    let shell: SerikoShell
    /// The surface asked for (\s[n]); what's drawn can differ while a `base` frame shows
    private(set) var surface: Int
    private var running = [Int: Run]()
    /// Each animation's frame on screen, kept after it ends until the surface changes (or a -1 frame clears it)
    private var frames = [Int: Layer]()
    private var moves = [Int: (x: Double, y: Double)]()
    private var base: (animation: Int, surface: Int)?
    private var lastSecond: Date
    private var surfaceSince: Date
    private var talked = [Int: Int]()
    /// The dress-up parts worn (their `bind` animations' numbers): a plain `bind` animation's frames are drawn as they
    /// are; one that also animates plays only while it's worn
    var worn: Set<Int> = [] {
        didSet { if worn != oldValue { setSurface(surface, now: Date()) } }
    }
    /// The `exclusive` animation playing, if any, and the ones started meanwhile, which wait for it to end
    private var exclusive: Int?
    private var queued = [Int]()
    private let random: () -> Double

    /// - Parameter random: a number in 0..<1 (tests fix it)
    init(shell: SerikoShell, surface: Int, now: Date = Date(), random: @escaping () -> Double = { Double.random(in: 0..<1) }) {
        self.shell = shell
        self.surface = surface
        self.random = random
        lastSecond = now
        surfaceSince = now
        setSurface(surface, now: now)
    }

    /// The surface's animations that can play: all but dress-up parts not worn
    var animations: [SerikoAnimation] { shell.animations(for: surface).filter { !$0.plays("bind") || worn.contains($0.id) } }

    /// The frames of the worn parts drawn as they are, by animation
    private var wornLayers: [Int: [Layer]] {
        var out = [Int: [Layer]]()
        for animation in animations where animation.intervals == ["bind"] {
            out[animation.id] = animation.patterns.filter { SerikoPattern.drawnMethods.contains($0.method) && $0.surface >= 0 }
                .map { Layer(surface: $0.surface, x: $0.x, y: $0.y, method: $0.method) }
        }
        return out
    }

    // MARK: What happens

    /// The character changes expression: its animations start over, `runonce` and `always` ones at once
    func setSurface(_ id: Int, now: Date) {
        surface = id
        running = [:]; frames = [:]; moves = [:]; base = nil; talked = [:]
        exclusive = nil; queued = []
        surfaceSince = now
        lastSecond = now
        for animation in animations where animation.plays("runonce") || animation.plays("always") {
            start(animation.id, now: now)
        }
    }

    /// Starts an animation of the current surface (\i[n], \![anim,start,n], or a start pattern); nothing if it has none.
    /// While an `exclusive` one plays, others wait for it (talking mouths and \e ones don't: they're dropped); an
    /// exclusive one stops the rest when it starts.
    func start(_ id: Int, now: Date) {
        guard let animation = animations.first(where: { $0.id == id }), !animation.patterns.isEmpty else { return }
        if let holder = exclusive, holder != id, running[holder] != nil {
            if !animation.plays("talk"), !animation.plays("yen-e"), !queued.contains(id) { queued.append(id) }
            return
        }
        if animation.isExclusive {
            for other in Array(running.keys) where other != id { stop(other, now: now) }
            exclusive = id
        }
        running[id] = Run(animation: animation, next: 0, due: now.addingTimeInterval(wait(animation.patterns[0])))
    }

    /// Stops an animation and takes its frame away
    func stop(_ id: Int, now: Date = Date()) {
        running[id] = nil; frames[id] = nil; moves[id] = nil
        if base?.animation == id { base = nil }
        if exclusive == id { exclusiveEnded(at: now) }
    }

    /// Stops every animation (\![anim,clear] for all, or a -2 frame)
    func stopAll() {
        running = [:]; frames = [:]; moves = [:]; base = nil
        exclusive = nil; queued = []
    }

    /// The exclusive animation ended: the ones that waited start, and the looping ones it stopped start again
    private func exclusiveEnded(at time: Date) {
        exclusive = nil
        let waiting = queued
        queued = []
        waiting.forEach { start($0, now: time) }
        for animation in animations where animation.plays("always") && running[animation.id] == nil { start(animation.id, now: time) }
    }

    /// `characters` more were printed: `talk,n` animations run every n characters while the character talks
    func talk(characters: Int, now: Date) {
        for animation in animations where animation.plays("talk") {
            let every = max(Int(animation.argument ?? 1), 1)
            talked[animation.id, default: 0] += characters
            if talked[animation.id]! >= every, running[animation.id] == nil {
                talked[animation.id] = 0
                start(animation.id, now: now)
            }
        }
    }

    /// The script reached its end (\e): `yen-e` animations play
    func scriptEnded(now: Date) {
        for animation in animations where animation.plays("yen-e") { start(animation.id, now: now) }
    }

    // MARK: Time

    /// Moves to `now`: occasional animations roll their chance once a second, and frames that are due show
    func advance(to now: Date) {
        // Once per whole second passed (at most a few, after a pause)
        var seconds = 0
        while now.timeIntervalSince(lastSecond) >= 1, seconds < 5 {
            lastSecond = lastSecond.addingTimeInterval(1)
            seconds += 1
            secondPassed(at: lastSecond)
        }
        if now.timeIntervalSince(lastSecond) >= 1 { lastSecond = now }
        // Due frames in time order; a cap keeps a shell whose frames all wait 0 from spinning
        var steps = 0
        while steps < 500, let (id, run) = running.filter({ $0.value.due <= now }).min(by: { $0.value.due < $1.value.due }) {
            steps += 1
            show(id, run)
        }
    }

    private func secondPassed(at time: Date) {
        // Nothing else begins while an exclusive animation plays
        if let holder = exclusive, running[holder] != nil { return }
        let elapsed = Int(time.timeIntervalSince(surfaceSince).rounded())
        for animation in animations where running[animation.id] == nil {
            let chance: Double?
            if animation.plays("sometimes") { chance = 0.5 }
            else if animation.plays("rarely") { chance = 0.25 }
            else if animation.plays("random") { chance = 1 / max(animation.argument ?? 2, 1) }
            else { chance = nil }
            if let chance, random() < chance { start(animation.id, now: time); continue }
            if animation.plays("periodic"), let every = animation.argument.map(Int.init), every > 0, elapsed > 0, elapsed % every == 0 {
                start(animation.id, now: time)
            }
        }
    }

    private func show(_ id: Int, _ run: Run) {
        let pattern = run.animation.patterns[run.next]
        apply(pattern, of: id, at: run.due)
        // apply can stop this animation, or all of them
        guard running[id] != nil else { return }
        let next = run.next + 1
        if next < run.animation.patterns.count {
            running[id] = Run(animation: run.animation, next: next, due: run.due.addingTimeInterval(wait(run.animation.patterns[next])))
        } else if run.animation.plays("always") {
            // A loop: back to the first frame, never sooner than a tenth of a second
            let first = max(wait(run.animation.patterns[0]), 0.1)
            running[id] = Run(animation: run.animation, next: 0, due: run.due.addingTimeInterval(first))
        } else {
            running[id] = nil
            if exclusive == id { exclusiveEnded(at: run.due) }
        }
    }

    private func apply(_ p: SerikoPattern, of id: Int, at time: Date) {
        switch p.method {
        case "base":
            base = p.surface >= 0 ? (id, p.surface) : nil
        case "move":
            moves[id] = (p.x, p.y)
        case "start", "insert":
            p.targets.forEach { start($0, now: time) }
        case "parallelstart":
            p.targets.forEach { start($0, now: time) }
        case "alternativestart":
            if !p.targets.isEmpty { start(p.targets[min(Int(random() * Double(p.targets.count)), p.targets.count - 1)], now: time) }
        case "stop", "parallelstop", "alternativestop":
            p.targets.forEach { stop($0, now: time) }
        default:
            guard SerikoPattern.drawnMethods.contains(p.method) else { return }
            if p.surface == -2 { stopAll() }
            else if p.surface < 0 { frames[id] = nil }
            else { frames[id] = Layer(surface: p.surface, x: p.x, y: p.y, method: p.method) }
        }
    }

    /// A frame's wait in seconds, picked in its range
    private func wait(_ p: SerikoPattern) -> TimeInterval {
        let ms = p.waitMax > p.waitMin ? Double(p.waitMin) + random() * Double(p.waitMax - p.waitMin) : Double(p.waitMin)
        return ms / 1000
    }

    // MARK: What to draw

    /// The base picture first, then each animation's frame in animation order
    var layers: [Layer] {
        let worn = wornLayers
        let behind = Set(animations.filter(\.isBackground).map(\.id))
        let drawn = Set(frames.keys).union(worn.keys).sorted()
        func shown(_ ids: [Int]) -> [Layer] { ids.flatMap { (worn[$0] ?? []) + (frames[$0].map { [$0] } ?? []) } }
        // Animations drawn behind the surface (option,background) first
        return shown(drawn.filter(behind.contains)) + [Layer(surface: base?.surface ?? surface, x: 0, y: 0, method: "base")]
            + shown(drawn.filter { !behind.contains($0) })
    }

    /// How far `move` frames have moved the character, in the shell's pixels
    var offset: (x: Double, y: Double) {
        moves.values.reduce((0, 0)) { ($0.0 + $1.x, $0.1 + $1.y) }
    }

    /// Whether an animation is playing
    func isRunning(_ id: Int) -> Bool { running[id] != nil }

    /// The animations showing a frame now, top one first, with the frame's offset (for their hit areas)
    var shownFrames: [(animation: Int, x: Double, y: Double)] {
        let worn = wornLayers.compactMapValues(\.first)
        return frames.merging(worn) { frame, _ in frame }.sorted { $0.key > $1.key }.map { ($0.key, $0.value.x, $0.value.y) }
    }
}
