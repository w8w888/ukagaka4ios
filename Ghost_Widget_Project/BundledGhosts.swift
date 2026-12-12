import Foundation
import Combine
import WidgetKit

/// Installs the ghosts bundled with the app (Mr. Beaver, Nini-tan, Mayura) when they're missing or an importer fix
/// needs them reinstalled, and in Debug builds the test ghosts (`test_*.nar`). Runs once at launch, before the stage
/// opens; Settings shows its progress (`importer.isInstallingDefaults`) and refreshes when `revision` changes.
@MainActor
final class BundledGhosts: ObservableObject {
    static let shared = BundledGhosts()

    /// Shared with Settings, so its spinner follows these installs
    let importer = GhostImporter()
    /// Goes up each time an install finishes
    @Published private(set) var revision = 0
    /// While the installs run (a ghost can be half there: its dialogue in place before its shell)
    @Published private(set) var isInstalling = false
    private let defaults = GhostFactory.sharedDefaults!
    private let groupURL = GhostFactory.containerURL

    /// Bundled default packages: (ghost .nar, shell-pack .nar, name to install the ghost as)
    /// Shell packs are optional: a ghost's own package already has its master shell.
    private let defaultPackages: [(ghost: String, shells: String?, name: String)] = [
        ("beaver_ghost", nil, "Mr. Beaver"),
        ("ninitan_ghost", "ninitan_shells", "Nini-tan"),
        ("mayura_ghost", "mayura_shells", "Mayura")
    ]

    /// Bump this to force the defaults to be re-installed on next launch (e.g. after an importer fix).
    /// 3: fixed .pna masking and Kawari dialogue parsing (Mayura).
    /// 4: zero-padded surface file names (haekake, hetasakura2).
    /// 5: dictionary entries saved for ${entry} words; talk taken from the "sentence" entry.
    /// 6: per-hour greeting / time-signal lines (events.json); bracket-aware $(...) stripping.
    /// 7: tap reactions (touch.json) and shell hit regions (collisions.json).
    /// 8: lines saved as turns in speaking order.
    /// 9: bundled balloons installed (Mayura's wiz).
    /// 10: event entries found through $(entry ...) and chains of $(if ...).
    /// 11: choice menus (choices.json); bundled balloon recorded per ghost.
    /// 12: Mr. Beaver, the tutorial ghost; first-boot introductions (events "firstboot").
    /// 13: ghosts' own default layouts (widget_layout.json); Mr. Beaver's dam puns.
    /// 14: Mr. Beaver's lines about what he remembers (${memory.…}).
    /// 15: ghosts' own variables kept ([SET:]/[CALC:] markers) and lines that depend on them (`when`).
    /// 16: Kawari 7 ghosts (Nini-tan, Mayura) kept with their engine files, converted for Kawari 8.
    /// 17: shells keep their animations for the stage (seriko.json).
    static let defaultsInstallVersion = 17

    /// Bump to reinstall Mr. Beaver alone (his dialogue changed), leaving the other bundled ghosts and what their
    /// engines remember as they are.
    /// 1: tips for the app's new layout (Ghosts, Widget, Settings; Save to Widget).
    static let beaverVersion = 1
    static let beaverVersionKey = "beaverInstallVersion"

    /// Bump to import the bundled shell packs again: their shells are replaced, while the ghosts and what their
    /// engines remember are kept (a full reinstall, `defaultsInstallVersion`, starts those over).
    /// 1: animations' options (exclusive) and the oldest shells' animation files (surfaceNa.txt: Mayura's gizaroku,
    ///    Nini-tan's 4Dsakura) kept for the stage.
    /// 2: surface aliases (aliases.json: Nini-tan's hetasakura shells).
    /// 3: shells keep their descript.txt (the stage's dress-up and default surfaces), background animations.
    /// 4: surfaces' own balloon offsets (seriko.json), for the stage's balloons beside their characters.
    /// 5: animations' base frames that show on their own drawn into the widget's surfaces (Nini-tan's 4Dsakura, Mayura's
    ///    anime_m).
    static let shellPacksVersion = 5
    static let shellPacksVersionKey = "shellPacksVersion"

    /// Records the test ghosts already installed (file names), so each is installed once
    static let installedTestGhostsKey = "installedTestGhosts"
    /// The `testGhostsVersion` they were installed at
    static let testGhostsVersionKey = "installedTestGhostsVersion"
    /// Bump to reinstall every test ghost after an importer fix (replacing the installed copies).
    /// 2: archives with Windows paths (Quiet conversation over tea's shell, balloons).
    /// 3: shells drawn with always/runonce animations (balloons).
    /// 4: shells keep their animations for the stage (seriko.json).
    /// 5: polygon and image hit regions (collisionex) kept for the stage.
    /// 6: animations' options (exclusive) kept for the stage.
    /// 7: surface aliases (Toxic Waltz, BTH4th).
    /// 8: dress-up parts worn by default drawn in (Sweet Dreams' bangs and freckles); `background` animations drawn
    ///    behind the surface (her hair at the back and wings were drawn over her).
    /// 9: shells keep their descript.txt, for the stage's dress-up.
    /// 10: surfaces' own balloon offsets kept for the stage; their balloons' scroll arrows (arrow0, arrow1).
    /// 11: Kawari 7 conversion 2 (alto, Yohko: every line loads). Installed ghosts are converted again when loaded too.
    /// 12: converted lines: Kawari's encrypted dictionaries read (Toxic Waltz), talk pools by mode, Satori's random
    ///     numbers, replace.txt / replace_after.txt, header conditions and date-built jumps (1st-innerport).
    /// 13: Satori's follow-up talks (＄次から（n）回目のトーク: 1st-innerport's stories continued) and jumps built from the
    ///     ghost's own variables.
    /// 14: lines for characters beyond the main two (\p[2] and up) kept.
    /// 15: animations' base frames that show on their own drawn into the widget's surfaces (Toxic Waltz, Yohko).
    /// 16: ghosts nested a few folders down in their archive (Elsen's repository zip).
    /// 17: YAYA lines without closing quotes, engine-only %(…) embeds, emergency dictionaries or wordless scraps.
    static let testGhostsVersion = 17

    /// Installs what's missing; does nothing while already running
    func installIfNeeded() async {
        guard !isInstalling else { return }
        isInstalling = true
        defer { isInstalling = false }
        if defaults.integer(forKey: "defaultsInstallVersion") < Self.defaultsInstallVersion { await installDefaults() }
        else {
            if defaults.integer(forKey: Self.shellPacksVersionKey) < Self.shellPacksVersion { await installShellPacks() }
            if defaults.integer(forKey: Self.beaverVersionKey) < Self.beaverVersion { await installDefaults(only: WelcomeTour.beaver) }
        }
        #if DEBUG
        await installTestGhosts()
        #endif
    }

    /// - Parameter only: one bundled ghost to reinstall (by name), else all of them
    private func installDefaults(only: String? = nil) async {
        importer.isInstallingDefaults = true
        var allSucceeded = true
        for pkg in defaultPackages where only == nil || pkg.name == only {
            // Release builds leave out every package but Mr. Beaver's: a missing one isn't a failed install
            guard let ghostURL = Bundle.main.url(forResource: pkg.ghost, withExtension: "nar") else { continue }
            // Replace any copy installed by an older version so importer fixes take effect. The old copy is set
            // aside rather than deleted, so what the user added to it can be brought back
            let dir = groupURL?.appendingPathComponent("Ghosts/\(pkg.name)")
            var previous: URL?
            if let dir = dir, FileManager.default.fileExists(atPath: dir.path) {
                let aside = FileManager.default.temporaryDirectory.appendingPathComponent("reinstall-\(UUID().uuidString)")
                if (try? FileManager.default.moveItem(at: dir, to: aside)) != nil { previous = aside } else { try? FileManager.default.removeItem(at: dir) }
            }
            let ghostResp = await importer.importFile(url: ghostURL, targetGhost: pkg.name, overrideName: pkg.name)
            guard ghostResp != nil, let dir = dir else {
                // Keep the old copy rather than leave the ghost missing; the install is tried again next launch
                if let old = previous, let dir = dir, !FileManager.default.fileExists(atPath: dir.path) { try? FileManager.default.moveItem(at: old, to: dir) }
                allSucceeded = false
                continue
            }
            if let shells = pkg.shells, let shellURL = Bundle.main.url(forResource: shells, withExtension: "nar") {
                if await importer.importFile(url: shellURL, targetGhost: pkg.name, followAccept: false) == nil { allSucceeded = false }
            }
            if let old = previous {
                Self.restoreUserAdditions(from: old, to: dir, ghost: pkg.name)
                try? FileManager.default.removeItem(at: old)
            }
        }
        // Only record success, so a failed install is retried on next launch
        if allSucceeded {
            if only == nil {
                defaults.set(Self.defaultsInstallVersion, forKey: "defaultsInstallVersion")
                defaults.set(Self.shellPacksVersion, forKey: Self.shellPacksVersionKey)
            }
            defaults.set(Self.beaverVersion, forKey: Self.beaverVersionKey)
        }
        Self.clearWidgetSequence(defaults)
        WidgetCenter.shared.reloadAllTimelines()
        importer.isInstallingDefaults = false
        revision += 1
    }

    /// Imports the bundled shell packs again over the installed ghosts (see `shellPacksVersion`)
    private func installShellPacks() async {
        importer.isInstallingDefaults = true
        var allSucceeded = true
        for pkg in defaultPackages {
            guard let shells = pkg.shells, GhostFactory.isInstalled(pkg.name),
                  let shellURL = Bundle.main.url(forResource: shells, withExtension: "nar") else { continue }
            if await importer.importFile(url: shellURL, targetGhost: pkg.name, followAccept: false) == nil { allSucceeded = false }
        }
        if allSucceeded { defaults.set(Self.shellPacksVersion, forKey: Self.shellPacksVersionKey) }
        importer.isInstallingDefaults = false
        revision += 1
    }

    /// Debug builds: installs the test ghosts bundled as `test_*.nar` (Ghost_Widget_Project/TestGhosts, see todo.md),
    /// each once, so the engines can be tried on a device without importing them by hand. Files added later are
    /// installed on the next launch; a test ghost deleted in the app stays deleted until `testGhostsVersion` goes up,
    /// which installs them all again.
    private func installTestGhosts() async {
        // A new version installs them all again, over the old copies
        let current = defaults.integer(forKey: Self.testGhostsVersionKey) == Self.testGhostsVersion
        let done = current ? Set(defaults.stringArray(forKey: Self.installedTestGhostsKey) ?? []) : []
        let nars = (Bundle.main.urls(forResourcesWithExtension: "nar", subdirectory: nil) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("test_") && !done.contains($0.lastPathComponent) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard !nars.isEmpty else { defaults.set(Self.testGhostsVersion, forKey: Self.testGhostsVersionKey); return }
        importer.isInstallingDefaults = true
        var installed = done
        let target = defaults.string(forKey: "activeGhost") ?? GhostFactory.defaultGhostName
        for nar in nars {
            if await importer.importFile(url: nar, targetGhost: target, skipIfExists: current, replaceExisting: !current) != nil {
                installed.insert(nar.lastPathComponent)
            }
        }
        defaults.set(installed.sorted(), forKey: Self.installedTestGhostsKey)
        defaults.set(Self.testGhostsVersion, forKey: Self.testGhostsVersionKey)
        WidgetCenter.shared.reloadAllTimelines()
        importer.isInstallingDefaults = false
        revision += 1
    }

    /// After a bundled ghost is reinstalled: brings back what the user added to the old copy, the shells they
    /// imported into it and its English translation
    static func restoreUserAdditions(from old: URL, to dir: URL, ghost: String) {
        let fm = FileManager.default
        let oldShells = old.appendingPathComponent("shells"), newShells = dir.appendingPathComponent("shells")
        for shell in (try? fm.contentsOfDirectory(atPath: oldShells.path)) ?? [] where !shell.hasPrefix(".") {
            // Shells that came with the package were just installed fresh
            if fm.fileExists(atPath: newShells.appendingPathComponent(shell).path) { continue }
            try? fm.moveItem(at: oldShells.appendingPathComponent(shell), to: newShells.appendingPathComponent(shell))
        }
        let translations = ((try? fm.contentsOfDirectory(atPath: old.path)) ?? []).filter { $0.hasSuffix(".en.json") }
        for file in translations {
            try? fm.removeItem(at: dir.appendingPathComponent(file))
            try? fm.moveItem(at: old.appendingPathComponent(file), to: dir.appendingPathComponent(file))
        }
        // It was made from the old dialogue
        if !translations.isEmpty { GhostTranslator.markOutdated(ghostName: ghost) }
    }

    /// Makes every widget start a fresh round on its next reload (see WidgetEditor.clearWidgetSequence)
    static func clearWidgetSequence(_ defaults: UserDefaults) {
        let prefixes = ["widgetBatch", "widgetAdvanceRequested", "widgetCharBEntered", "widgetLastHourly", "widgetTouch", "widgetChoice"]
        for k in defaults.dictionaryRepresentation().keys where prefixes.contains(where: { k.hasPrefix($0) }) { defaults.removeObject(forKey: k) }
        for k in ["activeSequence", "activeSurfA", "activeSurfB", "activeShowCharB"] { defaults.removeObject(forKey: k) }
    }
}
