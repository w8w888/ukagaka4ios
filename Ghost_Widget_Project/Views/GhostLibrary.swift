import SwiftUI
import Combine
import WidgetKit
import Translation
import UniformTypeIdentifiers

/// Your ghosts, for the stage and the widget alike (App_Layout_Plan.md, L1): every installed ghost, importing more, and
/// each ghost's own page (where it appears, its shell, its balloon on the stage, its English translation, its engine,
/// what it remembers, its widget layout, deleting it). Everything here is saved at once.
struct GhostLibraryView: View {
    @ObservedObject var desk: StageDesk
    @ObservedObject private var importer = BundledGhosts.shared.importer
    @ObservedObject private var bundled = BundledGhosts.shared
    @State private var path: [String]
    @State private var ghosts: [String] = []
    @State private var showImporter = false
    @StateObject private var translator = GhostTranslator()
    /// Setting/invalidating this runs .translationTask, which hands the translator a session. Here rather than on a
    /// ghost's page, so going back to the list doesn't stop a translation.
    @State private var translationConfig: TranslationSession.Configuration?
    @State private var translationGhost = ""
    @Environment(\.dismiss) private var dismiss

    /// `open`: a ghost's page to start on
    init(desk: StageDesk, open ghost: String? = nil) {
        self.desk = desk
        _path = State(initialValue: ghost.map { [$0] } ?? [])
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    Button { showImporter = true } label: { Label("Import a Ghost or Shell…", systemImage: "folder.badge.plus") }
                        .disabled(importer.isImporting || translator.isTranslating)
                    if importer.isImporting {
                        VStack(alignment: .leading) {
                            ProgressView(value: importer.progress)
                            Text(importer.importStatus).font(.caption).foregroundStyle(.secondary)
                        }
                    } else if let error = importer.errorMessage {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                } footer: {
                    Text("Desktop ghosts come as .nar or .zip files (or a folder). A shell is added to the ghost it's for. Balloons are imported in the Widget Editor, under Balloons.")
                }
                Section("Your Ghosts") {
                    if importer.isInstallingDefaults { ProgressView("Installing the bundled ghosts…") }
                    ForEach(ghosts, id: \.self) { ghost in
                        NavigationLink(value: ghost) { GhostRow(ghost: ghost, onStage: desk.contains(ghost)) }
                    }
                }
            }
            .navigationTitle("Ghosts")
            .navigationDestination(for: String.self) { ghost in
                GhostDetailView(ghost: ghost, desk: desk, translator: translator, onTranslate: { translate(ghost) }, onDeleted: {
                    path = []
                    reload()
                }, closeLibrary: { dismiss() })
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.folder, .zip, .nar]) { result in
                guard case .success(let url) = result else { return }
                Task {
                    let target = GhostFactory.sharedDefaults?.string(forKey: "activeGhost") ?? GhostFactory.defaultGhostName
                    guard let response = await importer.importFile(url: url, targetGhost: target) else { return }
                    reload()
                    // What was imported: the new ghost's page, or the page of the ghost the shell went to
                    path = [GhostFactory.normalize(response.ghost.isEmpty ? response.name : response.ghost)]
                    WidgetCenter.shared.reloadAllTimelines()
                }
            }
        }
        .translationTask(translationConfig) { session in
            let ghost = translationGhost
            await translator.translate(ghostName: ghost, groupURL: GhostFactory.containerURL, session: session)
            WidgetCenter.shared.reloadAllTimelines()
            // The stage's translation follows the new English lines
            if desk.contains(ghost) { await desk.restart(ghost) }
        }
        .onAppear(perform: reload)
        .onReceive(bundled.$revision.dropFirst()) { _ in reload() }
    }

    private func reload() { ghosts = GhostFactory.installedGhostNames() }

    private func translate(_ ghost: String) {
        translationGhost = ghost
        if translationConfig == nil {
            translationConfig = TranslationSession.Configuration(source: Locale.Language(identifier: "ja"), target: Locale.Language(identifier: "en"))
        } else {
            translationConfig?.invalidate()
        }
    }
}

/// A ghost in the list: its main character, its name, how it runs and where it appears
private struct GhostRow: View {
    let ghost: String
    let onStage: Bool
    @State private var picture: UIImage?

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let picture { Image(uiImage: picture).resizable().scaledToFit() }
                else { Image(systemName: "person.crop.square").font(.title2).foregroundStyle(.tertiary) }
            }
            .frame(width: 44, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(ghost).font(.body)
                Text(GhostEngineSession.engineName(for: ghost).map { "Runs on \($0)" } ?? "Imported lines")
                    .font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    if onStage { badge("On the Stage", "theatermasks") }
                    if GhostLibrary.widgetGhost == ghost { badge("Widget", "rectangle.on.rectangle") }
                    if GhostTranslator.isTranslated(ghostName: ghost, groupURL: GhostFactory.containerURL) { badge("English", "character.bubble") }
                }
            }
        }
        .task(id: ghost) { picture = GhostLibrary.picture(of: ghost) }
    }

    private func badge(_ text: String, _ symbol: String) -> some View {
        Label(text, systemImage: symbol).font(.caption2.weight(.medium)).labelStyle(.titleAndIcon)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(Color.accentColor.opacity(0.15)))
    }
}

/// One ghost's page
struct GhostDetailView: View {
    let ghost: String
    @ObservedObject var desk: StageDesk
    @ObservedObject var translator: GhostTranslator
    let onTranslate: () -> Void
    /// After it was deleted
    let onDeleted: () -> Void
    /// Closes the Ghost Library, so a ghost on the stage is seen saying its farewell
    var closeLibrary: () -> Void = {}

    @State private var shells: [String] = []
    @State private var shell = "master"
    @State private var widgetGhost = GhostLibrary.widgetGhost
    @State private var layoutExportURL: URL?
    @State private var confirmDelete = false
    @AppStorage("dialogueLanguage", store: GhostFactory.sharedDefaults) private var language = "original"

    var body: some View {
        Form {
            Section {
                Toggle("On the Stage", isOn: Binding(get: { desk.contains(ghost) }, set: { _ in withAnimation { desk.toggle(ghost) } }))
                    .disabled(desk.contains(ghost) ? desk.ghosts.count <= 1 : desk.ghosts.count >= StageDesk.maxGhosts)
                Toggle("On the Widget", isOn: Binding(get: { widgetGhost == ghost }, set: { on in
                    guard on else { return }
                    GhostLibrary.showOnWidget(ghost)
                    widgetGhost = ghost
                }))
                .disabled(widgetGhost == ghost)
            } header: {
                Text("Where It Appears")
            } footer: {
                Text("Up to \(StageDesk.maxGhosts) ghosts can be on the stage at once. The widget shows this ghost unless a widget was set to another in Edit Widget.")
            }

            Section {
                if shells.count > 1 {
                    Picker("Shell", selection: Binding(get: { shell }, set: { setShell($0) })) {
                        ForEach(shells, id: \.self) { Text($0) }
                    }
                }
                StageBalloonPicker(ghost: ghost) { desk.models[ghost]?.balloonChanged() }
            } header: {
                Text("Look")
            } footer: {
                Text("The shell is its outfit, on the stage and the widget. The balloon is its balloon on the stage; the widget's are set in the Widget Editor.")
            }

            Section {
                if translator.isTranslating && translator.ghostName != ghost {
                    Text("Translating \(translator.ghostName)… One ghost at a time.").font(.caption).foregroundStyle(.secondary)
                } else {
                    TranslationControls(translator: translator, ghostName: ghost, groupURL: GhostFactory.containerURL, onTranslate: onTranslate)
                }
            } header: {
                Text("English")
            } footer: {
                Text(language == "en"
                     ? "Experimental: Apple's on-device translation, done once per ghost. Slow for large ghosts, and rough. Keep the app open while it works; progress is saved as it goes."
                     : "Shown in English when Settings > Language is English. Experimental: Apple's on-device translation, done once per ghost; slow for large ghosts, and rough.")
            }

            GhostEngineSection(ghostName: ghost)
            GhostMemorySection(ghostName: ghost)

            Section {
                if GhostLayout.loadDefault(ghost, defaults: GhostFactory.sharedDefaults) != nil {
                    Button("Reset to \(ghost)'s Own Layout") { resetLayout() }
                }
                if let url = layoutExportURL {
                    ShareLink(item: url, preview: SharePreview("\(ghost)'s widget layout")) {
                        Label("Export Widget Layout", systemImage: "square.and.arrow.up")
                    }
                }
            } header: {
                Text("Widget Layout")
            } footer: {
                Text("Its characters, balloons and choice menu on the widget, set in the Widget Editor. Export shares it as widget_layout.json, for another ghost or device (Widget Editor > Import Layout); ghost makers can ship it in a ghost's ghost/master folder.")
            }

            if !GhostFactory.isDefaultGhost(ghost) {
                Section {
                    Button("Delete \(ghost)", role: .destructive) { confirmDelete = true }
                        .frame(maxWidth: .infinity)
                        .disabled(translator.isTranslating)
                }
            }
        }
        .navigationTitle(ghost)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .alert("Delete \(ghost)?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                if desk.contains(ghost) {
                    // On the stage it says its farewell first (OnVanishSelected), as on a desktop
                    closeLibrary()
                    Task { await desk.vanish(ghost) }
                } else {
                    GhostLibrary.delete(ghost)
                    onDeleted()
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text(desk.contains(ghost) ? "It says goodbye on the stage, then its files, layout and what it remembers are removed. This can't be undone."
                                      : "Its files, layout and what it remembers are removed. This can't be undone.")
        }
    }

    private func load() {
        shells = GhostLibrary.shells(of: ghost)
        shell = GhostLibrary.shell(of: ghost)
        widgetGhost = GhostLibrary.widgetGhost
        layoutExportURL = GhostLibrary.layoutExport(ghost)
    }

    /// Saved at once, as the stage's menu does: a ghost on the stage changes into it there too
    private func setShell(_ name: String) {
        shell = name
        if let model = desk.models[ghost] { model.changeShell(name) } else { GhostLibrary.setShell(name, for: ghost) }
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func resetLayout() {
        guard let packaged = GhostLayout.loadDefault(ghost, defaults: GhostFactory.sharedDefaults) else { return }
        GhostLayout.save(packaged, for: ghost, defaults: GhostFactory.sharedDefaults)
        layoutExportURL = GhostLibrary.layoutExport(ghost)
        WidgetCenter.shared.reloadAllTimelines()
        // The stage's balloons follow the widget's unless the ghost has its own there
        if desk.contains(ghost) { Task { await desk.restart(ghost) } }
    }
}

/// What the library does to ghosts, shared with the Widget Editor
@MainActor
enum GhostLibrary {
    private static var defaults: UserDefaults? { GhostFactory.sharedDefaults }

    /// The ghost the widget shows when a widget hasn't been set to another one in Edit Widget
    static var widgetGhost: String { GhostFactory.normalize(defaults?.string(forKey: "activeGhost") ?? GhostFactory.defaultGhostName) }

    /// Makes `ghost` the widget's: it starts a fresh round, in its own layout (one made for it, if it had none yet)
    static func showOnWidget(_ ghost: String) {
        guard let defaults else { return }
        if GhostLayout.load(ghost, defaults: defaults) == nil {
            GhostLayout.save(GhostLayout.starting(for: ghost, defaults: defaults), for: ghost, defaults: defaults)
        }
        defaults.set(ghost, forKey: "activeGhost")
        BundledGhosts.clearWidgetSequence(defaults)
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func shells(of ghost: String) -> [String] {
        guard let g = GhostFactory.containerURL else { return ["master"] }
        let found = ((try? FileManager.default.contentsOfDirectory(atPath: g.appendingPathComponent("Ghosts/\(ghost)/shells").path)) ?? [])
            .filter { !$0.hasPrefix(".") && $0 != "master" }.sorted()
        return ["master"] + found
    }

    static func shell(of ghost: String) -> String {
        (defaults?.dictionary(forKey: "ghostShellMap") as? [String: String])?[GhostFactory.normalize(ghost)] ?? "master"
    }

    /// The ghost's English edition (GhostEngineSession.hasEnglishEdition), if it has one: who translated it
    static func englishEdition(of ghost: String) -> (translator: String?, version: String?)? {
        guard let g = GhostFactory.containerURL,
              let text = try? String(contentsOf: g.appendingPathComponent("Ghosts/\(GhostFactory.normalize(ghost))/\(GhostEngineSession.editionFile)"), encoding: .utf8)
        else { return nil }
        let info = GhostEngineSession.editionInfo(text)
        return (info.translator, info.version)
    }

    /// The same map the stage's menu writes (StageModel.changeShell) and the widget reads
    static func setShell(_ shell: String, for ghost: String) {
        var map = defaults?.dictionary(forKey: "ghostShellMap") as? [String: String] ?? [:]
        map[GhostFactory.normalize(ghost)] = shell
        defaults?.set(map, forKey: "ghostShellMap")
    }

    /// Its main character's default surface, small
    static func picture(of ghost: String) -> UIImage? {
        let shell = shell(of: ghost)
        let image = GhostFactory.getGhost(name: ghost).getSurface(name: "surface0", shell: shell, groupURL: GhostFactory.containerURL, bundle: Bundle.main)
        guard let image, image.size.height > 0 else { return image }
        return image.preparingThumbnail(of: CGSize(width: 88 * image.size.width / image.size.height, height: 88)) ?? image
    }

    /// Its widget layout as widget_layout.json in a temporary folder, for sharing
    static func layoutExport(_ ghost: String) -> URL? {
        let layout = GhostLayout.load(ghost, defaults: defaults) ?? GhostLayout.starting(for: ghost, defaults: defaults)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Layouts/\(GhostFactory.folderSafeName(ghost))")
        let url = dir.appendingPathComponent(GhostLayout.widgetLayoutFile)
        guard let data = GhostLayout.json(layout),
              (try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)) != nil,
              (try? data.write(to: url)) != nil else { return nil }
        return url
    }

    /// Deletes an imported ghost (bundled ones can't be: they'd be reinstalled on the next launch): its files, and
    /// everything kept under its name. The widget's ghost goes back to the default one if it was this.
    static func delete(_ deleted: String) {
        guard !GhostFactory.isDefaultGhost(deleted), let defaults else { return }
        if let g = GhostFactory.containerURL { try? FileManager.default.removeItem(at: g.appendingPathComponent("Ghosts/\(deleted)")) }
        // Before it leaves installedGhosts, which decides how its name is read (GhostFactory.normalize)
        for key in [GhostLayout.storageKey(deleted), GhostLayout.defaultStorageKey(deleted), GhostLayout.bundledBalloonKey(deleted),
                    GhostEngineSession.offKey(deleted), GhostEngineSession.crashedKey(deleted), GhostEngineSession.runningKey(deleted),
                    GhostEngineSession.quietKey(deleted), StageBalloonStyle.choiceKey(deleted)] {
            defaults.removeObject(forKey: key)
        }
        let playback = ["widgetBatch", "widgetBatchStart", "widgetAdvanceRequested", "widgetCharBEntered", "widgetLastHourly",
                        "widgetTouch", "widgetChoice", "firstBootPlayed"]
        for base in playback { defaults.removeObject(forKey: "\(base).\(deleted)") }
        GhostMemory.forget(deleted, defaults: defaults)
        var shellMap = defaults.dictionary(forKey: "ghostShellMap") as? [String: String] ?? [:]
        shellMap[deleted] = nil
        defaults.set(shellMap, forKey: "ghostShellMap")
        GhostTranslator.forget(ghostName: deleted)
        var installed = defaults.stringArray(forKey: "installedGhosts") ?? []
        installed.removeAll { $0 == deleted }
        defaults.set(installed, forKey: "installedGhosts")
        if defaults.string(forKey: "activeGhost") == deleted {
            defaults.set(GhostFactory.defaultGhostName, forKey: "activeGhost")
            BundledGhosts.clearWidgetSequence(defaults)
        }
        // Widgets set to it in Edit Widget go back to the app's ghost
        WidgetCenter.shared.reloadAllTimelines()
    }
}
/// Translation status and Translate button for one ghost. Observes the translator itself so progress shows live.
struct TranslationControls: View {
    @ObservedObject var translator: GhostTranslator
    let ghostName: String
    let groupURL: URL?
    let onTranslate: () -> Void

    var body: some View {
        let translated = GhostTranslator.isTranslated(ghostName: ghostName, groupURL: groupURL)
        let inProgress = GhostTranslator.isInProgress(ghostName: ghostName)
        if let edition = GhostLibrary.englishEdition(of: ghostName) {
            // Translated by hand: nothing for the translator to do
            Text("English edition included\(edition.translator.map { ", translated by \($0)" } ?? ""). With English applied (Settings > Language), \(ghostName) speaks it everywhere, on the stage and the widget.")
                .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
        } else if translator.isTranslating {
            VStack(alignment: .leading) {
                ProgressView(value: translator.progress)
                Text(translator.status).font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Button("Stop Translating", role: .destructive) { translator.stop() }
        } else {
            Text(inProgress && translated ? "Partly translated: the random talk is in English already; resume to finish the rest."
                 : inProgress ? "Partly translated; resume to finish." : translated ? "Translated." : "Not translated yet; shows the original.")
                .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            // Lines the ghost's own engine said that aren't in English yet (EngineTranslation)
            let pending = EngineTranslation.pending(ghost: ghostName, groupURL: groupURL).count
            if translated && pending > 0 {
                Text("\(pending) new phrases from \(ghostName)'s engine to translate; until then the widget plays translated lines in their place.")
                    .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if !translator.status.isEmpty {
                Text(translator.status).font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            // Thanks to the cache, running again continues an unfinished translation or fills in anything new
            Button(inProgress ? "Resume Translation" : translated ? "Update Translation" : "Translate \(ghostName)", action: onTranslate)
        }
    }
}

/// What the selected ghost remembers (GhostMemory, kept by the widget), and a button to make it forget.
/// Whether the ghost runs on its own engine (GhostEngineSession): which engine, a switch to turn it off, and a notice
/// when the crash guard turned it off. Changes reach the widget straight away.
struct GhostEngineSection: View {
    let ghostName: String
    @State private var engine: String?
    @State private var on = true
    @State private var crashed = false

    var body: some View {
        if let engine {
            Section(header: Text("Engine"), footer: Text(on
                ? "\(ghostName) runs on \(engine), its own engine, so the widget plays what it really says, following its own logic and remembering what it remembers. Off: the lines read from its dictionary when it was imported."
                : "\(ghostName) plays the lines read from its dictionary when it was imported.")) {
                Toggle("Use \(ghostName)'s Own Engine", isOn: $on)
                    .onChange(of: on) { _, value in
                        // Also changes when another ghost is shown: only a real change is saved
                        let defaults = GhostFactory.sharedDefaults
                        guard (defaults?.bool(forKey: GhostEngineSession.offKey(ghostName)) ?? false) == value else { return }
                        defaults?.set(!value, forKey: GhostEngineSession.offKey(ghostName))
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                if crashed && on {
                    Text("\(engine) stopped unexpectedly while running \(ghostName), so it's playing its imported lines for now.")
                        .font(.caption).foregroundColor(.orange)
                    Button("Try the Engine Again") {
                        GhostFactory.sharedDefaults?.removeObject(forKey: GhostEngineSession.crashedKey(ghostName))
                        crashed = false
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                }
            }
            .onChange(of: ghostName) { reload() }
        } else {
            Section(header: Text("Engine"), footer: Text("Ghosts written for Kawari 8, Satori or YAYA run on their own engine once imported (ghosts imported before this version need importing again). Older Kawari 7 ghosts aren't supported yet.")) {
                Text("\(ghostName) plays the lines read from its dictionary.").foregroundColor(.secondary)
            }
            .onAppear { reload() }
            .onChange(of: ghostName) { reload() }
        }
    }

    private func reload() {
        let defaults = GhostFactory.sharedDefaults
        engine = GhostEngineSession.engineName(for: ghostName)
        on = !(defaults?.bool(forKey: GhostEngineSession.offKey(ghostName)) ?? false)
        // Also notices a crash on the widget's last run
        _ = GhostEngineSession.isActive(ghostName, defaults: defaults)
        crashed = defaults?.bool(forKey: GhostEngineSession.crashedKey(ghostName)) ?? false
    }
}

struct GhostMemorySection: View {
    let ghostName: String
    @State private var memory: GhostMemory?
    @State private var confirmForget = false

    var body: some View {
        Section(header: Text("Memory"), footer: Text("Ghosts remember when they met you, how much they've talked and how often you've tapped them, and some ghosts bring it up. Forgetting starts this ghost over as if you'd just met.")) {
            if let memory {
                LabeledContent("Met", value: memory.firstMet.formatted(date: .abbreviated, time: .omitted))
                LabeledContent("Topics Talked", value: "\(memory.topics)")
                LabeledContent("Taps", value: "\(memory.totalTouches)")
                // Ghosts with their own logic keep notes too (flags, counters, how much they like you)
                if !memory.variables.isEmpty { LabeledContent("Ghost's Own Notes", value: "\(memory.variables.count)") }
                Button("Make \(ghostName) Forget", role: .destructive) { confirmForget = true }
            } else {
                Text("\(ghostName) hasn't been on a widget yet.").foregroundColor(.secondary)
            }
        }
        .onAppear { reload() }
        .onChange(of: ghostName) { reload() }
        .alert("Forget Everything?", isPresented: $confirmForget) {
            Button("Forget", role: .destructive) { GhostMemory.forget(ghostName); reload() }
            Button("Cancel", role: .cancel) { }
        } message: { Text("\(ghostName) will forget when you met, how much you've talked, every tap and its own notes.") }
    }

    private func reload() {
        let remembers = GhostFactory.sharedDefaults?.data(forKey: GhostMemory.key(ghostName)) != nil
        memory = remembers ? GhostMemory.load(ghostName) : nil
    }
}




