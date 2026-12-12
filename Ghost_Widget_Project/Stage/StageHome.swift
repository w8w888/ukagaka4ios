import SwiftUI
import Combine
import UIKit
import Translation
import WidgetKit
import ShioriEngines
import Network

/// The ghosts on the stage, each running live with its own model (and engine). Which ghosts are out is kept in
/// `ghostsKey`; the first time, it's the ghost selected in Settings.
@MainActor
final class StageDesk: ObservableObject {
    static let ghostsKey = "stageGhosts"
    /// Most ghosts out at once (each runs its engine and animations)
    static let maxGhosts = 4

    @Published private(set) var ghosts: [String]
    @Published private(set) var models: [String: StageModel] = [:]
    /// A ghost whose page in the Ghost Library was asked for (its menu's About This Ghost…)
    @Published var aboutGhost: String?
    var openURL: (URL) -> Void = { _ in }
    private let defaults = GhostFactory.sharedDefaults

    init() {
        let saved = defaults?.stringArray(forKey: Self.ghostsKey) ?? []
        let installed = Set(GhostFactory.installedGhostNames())
        let fallback = GhostFactory.normalize(defaults?.string(forKey: "activeGhost") ?? GhostFactory.defaultGhostName)
        ghosts = saved.filter(installed.contains)
        if ghosts.isEmpty { ghosts = [fallback] }
        // A plugin's news for a ghost (httpc's OnHttpcNotify), to the ghost if it's out
        SaoriBuiltins.onEvent = { [weak self] folder, event, references in
            Task { @MainActor in await self?.deliver(event, references, toGhostIn: folder) }
        }
    }

    /// An event for the ghost whose files are in `folder`
    func deliver(_ event: String, _ references: [String], toGhostIn folder: URL) async {
        guard let ghost = ghosts.first(where: { GhostEngineSession.folder(for: $0)?.standardizedFileURL.path == folder.standardizedFileURL.path }),
              let model = models[ghost] else { return }
        await model.receive(event, references: references)
    }

    /// Makes (and starts) a model for each ghost out that doesn't have one yet. A ghost with no shell to show gets none.
    /// One in `bootEvents` comes on with that event (StageBoot); one in `arrivals` is announced to the others once it has
    /// greeted (OnOtherGhostBooted, or OnOtherGhostChanged for one switched to).
    func prepare(greet: Bool = true) {
        for ghost in ghosts where models[ghost] == nil {
            guard let model = StageModel(ghost: ghost) else { continue }
            // Its own engine when it runs on one, else its imported lines
            model.brain = EngineBrain(ghost: ghost) ?? LinesBrain(ghost: ghost)
            model.openURL = { [weak self] in self?.openURL($0) }
            model.onChangeGhost = { [weak self] name, keep in self?.change(ghost, to: name, keep: keep) }
            model.onShellChanged = { [weak self] shell in Task { await self?.reload(ghost, thenRaise: "OnShellChanged", [shell]) } }
            model.onRaiseOther = { [weak self] name, event, references, notify in
                Task {
                    guard let self else { return }
                    for other in await self.models(named: name, except: ghost) {
                        if notify { await other.tell(event, references: references) } else { await other.receive(event, references: references) }
                    }
                }
            }
            model.onSpoke = { [weak self] script, speaker in
                guard let self else { return }
                for (other, listener) in models where other != ghost { listener.heard(script, from: speaker) }
            }
            // A ghost that closes itself (\-) leaves the stage, its goodbye said; the last one's place goes to the
            // widget's ghost, as takeOff does (an app on iOS can't close itself, as SSP does with its last ghost)
            model.onQuit = { [weak self] in Task { await self?.takeOff(ghost) } }
            model.onRemove = { [weak self] in Task { await self?.close(ghost) } }
            model.onAbout = { [weak self] in self?.aboutGhost = ghost }
            if let arrival = arrivals.removeValue(forKey: ghost) {
                model.onBooted = { [weak self] greeting in
                    guard let self else { return }
                    Task {
                        let me = await self.identity(of: ghost)
                        if let from = arrival {
                            // OnOtherGhostChanged: Reference0 the ghost before's main character, 1 the new one's, 2 what
                            // the one before said going, 3 what the new one said coming, 4 and 5 the ghosts' names
                            self.tellOthers(except: ghost, "OnOtherGhostChanged", [from.sakura, me.sakura, from.script, greeting, from.name, me.name])
                        } else {
                            // OnOtherGhostBooted: Reference0 its main character, 1 what it said, 2 its name
                            self.tellOthers(except: ghost, "OnOtherGhostBooted", [me.sakura, greeting, me.name])
                        }
                    }
                }
            }
            models[ghost] = model
            model.start(greet: greet, instead: bootEvents.removeValue(forKey: ghost))
        }
    }

    func contains(_ ghost: String) -> Bool { ghosts.contains(ghost) }

    /// Takes SSTP from this device's programs while the stage is open
    private(set) lazy var sstp = SSTPServer { [weak self] request in await self?.handle(request) ?? .notFound }

    /// Watches the network while the stage is open: the ghosts hear when it comes or goes (OnNetworkStatusChange,
    /// Reference0 "online" or "offline")
    private var network: NWPathMonitor?
    private var online: Bool?

    func watchNetwork() {
        guard network == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let now = path.status == .satisfied
            Task { @MainActor in self?.networkChanged(now) }
        }
        monitor.start(queue: .main)
        network = monitor
    }

    func stopWatchingNetwork() {
        network?.cancel()
        network = nil
        online = nil
    }

    /// The first report is how it is, not a change
    private func networkChanged(_ now: Bool) {
        defer { online = now }
        guard let was = online, was != now else { return }
        raiseInAll("OnNetworkStatusChange", [now ? "online" : "offline"])
    }

    /// The screen's size changed (rotated, or the window resized on iPad): OnDisplayChange, Reference0 the colour
    /// depth, 1 and 2 the width and height in pixels
    func displayChanged(width: Int, height: Int) {
        raiseInAll("OnDisplayChange", ["32", String(width), String(height)])
    }

    /// Every ghost out gets the event; what one says plays
    private func raiseInAll(_ event: String, _ references: [String]) {
        for model in ghosts.compactMap({ models[$0] }) { Task { await model.receive(event, references: references) } }
    }

    /// The ghosts out that go by `name` (their folder's, their own or their main character's name; every one for SSP's
    /// `__SYSTEM_ALL_GHOST__`), leaving out `except`
    func models(named name: String, except: String? = nil) async -> [StageModel] {
        let out = ghosts.filter { $0 != except }.compactMap { models[$0] }
        if name == "__SYSTEM_ALL_GHOST__" { return out }
        var found = [StageModel]()
        for model in out where await model.names().contains(name.lowercased()) { found.append(model) }
        return found
    }

    /// An SSTP request, for the ghost `ReceiverGhostName` names, else the ghosts out in order: SEND plays its script
    /// (the one for the ghost, if it names ghosts with IfGhost), NOTIFY gives the event (and a ghost that doesn't answer
    /// plays the request's script), COMMUNICATE is said to the ghost (OnCommunicate), EXECUTE answers GetName and
    /// GetVersion
    func handle(_ request: SSTPRequest) async -> SSTPResponse {
        var targets = ghosts.compactMap { models[$0] }
        if let receiver = request.value("ReceiverGhostName") { targets = await models(named: receiver) }
        func script(for model: StageModel) async -> String? {
            let pairs = request.ghostScripts
            guard !pairs.isEmpty else { return request.plainScript.map { SSTPRequest.harmless($0, fromLink: request.fromLink) } }
            let names = await model.names()
            return pairs.first { $0.names.contains { names.contains($0.lowercased()) } }.map { SSTPRequest.harmless($0.script, fromLink: request.fromLink) }
        }
        switch request.method {
        case "EXECUTE":
            switch request.value("Command")?.lowercased() {
            case "getname":
                guard let model = targets.first, let speaker = await model.brain?.speaker() else { return .noContent }
                return SSTPResponse(code: 200, body: speaker.ghost)
            case "getversion": return SSTPResponse(code: 200, body: "Ukagaka Widget")
            default: return .notImplemented
            }
        case "SEND":
            for model in targets { if let s = await script(for: model) { model.play(s); return .ok } }
        case "NOTIFY":
            guard let event = request.value("Event") else { return .badRequest }
            if request.fromLink, SSTPRequest.actsForTheUser(event) { return .forbidden }
            for model in targets where await model.receive(event, references: request.references) { return .ok }
            for model in targets { if let s = await script(for: model) { model.play(s); return .ok } }
        case "COMMUNICATE":
            guard let sentence = request.value("Sentence") else { return .badRequest }
            for model in targets where await model.receive("OnCommunicate", references: [request.value("Sender") ?? "user", sentence]) { return .ok }
        default:
            return .notImplemented
        }
        return targets.isEmpty ? .notFound : .noContent
    }

    /// Brings a ghost out, called by the first ghost on the stage (as SSP's Call Ghost from its menu), or takes it off,
    /// if it's out, with its goodbye
    func toggle(_ ghost: String) {
        if ghosts.contains(ghost) {
            Task { await close(ghost) }
        } else {
            Task { await call(ghost, by: ghosts.first, method: "manual") }
        }
    }

    // MARK: Ghosts coming and going, as SSP tells them

    /// Ghosts about to come on with an event other than OnBoot
    private var bootEvents: [String: StageBoot] = [:]
    /// Ghosts about to come on that the others are told about once they've greeted: nil for one called or brought out,
    /// else the ghost it was switched from
    private var arrivals: [String: (sakura: String, name: String, script: String)?] = [:]

    /// A ghost's main character's name and its own, as other ghosts are told them: from its engine when it's running,
    /// else its descript.txt (`sakura.name`, `name`), else its folder's name
    func identity(of ghost: String) async -> (sakura: String, name: String) {
        if let speaker = await models[ghost]?.brain?.speaker() { return (speaker.sakura, speaker.ghost) }
        let descript = GhostEngineSession.folder(for: ghost).map { PackageInstaller.installTxt(in: $0, file: "descript.txt") } ?? [:]
        return (descript["sakura.name"] ?? ghost, descript["name"] ?? ghost)
    }

    /// Every other ghost out hears `event`, once it has finished what it's saying; whatever it answers plays
    func tellOthers(except ghost: String, _ event: String, _ references: [String]) {
        for (other, model) in models where other != ghost {
            Task {
                await model.finishedPlaying(reading: 0.5)
                _ = await model.receive(event, references: references)
            }
        }
    }

    /// Brings `ghost` out beside the others (the Ghosts menu's Bring Out, a script's \![call,ghost]). The caller hears
    /// OnGhostCalling (Reference0 the called ghost's main character, 1 "manual" or "automatic", 2 its name, 3 its folder);
    /// the ghost comes on with OnGhostCalled (Reference0 the caller's main character, 1 its answer, 2 its name), else its
    /// usual greeting; the others hear OnOtherGhostBooted.
    func call(_ ghost: String, by caller: String?, method: String) async {
        let ghost = GhostFactory.normalize(ghost)
        guard GhostFactory.installedGhostNames().contains(ghost), !ghosts.contains(ghost), ghosts.count < Self.maxGhosts else { return }
        let called = await identity(of: ghost)
        if let caller, let model = models[caller] {
            let from = await identity(of: caller)
            let folder = GhostEngineSession.folder(for: ghost)?.path ?? ""
            let answer = await model.brain?.event("OnGhostCalling", references: [called.sakura, method, called.name, folder])
            if let answer, StageModel.shows(answer) { model.play(answer) }
            bootEvents[ghost] = StageBoot(event: "OnGhostCalled", references: [from.sakura, answer ?? "", from.name])
        }
        guard !ghosts.contains(ghost), ghosts.count < Self.maxGhosts else { return }
        arrivals[ghost] = .some(nil)
        ghosts.append(ghost)
        defaults?.set(ghosts, forKey: Self.ghostsKey)
        prepare()
    }

    /// Takes a ghost off the stage as SSP closes one: its goodbye (OnClose) is said, then it leaves, and the others hear
    /// OnOtherGhostClosed (Reference0 its main character, 1 its goodbye, 2 its name). The last one stays.
    func close(_ ghost: String) async {
        guard ghosts.count > 1, ghosts.contains(ghost) else { return }
        let me = await identity(of: ghost)
        var goodbye = ""
        if let model = models[ghost] {
            goodbye = await model.stop(showGoodbye: true) ?? ""
            if StageModel.shows(goodbye) {
                model.play(goodbye, passOn: false)
                await model.finishedPlaying()
            }
        }
        guard let i = ghosts.firstIndex(of: ghost), ghosts.count > 1 else { return }
        ghosts.remove(at: i)
        models[ghost] = nil
        defaults?.set(ghosts, forKey: Self.ghostsKey)
        tellOthers(except: ghost, "OnOtherGhostClosed", [me.sakura, goodbye, me.name])
    }

    /// Puts `ghost` where `old` was (\![change,ghost], a ghost menu's Switch To): `old` hears OnGhostChanging (Reference0
    /// the new ghost's main character, 1 "manual" or "automatic", 2 its name, 3 its folder) and says its answer, then
    /// `ghost` comes on with OnGhostChanged (Reference0 the old one's main character, 1 its answer, 2 its name), else its
    /// usual greeting; the others hear OnOtherGhostChanged.
    func switchGhost(_ old: String, to ghost: String, method: String) async {
        let ghost = GhostFactory.normalize(ghost)
        guard GhostFactory.installedGhostNames().contains(ghost), !ghosts.contains(ghost), ghosts.contains(old) else { return }
        let new = await identity(of: ghost), before = await identity(of: old)
        var answer = ""
        if let model = models[old] {
            // After what it's saying now (the script that asked for the change)
            await model.finishedPlaying(reading: 0.5)
            let folder = GhostEngineSession.folder(for: ghost)?.path ?? ""
            answer = await model.answerAndWait("OnGhostChanging", references: [new.sakura, method, new.name, folder]) ?? ""
        }
        guard let i = ghosts.firstIndex(of: old), !ghosts.contains(ghost) else { return }
        ghosts[i] = ghost
        if let model = models.removeValue(forKey: old) { _ = await model.stop(showGoodbye: false) }
        bootEvents[ghost] = StageBoot(event: "OnGhostChanged", references: [before.sakura, answer, before.name])
        arrivals[ghost] = .some((before.sakura, before.name, answer))
        defaults?.set(ghosts, forKey: Self.ghostsKey)
        prepare()
    }

    /// A script's \![change,ghost] (switch) or \![call,ghost] (bring out beside it)
    func change(_ old: String, to ghost: String, keep: Bool) {
        Task {
            if keep { await call(ghost, by: old, method: "automatic") } else { await switchGhost(old, to: ghost, method: "automatic") }
        }
    }

    /// Deletes a ghost as SSP vanishes one: if it's out, it says its farewell (OnVanishSelected) first; then it's
    /// removed (GhostLibrary.delete), the others hear OnOtherGhostVanished (Reference0 its main character, 1 its
    /// farewell, 2 its name), and a ghost taking its place, if it was the last, comes on with OnVanished (Reference0 its
    /// main character)
    func vanish(_ ghost: String) async {
        let me = await identity(of: ghost)
        var farewell = ""
        if let model = models[ghost] {
            farewell = await model.answerAndWait("OnVanishSelected", references: []) ?? ""
            _ = await model.stop(showGoodbye: false)
        }
        models[ghost] = nil
        ghosts.removeAll { $0 == ghost }
        GhostLibrary.delete(ghost)
        if ghosts.isEmpty {
            let fallback = GhostFactory.normalize(defaults?.string(forKey: "activeGhost") ?? GhostFactory.defaultGhostName)
            let next = fallback == ghost || !GhostFactory.installedGhostNames().contains(fallback) ? GhostFactory.defaultGhostName : fallback
            ghosts = [next]
            bootEvents[next] = StageBoot(event: "OnVanished", references: [me.sakura, farewell, me.name])
        } else {
            tellOthers(except: ghost, "OnOtherGhostVanished", [me.sakura, farewell, me.name])
        }
        defaults?.set(ghosts, forKey: Self.ghostsKey)
        prepare()
    }

    /// A package opened in the app was installed: the ghosts out hear OnInstallComplete (Reference0 what it was, 1 its
    /// name, 2 a balloon that came with a ghost); the first that answers says so
    func installed(_ package: InstalledPackage) async {
        for model in ghosts.compactMap({ models[$0] }) where await model.receive("OnInstallComplete", references: package.references) { return }
    }

    /// One ghost starts over without greeting (in a new shell), then gets `event`, as SSP sends OnShellChanged
    func reload(_ ghost: String, thenRaise event: String, _ references: [String]) async {
        if let model = models.removeValue(forKey: ghost) { _ = await model.stop(showGoodbye: false) }
        prepare(greet: false)
        guard let model = models[ghost] else { return }
        model.play(await model.brain?.event(event, references: references))
    }

    /// One ghost starts over without greeting (its balloon, shell or layout changed elsewhere)
    func restart(_ ghost: String) async {
        guard let model = models.removeValue(forKey: ghost) else { return }
        _ = await model.stop(showGoodbye: false)
        prepare(greet: false)
    }

    /// Takes a ghost off that closed itself (\-, its goodbye said): even the last one, whose place the widget's ghost
    /// takes (else Mr. Beaver). The others hear OnOtherGhostClosed.
    func takeOff(_ ghost: String) async {
        guard let i = ghosts.firstIndex(of: ghost) else { return }
        let me = await identity(of: ghost)
        ghosts.remove(at: i)
        if let model = models.removeValue(forKey: ghost) { _ = await model.stop(showGoodbye: false) }
        if ghosts.isEmpty {
            let fallback = GhostFactory.normalize(defaults?.string(forKey: "activeGhost") ?? GhostFactory.defaultGhostName)
            ghosts = [fallback == ghost ? GhostFactory.defaultGhostName : fallback]
        } else {
            tellOthers(except: ghost, "OnOtherGhostClosed", [me.sakura, "", me.name])
        }
        defaults?.set(ghosts, forKey: Self.ghostsKey)
        prepare(greet: false)
    }

    /// Every ghost closes (they save, and the widget can have them again)
    func stopAll() async {
        let running = models
        models = [:]
        // Side by side, so one slow to close doesn't hold up the others
        await withTaskGroup(of: Void.self) { group in
            for model in running.values { group.addTask { _ = await model.stop(showGoodbye: false) } }
        }
    }

    /// Starts over after Settings changed something (a shell, a balloon, the language): without greeting again
    func reload() async {
        await stopAll()
        let installed = Set(GhostFactory.installedGhostNames())
        ghosts = ghosts.filter(installed.contains)
        if ghosts.isEmpty { ghosts = [GhostFactory.normalize(defaults?.string(forKey: "activeGhost") ?? GhostFactory.defaultGhostName)] }
        prepare(greet: false)
    }
}

/// The app's home: the stage, wide enough for several ghosts side by side. Swipe sideways to visit them, pinch to see
/// more at once. The menu at the top leads to the Ghost Library, the Widget Editor, App Settings and the rest
/// (App_Layout_Plan.md).
struct StageHome: View {
    @StateObject private var desk = StageDesk()
    /// The bundled ghosts' installs (a launch that reinstalls them can open the stage before a ghost's shell is in)
    @ObservedObject private var bundled = BundledGhosts.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.displayScale) private var displayScale
    /// How much of the screen one ghost's stretch of the stage takes (pinch to change)
    @State private var zoom: CGFloat = 1
    @State private var pinchStart: CGFloat?
    @State private var visible: Set<String> = []
    @State private var backgroundSince: Date?
    @State private var sheet: Sheet?
    /// The Widget Editor
    @State private var showSettings = false
    /// Something was saved to the widget while the editor was open
    @State private var widgetSaved = false
    /// A package opened in the app: being installed (its file's name), installed, or why it couldn't be
    @State private var installing: String?
    @State private var installedPackage: InstalledPackage?
    @State private var installError: String?
    @State private var settingsID = UUID()
    @AppStorage(StageSound.enabledKey, store: GhostFactory.sharedDefaults) private var soundOn = false
    /// A question a ghost asked in the widget, asked here
    @State private var question: PendingInput?
    /// Ghosts whose question was put off (the sheet swiped away): asked again next time the app opens
    @State private var putOff: Set<String> = []
    /// Takes a hardware keyboard's keys for the ghost on screen
    @FocusState private var takesKeys: Bool

    enum Sheet: Identifiable, Equatable {
        case log, about, tour, settings, background
        /// The Ghost Library, at a ghost's page ("" for the list)
        case library(String)
        var id: String {
            switch self {
            case .log: "log"
            case .about: "about"
            case .tour: "tour"
            case .settings: "settings"
            case .background: "background"
            case .library(let ghost): "library.\(ghost)"
            }
        }
    }

    static let topBarHeight: CGFloat = 64

    private var installedTitle: String {
        guard let package = installedPackage else { return "" }
        return "Installed \(package.name)"
    }

    /// Installs a package opened in the app (a shell goes to the first ghost on the stage, unless it names its own),
    /// then the ghosts out hear about it (OnInstallComplete) and the user is asked what to do with it
    private func install(_ url: URL) {
        installing = url.lastPathComponent
        Task {
            defer {
                installing = nil
                try? FileManager.default.removeItem(at: url)   // the copy iOS made for the app (its Inbox)
                // The next one waiting, taken as any other (onReceive)
                if !OpenedPackages.shared.pending.isEmpty { OpenedPackages.shared.pending = OpenedPackages.shared.pending }
            }
            do {
                let target = desk.ghosts.first ?? GhostFactory.defaultGhostName
                let package = try await PackageInstaller.install(url, targetGhost: target, importer: BundledGhosts.shared.importer)
                WidgetCenter.shared.reloadAllTimelines()
                await desk.installed(package)
                installedPackage = package
            } catch {
                installError = error.localizedDescription
            }
        }
    }

    var body: some View {
        ZStack {
            StageBackground()
            GeometryReader { geo in
                let width = max(geo.size.width * zoom, 160)
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(desk.ghosts, id: \.self) { ghost in
                            slot(ghost, width: width, height: geo.size.height)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            let start = pinchStart ?? zoom
                            pinchStart = start
                            zoom = min(max(start * value.magnification, Self.minimumZoom(ghosts: desk.ghosts.count)), 1)
                        }
                        .onEnded { _ in pinchStart = nil }
                )
            }
            // On its own view: two sheets on one view don't both work
            .sheet(item: $question, onDismiss: askNextQuestion) { asked in
                StageInputSheet(input: StageInput(id: asked.boxID, kind: asked.kind, text: asked.text, character: 0),
                                ghost: asked.ghost, question: asked.question.replacingOccurrences(of: PendingInput.hint, with: "")) { answer in
                    answerQuestion(asked, answer)
                }
                .presentationDetents([.medium])
            }
        }
        .overlay(alignment: .top) { topBar }
        // Rotating, or resizing the window on iPad (the whole window, so the keyboard coming up isn't a change)
        .background {
            Color.clear.ignoresSafeArea().onGeometryChange(for: CGSize.self) { $0.size } action: { old, new in
                guard old != .zero, abs(old.width - new.width) > 1 || abs(old.height - new.height) > 1 else { return }
                desk.displayChanged(width: Int(new.width * displayScale), height: Int(new.height * displayScale))
            }
        }
        // A hardware keyboard's keys go to the ghost on screen (OnKeyPress), the first of those showing
        .focusable()
        .focusEffectDisabled()
        .focused($takesKeys)
        .onKeyPress(phases: .down) { press in
            guard let references = StageKeys.references(press.key, characters: press.characters),
                  let ghost = desk.ghosts.first(where: visible.contains) ?? desk.ghosts.first,
                  let model = desk.models[ghost] else { return .ignored }
            model.keyPressed(references)
            return .handled
        }
        .onAppear {
            takesKeys = true
            desk.sstp.start()
            desk.watchNetwork()
            desk.openURL = { openURL($0) }
            desk.prepare()
            #if DEBUG
            // `-askQuestion YES` leaves a question from the widget to answer (for screenshots)
            if UserDefaults.standard.bool(forKey: "askQuestion"), let ghost = desk.ghosts.first {
                PendingInput.save(PendingInput(ghost: ghost, kind: "inputbox", boxID: "OnFavouriteFood", text: "",
                                               question: "By the way, what's your favourite food?", date: Date()), defaults: GhostFactory.sharedDefaults)
            }
            #endif
            askNextQuestion()
            #if DEBUG
            // Debug: `-stageZoom 0.34` starts zoomed out (for screenshots)
            let start = UserDefaults.standard.double(forKey: "stageZoom")
            if start > 0 { zoom = min(max(start, Self.minimumZoom(ghosts: desk.ghosts.count)), 1) }
            // `-openSheet library|library:<ghost>|settings|widget` opens that screen after a moment (for screenshots)
            if let open = UserDefaults.standard.string(forKey: "openSheet") {
                Task {
                    try? await Task.sleep(for: .seconds(3))
                    if open == "widget" { showSettings = true }
                    else if open == "settings" { sheet = .settings }
                    else if open == "background" { sheet = .background }
                    else if open.hasPrefix("library") { sheet = .library(String(open.dropFirst("library:".count))) }
                }
            }
            // `-openMenu YES` opens the first ghost's menu after a moment (two-finger taps can't be scripted)
            if UserDefaults.standard.bool(forKey: "openMenu") {
                Task { try? await Task.sleep(for: .seconds(4)); desk.ghosts.first.flatMap { desk.models[$0] }?.openMenu() }
            }
            #endif
        }
        // Requests from links (ukagaka://…), once the stage has its ghosts
        .onReceive(SSTPLinks.shared.$pending) { pending in
            guard !pending.isEmpty else { return }
            SSTPLinks.shared.pending = []
            desk.prepare()
            Task { for request in pending { _ = await desk.handle(request) } }
        }
        // A ghost whose shell wasn't in yet when the stage opened comes on once the bundled installs finish
        .onReceive(bundled.$revision.dropFirst()) { _ in desk.prepare() }
        // Packages opened in the app (a .nar from Files, Safari, Mail or AirDrop), one at a time
        .onReceive(OpenedPackages.shared.$pending) { pending in
            guard let url = pending.first, installing == nil else { return }
            OpenedPackages.shared.pending.removeFirst()
            install(url)
        }
        .overlay(alignment: .bottom) {
            if let installing {
                HStack(spacing: 8) { ProgressView(); Text("Installing \(installing)…").font(.footnote) }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.bottom, 24)
            }
        }
        .alert(installedTitle, isPresented: Binding(get: { installedPackage != nil }, set: { if !$0 { installedPackage = nil } }), presenting: installedPackage) { package in
            if package.type.hasPrefix("ghost"), !desk.contains(package.ghost) {
                if desk.ghosts.count < StageDesk.maxGhosts {
                    Button("Bring Out") { Task { await desk.call(package.ghost, by: desk.ghosts.first, method: "manual") } }
                }
                if let first = desk.ghosts.first {
                    Button("Switch To It") { Task { await desk.switchGhost(first, to: package.ghost, method: "manual") } }
                }
                Button("Not Now", role: .cancel) { }
            } else if package.type == "shell", let model = desk.models[package.ghost] {
                Button("Change Into It") { model.changeShell(package.name) }
                Button("Not Now", role: .cancel) { }
            } else {
                Button("OK", role: .cancel) { }
            }
        } message: { package in
            switch package.type {
            case "shell": Text("A shell for \(package.ghost). Change it any time in Ghosts, on its page.")
            case "balloon": Text("Choose it for a ghost on the stage in its menu, or for the widget in the Widget Editor.")
            default: Text("It's in Ghosts with the others.")
            }
        }
        .alert("Couldn't Install It", isPresented: Binding(get: { installError != nil }, set: { if !$0 { installError = nil } })) {
            Button("OK", role: .cancel) { }
        } message: { Text(installError ?? "") }
        .onChange(of: soundOn) { _, on in
            if !on { desk.models.values.forEach { $0.silence() } }
        }
        // A sheet or Settings closing gives the keys back to the stage
        .onChange(of: sheet == nil && question == nil && !showSettings) { _, uncovered in
            if uncovered { takesKeys = true }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                // Leaving the foreground: the ghosts close, so they save and the widget can have them (S3)
                backgroundSince = Date()
                desk.sstp.stop()
                desk.stopWatchingNetwork()
                Task { await desk.stopAll() }
            case .active:
                // Back soon: carry on without greeting again; after a while away, each greets you (S4)
                let greet = backgroundSince.map { Date().timeIntervalSince($0) > 10 * 60 } ?? false
                if backgroundSince != nil { desk.prepare(greet: greet) }
                backgroundSince = nil
                takesKeys = true
                desk.sstp.start()
                desk.watchNetwork()
                askNextQuestion()
            default:
                break
            }
        }
        .fullScreenCover(isPresented: $showSettings, onDismiss: {
            // The stage's balloons follow the widget's (for ghosts without their own there)
            if widgetSaved { widgetSaved = false; Task { await desk.reload() } }
        }) {
            WidgetEditor(onReset: { settingsID = UUID(); widgetSaved = true }, onClose: { showSettings = false }, onSave: { widgetSaved = true })
                .id(settingsID)
        }
        // A ghost's menu asked for its page in the library
        .onChange(of: desk.aboutGhost) { _, ghost in
            guard let ghost else { return }
            desk.aboutGhost = nil
            sheet = .library(ghost)
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .log:
                NavigationStack {
                    ConversationLogView(groupURL: GhostFactory.containerURL)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { self.sheet = nil } } }
                }
            case .about:
                NavigationStack {
                    AboutView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { self.sheet = nil } } }
                }
            case .tour:
                WelcomeTour { self.sheet = nil }
            case .library(let ghost):
                GhostLibraryView(desk: desk, open: ghost.isEmpty ? nil : ghost)
            case .settings:
                AppSettingsView(desk: desk) { Task { await desk.reload() } }
            case .background:
                // Half the screen, so the stage shows above it as the background changes
                NavigationStack {
                    Form { StageBackgroundControls() }
                        .navigationTitle("Background")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { self.sheet = nil } } }
                }
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
            }
        }
    }

    /// Asks the next question a ghost left in the widget, if any
    private func askNextQuestion() {
        guard question == nil, let next = PendingInput.all().first(where: { !putOff.contains($0.ghost) }) else { return }
        putOff.insert(next.ghost)
        question = next
    }

    /// The answer goes to the ghost on the stage if it's out (its engine answers there), else to the widget
    private func answerQuestion(_ asked: PendingInput, _ answer: String?) {
        if let model = desk.models[asked.ghost] {
            PendingInput.remove(ghost: asked.ghost)
            model.answer(StageInput(id: asked.boxID, kind: asked.kind, text: asked.text, character: 0), text: answer)
        } else {
            asked.send(answer)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    /// One ghost's stretch of the stage
    @ViewBuilder private func slot(_ ghost: String, width: CGFloat, height: CGFloat) -> some View {
        Group {
            if let model = desk.models[ghost] {
                StageStage(stage: model, active: scenePhase == .active && visible.contains(ghost), topInset: Self.topBarHeight + 8)
                    // A translated ghost's new words are translated before it says them
                    .translationTask(model.translation == nil ? nil : Self.japaneseToEnglish) { session in
                        await model.translation?.serve(session)
                    }
                    .overlay(alignment: .top) {
                        if desk.ghosts.count > 1 {
                            Text(ghost).font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                                .padding(.horizontal, 10).padding(.vertical, 4).background(.ultraThinMaterial, in: Capsule())
                                .padding(.top, Self.topBarHeight + 4)
                        }
                    }
            } else if bundled.isInstalling {
                VStack(spacing: 12) { ProgressView(); Text("Getting \(ghost) ready…").font(.footnote).foregroundStyle(.secondary) }
            } else {
                ContentUnavailableView("\(ghost) has no shell to show", systemImage: "theatermasks",
                                       description: Text("Import the ghost again from Settings."))
            }
        }
        .frame(width: width, height: height)
        .onScrollVisibilityChange(threshold: 0.05) { shown in
            if shown { visible.insert(ghost) } else { visible.remove(ghost) }
        }
    }

    static let japaneseToEnglish = TranslationSession.Configuration(source: Locale.Language(identifier: "ja"),
                                                                    target: Locale.Language(identifier: "en"))

    /// Zoomed out as far as fits every ghost on screen at once (but no smaller than a third)
    static func minimumZoom(ghosts: Int) -> CGFloat { max(1 / CGFloat(max(ghosts, 1)), 0.34) }

    private var topBar: some View {
        HStack(spacing: 10) {
            Menu {
                Button { sheet = .library("") } label: { Label("Ghosts", systemImage: "person.2") }.accessibilityIdentifier("menu.ghosts")
                Button { showSettings = true } label: { Label("Widget", systemImage: "rectangle.on.rectangle") }.accessibilityIdentifier("menu.widget")
                Button { sheet = .settings } label: { Label("Settings", systemImage: "gearshape") }.accessibilityIdentifier("menu.settings")
                Divider()
                Button { sheet = .background } label: { Label("Background…", systemImage: "photo") }.accessibilityIdentifier("menu.background")
                Button { sheet = .log } label: { Label("Conversation Log", systemImage: "text.bubble") }.accessibilityIdentifier("menu.log")
                Toggle(isOn: $soundOn) { Label("Ghosts' Sounds", systemImage: soundOn ? "speaker.wave.2" : "speaker.slash") }
                Menu {
                    Button { sheet = .tour } label: { Label("Welcome Tour", systemImage: "sparkles") }.accessibilityIdentifier("menu.tour")
                    Button { sheet = .about } label: { Label("About", systemImage: "info.circle") }.accessibilityIdentifier("menu.about")
                } label: { Label("Help", systemImage: "questionmark.circle") }.accessibilityIdentifier("menu.help")
            } label: {
                Image(systemName: "line.3.horizontal").font(.headline).frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("Menu")
            .accessibilityIdentifier("menu")
            Spacer()
            if desk.ghosts.count > 1 {
                Button {
                    withAnimation(.spring(duration: 0.4)) { zoom = zoom < 1 ? 1 : Self.minimumZoom(ghosts: desk.ghosts.count) }
                } label: {
                    Image(systemName: zoom < 1 ? "arrow.up.left.and.arrow.down.right" : "rectangle.split.3x1")
                        .font(.headline).frame(width: 44, height: 44).background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel(zoom < 1 ? "One ghost at a time" : "See every ghost")
            }
            Menu {
                // Each ghost out: its menu, its page, or off the stage
                Section("On the Stage") {
                    ForEach(desk.ghosts, id: \.self) { ghost in
                        Menu {
                            Button { desk.models[ghost]?.openMenu() } label: { Label("Menu…", systemImage: "ellipsis.circle") }
                            Button { sheet = .library(ghost) } label: { Label("About This Ghost…", systemImage: "info.circle") }
                            // SSP's Change Ghost: this one says goodbye its way (OnGhostChanging), the other takes its place
                            let switchable = GhostFactory.installedGhostNames().filter { !desk.contains($0) }
                            if !switchable.isEmpty {
                                Menu {
                                    ForEach(switchable, id: \.self) { other in
                                        Button(other) { Task { await desk.switchGhost(ghost, to: other, method: "manual") } }
                                    }
                                } label: { Label("Switch To", systemImage: "arrow.left.arrow.right") }
                            }
                            if desk.ghosts.count > 1 {
                                Button(role: .destructive) { Task { await desk.close(ghost) } } label: { Label("Take Off the Stage", systemImage: "xmark.circle") }
                            }
                        } label: { Label(ghost, systemImage: "checkmark") }
                    }
                }
                let others = GhostFactory.installedGhostNames().filter { !desk.contains($0) }
                if !others.isEmpty {
                    Section(desk.ghosts.count >= StageDesk.maxGhosts ? "Bring Out (at most \(StageDesk.maxGhosts))" : "Bring Out") {
                        ForEach(others, id: \.self) { ghost in
                            Button(ghost) { Task { await desk.call(ghost, by: desk.ghosts.first, method: "manual") } }
                                .disabled(desk.ghosts.count >= StageDesk.maxGhosts)
                        }
                    }
                }
                Button { sheet = .library("") } label: { Label("Manage Ghosts…", systemImage: "person.2") }
            } label: {
                Label("Ghosts", systemImage: "person.2.fill").font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14).frame(height: 44).background(.ultraThinMaterial, in: Capsule())
            }
            .accessibilityIdentifier("ghosts")
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }
}

/// The first thing the app shows while it gets the ghosts ready
struct SplashView: View {
    var status: String?
    @State private var shown = false

    var body: some View {
        ZStack {
            StageBackground()
            VStack(spacing: 14) {
                Text("UKAGAKA").font(.system(size: 40, weight: .semibold, design: .rounded))
                    .scaleEffect(shown ? 1 : 0.95)
                // Only while bundled ghosts install (the first launch, or after an update)
                if let status {
                    HStack(spacing: 8) { ProgressView(); Text(status).font(.footnote).foregroundStyle(.white.opacity(0.9)) }
                        .padding(.top, 24)
                }
            }
            // Light on the sky, whatever the system's appearance
            .environment(\.colorScheme, .dark)
            .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
            .opacity(shown ? 1 : 0)
        }
        .onAppear { withAnimation(.easeOut(duration: 0.6)) { shown = true } }
    }
}

/// The app: a splash while the ghosts get ready, the welcome tour the first time, then the stage
struct AppRoot: View {
    enum Phase { case splash, tour, stage }
    @State private var phase: Phase = .splash
    @State private var status: String?

    var body: some View {
        ZStack {
            switch phase {
            case .splash: SplashView(status: status).transition(.opacity)
            case .tour: WelcomeTour { withAnimation(.easeInOut(duration: 0.5)) { phase = .stage } }.transition(.opacity)
            case .stage: StageHome().transition(.opacity)
            }
        }
        .task { await launch() }
    }

    private func launch() async {
        let defaults = GhostFactory.sharedDefaults
        let started = Date()
        var forceTour = false, skipTour = false
        #if DEBUG
        // Debug: `-openStage "<ghost>,<ghost>"` opens the stage with those ghosts (no tour); `-openTour YES` shows the tour
        if let list = UserDefaults.standard.string(forKey: "openStage") {
            // Each an installed ghost's name, or a part of one (UI tests don't know how a package's name was made safe)
            let installed = GhostFactory.installedGhostNames()
            let names = list.split(separator: ",").map { part -> String in
                let name = GhostFactory.normalize(String(part))
                return installed.contains(name) ? name : installed.first { $0.localizedCaseInsensitiveContains(name) } ?? name
            }
            defaults?.set(names, forKey: StageDesk.ghostsKey)
            skipTour = true
        }
        forceTour = UserDefaults.standard.bool(forKey: "openTour")
        // `-skipTour YES`: the stage as it was left, without the tour (UI tests on the user's own iPhone)
        if UserDefaults.standard.bool(forKey: "skipTour") { skipTour = true }
        #endif
        Task { await BundledGhosts.shared.installIfNeeded() }
        // The first launch installs the bundled ghosts: wait for the one the stage opens with
        let first = GhostFactory.normalize(defaults?.stringArray(forKey: StageDesk.ghostsKey)?.first ?? GhostFactory.defaultGhostName)
        while !GhostFactory.isInstalled(first) || !GhostFactory.isInstalled(WelcomeTour.beaver) {
            if Date().timeIntervalSince(started) > 0.8 { status = "Getting the ghosts ready…" }
            if Date().timeIntervalSince(started) > 90 { break }
            try? await Task.sleep(for: .milliseconds(300))
        }
        // Long enough to be seen, not to be waited on
        let shown = Date().timeIntervalSince(started)
        if shown < 1.2 { try? await Task.sleep(for: .seconds(1.2 - shown)) }
        let tour = forceTour || (!skipTour && !(defaults?.bool(forKey: WelcomeTour.doneKey) ?? false))
        withAnimation(.easeInOut(duration: 0.5)) { phase = tour ? .tour : .stage }
    }
}
