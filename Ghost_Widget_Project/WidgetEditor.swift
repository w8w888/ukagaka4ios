import SwiftUI
import WidgetKit
import PhotosUI
import UniformTypeIdentifiers
import Combine
import CoreGraphics
import Translation
#if canImport(ZIPFoundation)
import ZIPFoundation
#endif

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(.sRGB, red: Double(r)/255, green: Double(g)/255, blue: Double(b)/255, opacity: Double(a)/255)
    }
    func toHex() -> String {
        let uiColor = UIColor(self)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        uiColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let rgb: Int = (Int)(red * 255)<<16 | (Int)(green * 255)<<8 | (Int)(blue * 255)<<0
        return String(format: "#%06X", rgb)
    }
}

extension UTType { static var nar: UTType { UTType("jp.ukagaka.nar") ?? UTType(filenameExtension: "nar") ?? .archive } }

/// Shows a spinner while the bundled ghosts install, then `content`. It observes the importer itself
/// so it updates even on a page that's already open (the page stayed on the spinner until tapped).
private struct WhenDefaultsInstalled<Content: View>: View {
    @ObservedObject var importer: GhostImporter
    @ViewBuilder var content: () -> Content

    var body: some View {
        if importer.isInstallingDefaults {
            ProgressView("Installing Default Ghosts...")
        } else {
            content()
        }
    }
}

/// The widget's editor (App_Layout_Plan.md, L3), opened from the stage's menu: which ghost the widget shows and how
/// it looks and plays, with a live preview of the widget at the top. Everything here is a draft until Save to Widget,
/// since widget reloads are budgeted and dragging things in the preview makes many small changes. Ghosts themselves
/// (importing, shells, translation, engines, memory) are in the Ghost Library; you and the app in App Settings.
struct WidgetEditor: View {
    let defaults = GhostFactory.sharedDefaults!
    let groupGroup = GhostFactory.containerURL
    
    @State private var activeGhost: String = GhostFactory.defaultGhostName
    @State private var availableGhosts: [String] = GhostFactory.defaultGhostNames
    @State private var activeShell: String = "master"
    @State private var availableShells: [String] = ["master"]
    
    @State private var showConfirmReset = false
    /// Import Layout (a widget_layout.json)
    @State private var showLayoutImporter = false
    /// Done with changes not saved: discard them?
    @State private var confirmDiscard = false
    /// The draft as last loaded or saved, to tell whether there's anything to save
    @State private var saved: Draft?
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showBalloonFileImporter = false
    @State private var availableBalloons: [String] = []
    /// The settings being edited (saved by Save to Widget): the active ghost's layout, how the widget plays, and its background
    @State private var layoutSettings = LayoutSettings()
    @State private var behavior = BehaviorSettings()
    @State private var backgroundSettings = BackgroundSettings()
    // Legacy balloon per character; "None" = drawn bubble
    // Choice menu (Balloons > Choice Menu); see ChoiceMenuLayout
    @StateObject private var balloonImporter: BalloonImporter
    @StateObject private var importer: GhostImporter
    
    let stackOrders = ["A over B", "B over A"]
    let masterOrders = ["Bubbles over Characters", "Characters over Bubbles"]

    /// "image" (the meadow, or the user's photo with useCustomBg), "color", "none" or "glass" (experimental)
    @State private var selectedBgImage: PhotosPickerItem? = nil
            @State private var savedPreset: String = ""
    @State private var presets: [String] = []

    @State private var previewImageA: UIImage? = nil
    @State private var previewImageB: UIImage? = nil
    @State private var previewConvo: GhostConversation? = nil
    /// Which line the preview shows: Next Line steps through them, Longest Line picks the longest first page
    @State private var previewLineIndex = 0
    /// The settings pages open in the NavigationStack, from the top
    @State private var navPath: [SettingsPage] = []
    /// Layouts of ghosts switched away from since the last save (saved then)
    @State private var pendingLayouts: [String: [String: Any]] = [:]
    /// The layout on screen as a widget_layout.json, for Export Layout (rewritten whenever it changes)
    @State private var layoutExportURL: URL?
    /// What happened to the last layout imported
    @State private var layoutImportMessage: String?
    /// A shell just imported, and its ghost: selected whenever that ghost's shells are listed, until it's saved
    /// (the shell lists are refreshed more than once after an import, and would otherwise go back to the saved shell)
    @State private var shellToSelect: (ghost: String, shell: String)?
    /// Each bubble's frame at Bubble X/Y 0, 0, measured by the preview (see bubbleLimits)
    @State private var bubbleAnchors: [String: CGRect] = [:]
    @State private var previewLongest = false
    @State private var customBgTempImage: UIImage? = nil
    /// What the preview's background and line were last loaded from (see updatePreview)
    @State private var previewBackgroundSource = ""
    @State private var previewLineSource = ""

    /// Everything Save to Widget saves
    private struct Draft: Equatable {
        var ghost: String
        var layout: LayoutSettings
        var behavior: BehaviorSettings
        var background: BackgroundSettings
        var switched: Bool
    }
    private var draft: Draft {
        Draft(ghost: activeGhost, layout: layoutSettings, behavior: behavior, background: backgroundSettings, switched: !pendingLayouts.isEmpty)
    }
    private var hasChanges: Bool { saved.map { $0 != draft } ?? false }

    /// Called after Reset Widget; the stage gives this view a new identity so all @State returns to its defaults.
    private let onReset: () -> Void
    /// Closes the editor (it opens over the stage); nil hides the Done button
    private let onClose: (() -> Void)?
    /// After Save to Widget (the stage's balloons follow the widget's)
    private let onSave: () -> Void
    @ObservedObject private var bundled = BundledGhosts.shared

    init(onReset: @escaping () -> Void = {}, onClose: (() -> Void)? = nil, onSave: @escaping () -> Void = {}) {
        self.onReset = onReset
        self.onClose = onClose
        self.onSave = onSave
        // The bundled ghosts' installer's, so the Ghosts page's spinner follows those installs
        _importer = StateObject(wrappedValue: BundledGhosts.shared.importer)
        _balloonImporter = StateObject(wrappedValue: BalloonImporter())
    }

    private func appGroupImageURL() -> URL? { groupGroup?.appendingPathComponent("customBg.png") }
    
    /// Older versions copied the full-size default background into the app group as defaultBg.png for the widget
    /// to load. The widget now uses its own copy, so the old file is only taking up space.
    private func removeLegacyDefaultBackground() {
        if let url = groupGroup?.appendingPathComponent("defaultBg.png") { try? FileManager.default.removeItem(at: url) }
    }

    private func cropAndDownsampleForPreview(_ image: UIImage) -> UIImage {
        let size = previewSize
        let aspectWidth = size.width / image.size.width
        let aspectHeight = size.height / image.size.height
        let scale = max(aspectWidth, aspectHeight)

        let scaledImageSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0 // keep it unscaled
        
        // Let's actually center the crop correctly for an aspect FILL
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { _ in
            let xOffset = (size.width - scaledImageSize.width) / 2.0
            let yOffset = (size.height - scaledImageSize.height) / 2.0
            image.draw(in: CGRect(x: xOffset, y: yOffset, width: scaledImageSize.width, height: scaledImageSize.height))
        }
    }

    /// The large widget's size on this device
    private var previewSize: CGSize {
        let screen = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen.bounds.size }.first ?? CGSize(width: 393, height: 852)
        return PreviewWidget.largeWidgetSize(screen: screen)
    }
    /// Bubble X/Y limits: about a widget's width/height either way, so a bubble can't be lost far off screen
    static let bubbleXRange: ClosedRange<Double> = -300...300
    static let bubbleYRange: ClosedRange<Double> = -380...380

    // Editing in the preview (the same as moving the matching sliders)

    /// "11 PM" / "7 AM" style label for an hour of the day, in the user's locale
    private func hourLabel(_ hour: Int) -> String {
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }

    /// A slider range that's never empty
    private func sliderRange(_ lower: Double, _ upper: Double) -> ClosedRange<Double> { lower < upper ? lower...upper : lower...(lower + 1) }

    /// Where a character's sliders can go: X/Y keep it inside the widget at its scale, and the scale stops where it fits
    private func characterLimits(_ c: String) -> (x: ClosedRange<Double>, y: ClosedRange<Double>, maxScale: Double) {
        let image = c == "A" ? previewImageA : previewImageB
        let r = PreviewWidget.characterRange(c, scale: c == "A" ? layoutSettings.charAScale : layoutSettings.charBScale, image: image, widget: previewSize)
        return (sliderRange(r.x.lowerBound, r.x.upperBound), sliderRange(r.y.lowerBound, r.y.upperBound),
                max(PreviewWidget.characterMaxScale(c, image: image, widget: previewSize), 0.2))
    }

    /// Pulls a character back inside the widget after its scale changed
    private func keepCharacterInside(_ c: String) {
        let l = characterLimits(c)
        if c == "A" {
            layoutSettings.charAx = min(max(layoutSettings.charAx, l.x.lowerBound), l.x.upperBound); layoutSettings.charAy = min(max(layoutSettings.charAy, l.y.lowerBound), l.y.upperBound)
        } else {
            layoutSettings.charBx = min(max(layoutSettings.charBx, l.x.lowerBound), l.x.upperBound); layoutSettings.charBy = min(max(layoutSettings.charBy, l.y.lowerBound), l.y.upperBound)
        }
    }

    /// Where a bubble's sliders can go, from its size as measured in the preview: X/Y keep it inside the widget, and
    /// max width/height and balloon size stop where it would reach the right edge and the bottom (A) or top (B)
    private func bubbleLimits(_ c: String) -> (x: ClosedRange<Double>, y: ClosedRange<Double>, maxWidth: Double, maxHeight: Double, maxScale: Double) {
        guard let f = bubbleAnchors[c] else { return (Self.bubbleXRange, Self.bubbleYRange, 350, 400, 1.5) }
        let width = Double(previewSize.width), height = Double(previewSize.height)
        let x = sliderRange(-Double(f.minX), width - Double(f.maxX)), y = sliderRange(-Double(f.minY), height - Double(f.maxY))
        let current = f.offsetBy(dx: c == "A" ? layoutSettings.bubbleAx : layoutSettings.bubbleBx, dy: c == "A" ? layoutSettings.bubbleAy : layoutSettings.bubbleBy)
        let roomX = width - Double(current.minX), roomY = c == "A" ? height - Double(current.minY) : Double(current.maxY)
        var maxScale = 1.5
        if let image = BalloonManager.shared.getBalloonImage(name: c == "A" ? layoutSettings.activeBalloonA : layoutSettings.activeBalloonB, character: c), image.size.width > 0, image.size.height > 0 {
            maxScale = min(1.5, roomX / Double(image.size.width), roomY / Double(image.size.height))
        }
        return (x, y, min(350, roomX), min(400, roomY), maxScale)
    }

    /// Opens the settings page of the tapped part ("bubbleA", "bubbleB", "charA", "charB")
    private func previewSelected(_ part: String) {
        let pages: [String: SettingsPage] = ["bubbleA": .balloonA, "bubbleB": .balloonB, "charA": .characterA, "charB": .characterB, "menu": .menu]
        guard let page = pages[part], navPath.last != page else { return }
        // A balloon's page opens under Balloons, so Back goes there as if it had been reached from it
        navPath = [SettingsPage.balloonA, .balloonB, .menu].contains(page) ? [.balloons, page] : [page]
    }

    /// Moves a bubble dragged in the preview by `distance`
    private func moveBubble(_ character: String, _ distance: CGSize) {
        let a = character == "A"
        let x = min(max(((a ? layoutSettings.bubbleAx : layoutSettings.bubbleBx) + Double(distance.width)).rounded(), Self.bubbleXRange.lowerBound), Self.bubbleXRange.upperBound)
        let y = min(max(((a ? layoutSettings.bubbleAy : layoutSettings.bubbleBy) + Double(distance.height)).rounded(), Self.bubbleYRange.lowerBound), Self.bubbleYRange.upperBound)
        if a { layoutSettings.bubbleAx = x; layoutSettings.bubbleAy = y } else { layoutSettings.bubbleBx = x; layoutSettings.bubbleBy = y }
    }

    /// A bubble resized in the preview: max size for a drawn or stretched bubble, size for a balloon kept in shape
    private func resizeBubble(_ character: String, _ maxWidth: Double, _ maxHeight: Double, _ scale: Double) {
        if character == "A" {
            layoutSettings.bubbleMaxWidthA = maxWidth.rounded(); layoutSettings.bubbleMaxHeightA = maxHeight.rounded(); layoutSettings.balloonScaleA = (scale * 100).rounded() / 100
        } else {
            layoutSettings.bubbleMaxWidthB = maxWidth.rounded(); layoutSettings.bubbleMaxHeightB = maxHeight.rounded(); layoutSettings.balloonScaleB = (scale * 100).rounded() / 100
        }
    }

    /// A character resized in the preview: its new scale and position (kept inside the widget)
    private func resizeCharacter(_ character: String, _ scale: Double, _ x: Double, _ y: Double) {
        let s = (scale * 100).rounded() / 100
        if character == "A" { layoutSettings.charAScale = s; layoutSettings.charAx = x.rounded(); layoutSettings.charAy = y.rounded() } else { layoutSettings.charBScale = s; layoutSettings.charBx = x.rounded(); layoutSettings.charBy = y.rounded() }
    }

    /// A character dragged in the preview: its new position (kept inside the widget)
    private func moveCharacter(_ character: String, _ x: Double, _ y: Double) {
        if character == "A" { layoutSettings.charAx = x.rounded(); layoutSettings.charAy = y.rounded() } else { layoutSettings.charBx = x.rounded(); layoutSettings.charBy = y.rounded() }
    }

    /// How wide the preview is drawn above the settings
    private let previewDisplayWidth: CGFloat = 285

    /// When a file was last changed (0 if it doesn't exist)
    private func modificationTime(_ url: URL?) -> Double {
        guard let url = url, let date = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date else { return 0 }
        return date.timeIntervalSince1970
    }

    /// Reloads the preview's background, line and character images. Only what their sources say has changed is
    /// reloaded: most settings (every slider) only change the layout, which the preview draws from the settings
    /// directly, and reloading on each slider step (re-cropping the background, decoding the ghost's whole dialogue
    /// file) made the sliders lag.
    private func updatePreview() {
        let ghostName = activeGhost
        let shell = activeShell

        let backgroundSource = "\(backgroundSettings.useCustomBg)|\(modificationTime(backgroundSettings.useCustomBg ? appGroupImageURL() : nil))"
        if backgroundSource != previewBackgroundSource {
            previewBackgroundSource = backgroundSource
            if backgroundSettings.useCustomBg, let bgURL = appGroupImageURL(), let uiI = UIImage(contentsOfFile: bgURL.path) {
                customBgTempImage = cropAndDownsampleForPreview(uiI)
            } else {
                if let meadow = UIImage(named: "meadow") {
                    customBgTempImage = cropAndDownsampleForPreview(meadow)
                } else { customBgTempImage = nil }
            }
        }

        // The ghost's files (a reinstall, import or translation changes them), which line, and what fills it in
        let dir = groupGroup?.appendingPathComponent("Ghosts/\(ghostName)")
        let files = ["dialogues.json", "dialogues.en.json", "dictionary.json", "dictionary.en.json", "shells/\(shell)"]
        let lineSource = [ghostName, shell, "\(previewLongest)", "\(previewLineIndex)", defaults.string(forKey: "userName") ?? "",
                          defaults.string(forKey: "userNameEnglish") ?? "",
                          GhostDictionary.dialogueLanguage, GhostFactory.installedGhostNames().joined(separator: ",")]
            + files.map { "\(modificationTime(dir?.appendingPathComponent($0)))" }
        let lineKey = lineSource.joined(separator: "|")
        guard lineKey != previewLineSource else { return }
        previewLineSource = lineKey

        let extURL = Bundle.main.builtInPlugInsURL?.appendingPathComponent("Ghost Widget.appex")
        let bundle = extURL != nil ? Bundle(url: extURL!) : nil
        let ghost = GhostFactory.getGhost(name: ghostName)
        
        // Fill in ${entry} words with each entry's first value, so the preview doesn't change on every redraw
        var dictionary = GhostDictionary.load(ghostName: ghostName, groupURL: groupGroup)
        let memory = GhostMemory.load(ghostName, defaults: defaults)
        dictionary.memory = memory.words(on: Date())
        dictionary.variables = memory.variables
        let name = GhostDictionary.userName(ghostName: ghostName, groupURL: groupGroup)
        let all = ghost.getConversations(groupURL: groupGroup, bundle: bundle)
        // Lines where both characters speak on the first page, so both balloons can be previewed
        // (file order on device varies, and e.g. Mayura's maze.dat opens with Sakura alone). Chosen before words are
        // filled in, so only the chosen line is expanded.
        func firstPageLength(_ line: GhostConversation, _ character: String) -> Int {
            previewText(character == "A" ? line.charA_text : line.charB_text, character: character, fit: false).count
        }
        let both = Array(all.lazy.filter { firstPageLength($0, "A") > 0 && firstPageLength($0, "B") > 0 }.prefix(500))
        let picked: GhostConversation?
        if both.isEmpty {
            picked = all.first
        } else if previewLongest {
            picked = both.max { max(firstPageLength($0, "A"), firstPageLength($0, "B")) < max(firstPageLength($1, "A"), firstPageLength($1, "B")) }
        } else {
            picked = both[previewLineIndex % both.count]
        }
        // A ghost on its own engine shows something it really says (a new talk for each Next Line). Longest Line
        // stays on the imported lines: it's for checking the layout. The app waits only briefly if the widget has the
        // ghost loaded, and falls back to an imported line.
        var engineLine: GhostConversation?
        if !previewLongest, GhostEngineSession.isActive(ghostName, defaults: defaults, groupURL: groupGroup) {
            let session = GhostEngineSession(ghost: ghostName, defaults: defaults, groupURL: groupGroup, lockTimeout: .milliseconds(300))
            engineLine = session.talk()
            session.close()
        }
        let c = engineLine ?? picked.map { dictionary.expand($0, userName: name, random: false) }
            ?? GhostConversation(charA_text: "...", charA_surface: "surface0", charB_text: "...", charB_surface: "surface10")
        previewConvo = c
        
        // Fall back to the default pose when the shell has no image for the line's expression (as the widget does)
        previewImageA = ghost.getSurface(name: c.charA_surface, shell: shell, groupURL: groupGroup, bundle: bundle)
            ?? ghost.getSurface(name: "surface0", shell: shell, groupURL: groupGroup, bundle: bundle)
        previewImageB = ghost.getSurface(name: c.charB_surface, shell: shell, groupURL: groupGroup, bundle: bundle)
            ?? ghost.getSurface(name: "surface10", shell: shell, groupURL: groupGroup, bundle: bundle)
    }
    
    
    /// Installs the bundled ghosts (and, in Debug, the test ghosts) if needed; refreshes when they're done
    private func installDefaultGhosts() {
        Task { await BundledGhosts.shared.installIfNeeded() }
    }

    /// The ghost lists and the preview again, after the bundled ghosts were installed
    private func refreshAfterInstall() {
        fetchInstalledGhosts()
        fetchBalloons()
        // First launch: the default ghost's layout has only just been installed
        if defaults.dictionary(forKey: GhostLayout.storageKey(activeGhost)) == nil, let layout = GhostLayout.load(activeGhost, defaults: defaults) {
            applyLayout(layout)
        }
        updatePreview()
    }

    private func fetchBalloons() {
        availableBalloons = defaults.stringArray(forKey: "installedBalloons") ?? []
    }
    
    private func fetchInstalledGhosts() {
        var base = GhostFactory.defaultGhostNames
        let groupGhosts = defaults.stringArray(forKey: "installedGhosts") ?? []
        for g in groupGhosts where !base.contains(g) { base.append(g) }
        availableGhosts = base
        activeGhost = GhostFactory.normalize(activeGhost)
        if !availableGhosts.contains(activeGhost) {
            activeGhost = GhostFactory.defaultGhostName
            if let saved = defaults.string(forKey: "activeGhost"), !availableGhosts.contains(GhostFactory.normalize(saved)) {
                defaults.set(activeGhost, forKey: "activeGhost")
            }
        }
        fetchShells()
        updatePreview()
    }
    
    /// Lists the shells installed for the active ghost and restores that ghost's last-used shell.
    private func fetchShells() {
        var list = [String]()
        if let g = groupGroup {
            let shellsDir = g.appendingPathComponent("Ghosts/\(activeGhost)/shells")
            let contents = (try? FileManager.default.contentsOfDirectory(atPath: shellsDir.path)) ?? []
            list = contents.filter { !$0.hasPrefix(".") }.sorted()
        }
        // Keep "master" first
        if let i = list.firstIndex(of: "master") { list.remove(at: i) }
        availableShells = ["master"] + list
        
        let map = defaults.dictionary(forKey: "ghostShellMap") as? [String: String] ?? [:]
        if let imported = shellToSelect, imported.ghost == activeGhost, availableShells.contains(imported.shell) {
            activeShell = imported.shell
        } else if let saved = map[activeGhost], availableShells.contains(saved) {
            activeShell = saved
        } else {
            activeShell = "master"
        }
    }
    
    /// Drops the widget's queued conversation so the next refresh starts fresh (e.g. after switching ghost or changing timing).
    /// Keys match WidgetPlayback in the widget's Provider.swift; the activeSequence/... keys are from the old format.
    /// Makes every widget start a fresh round on its next reload. Playback is kept per ghost ("widgetBatch.Mayura", ...),
    /// since each widget can show its own ghost.
    private func clearWidgetSequence() {
        let prefixes = ["widgetBatch", "widgetAdvanceRequested", "widgetCharBEntered", "widgetLastHourly", "widgetTouch", "widgetChoice"]
        for k in defaults.dictionaryRepresentation().keys where prefixes.contains(where: { k.hasPrefix($0) }) { defaults.removeObject(forKey: k) }
        for k in ["activeSequence", "activeSurfA", "activeSurfB", "activeShowCharB"] { defaults.removeObject(forKey: k) }
    }
    
    /// Picking a balloon image sets it up the way it was designed: kept in shape, with the text colour its
    /// descript.txt asks for (balloons installed before that was saved keep the current colour).
    private func balloonChosen(_ name: String, character: String) {
        guard name != "None" else { updatePreview(); return }
        let hex = BalloonManager.shared.fontColorHex(name: name)
        if character == "A" {
            layoutSettings.balloonFixedA = true
            if let hex = hex { layoutSettings.fontColorA = Color(hex: hex) }
        } else {
            layoutSettings.balloonFixedB = true
            if let hex = hex { layoutSettings.fontColorB = Color(hex: hex) }
        }
        updatePreview()
    }

    /// Legacy balloon choice for one character; "None" is shown as Custom Bubble.
    private func balloonPicker(selection: Binding<String>) -> some View {
        Picker("Balloon", selection: selection) {
            ForEach(["None"] + availableBalloons, id: \.self) { Text($0 == "None" ? "Custom Bubble" : $0) }
        }
    }

    /// First page of a dialogue line with the widget's internal [SURF:]/[PAGE] markers removed, split to fit the
    /// character's balloon the way the widget splits it.
    private func previewText(_ raw: String?, character: String, fit: Bool = true) -> String {
        let firstPage = (raw ?? "").components(separatedBy: "[PAGE]").first ?? ""
        let text = firstPage.replacingOccurrences(of: "\\[(?:SURF|SET|CALC|WAIT|FONT|BALLOON|GAP):.*?\\]", with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        guard fit && behavior.autoPaginate else { return text }
        let a = character == "A"
        let box = BalloonLayout.textBox(balloon: a ? layoutSettings.activeBalloonA : layoutSettings.activeBalloonB, character: character, keepShape: a ? layoutSettings.balloonFixedA : layoutSettings.balloonFixedB,
                                        scale: a ? layoutSettings.balloonScaleA : layoutSettings.balloonScaleB, maxWidth: a ? layoutSettings.bubbleMaxWidthA : layoutSettings.bubbleMaxWidthB,
                                        maxHeight: a ? layoutSettings.bubbleMaxHeightA : layoutSettings.bubbleMaxHeightB, padding: a ? layoutSettings.bubblePaddingA : layoutSettings.bubblePaddingB,
                                        fontSize: a ? layoutSettings.fontSizeA : layoutSettings.fontSizeB)
        let cap = behavior.charsPerPage >= BalloonLayout.noPageCap ? Int.max : Int(behavior.charsPerPage)
        return BalloonLayout.pages(text, in: box, cap: cap).first ?? text
    }

    var body: some View {
        Group {
            // iPad: the preview at full size beside the settings; iPhone: above them
            if sizeClass == .regular {
                HStack(alignment: .top, spacing: 0) {
                    previewColumn(width: min(previewSize.width, 420)).frame(maxHeight: .infinity, alignment: .top).padding(.horizontal, 20)
                    Divider()
                    settings
                }
            } else {
                VStack(spacing: 0) {
                    previewColumn(width: previewDisplayWidth)
                    settings
                }
            }
        }
        .onReceive(bundled.$revision.dropFirst()) { _ in refreshAfterInstall() }
        .alert("Reset the Widget?", isPresented: $showConfirmReset) {
            Button("Reset", role: .destructive) { resetToDefaults() }
            Button("Cancel", role: .cancel) { }
        } message: { Text("Every ghost's widget layout, the widget's playback and its background go back to the way the app comes.") }
        .confirmationDialog("Discard your changes to the widget?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard Changes", role: .destructive) { onClose?() }
            Button("Save to Widget") { saveToWidget(); onClose?() }
            Button("Keep Editing", role: .cancel) { }
        }
        .onAppear {
            removeLegacyDefaultBackground()
            loadSettings()
            // The widget's ghost's own layout (saved, or the one its package came with), as the widget shows it
            if let layout = GhostLayout.load(activeGhost, defaults: defaults) { applyLayout(layout) }
            fetchInstalledGhosts()
            fetchBalloons()
            installDefaultGhosts()
            saved = draft
            #if DEBUG
            // `-previewGhost <name or part of one>`: the preview shows that ghost (UI tests; nothing saved unless asked)
            if let wanted = UserDefaults.standard.string(forKey: "previewGhost"),
               let ghost = GhostFactory.installedGhostNames().first(where: { $0 == wanted || $0.localizedCaseInsensitiveContains(wanted) }) {
                switchGhost(to: ghost)
            }
            #endif
        }
    }

    /// The widget as it will look, and buttons to try other lines in it
    private func previewColumn(width: CGFloat) -> some View {
        VStack(spacing: 0) {
            PreviewWidget(
                bgCustom: backgroundSettings.useCustomBg, bgImage: customBgTempImage,
                charAx: layoutSettings.charAx, charAy: layoutSettings.charAy, charAScale: layoutSettings.charAScale,
                charBx: layoutSettings.charBx, charBy: layoutSettings.charBy, charBScale: layoutSettings.charBScale,
                masterStackOrder: layoutSettings.masterStackOrder, charStackOrder: layoutSettings.charStackOrder, bubbleStackOrder: layoutSettings.bubbleStackOrder,
                bubbleOpacityA: layoutSettings.bubbleOpacityA, fontSizeA: layoutSettings.fontSizeA, bubblePaddingA: layoutSettings.bubblePaddingA,
                fontColorA: layoutSettings.fontColorA, bubbleColorA: layoutSettings.bubbleColorA, cornerRadiusA: layoutSettings.cornerRadiusA, showTailA: layoutSettings.showTailA, flipBalloonA: layoutSettings.flipBalloonA,
                bubbleAx: layoutSettings.bubbleAx, bubbleAy: layoutSettings.bubbleAy,
                bubbleOpacityB: layoutSettings.bubbleOpacityB, fontSizeB: layoutSettings.fontSizeB, bubblePaddingB: layoutSettings.bubblePaddingB,
                fontColorB: layoutSettings.fontColorB, bubbleColorB: layoutSettings.bubbleColorB, cornerRadiusB: layoutSettings.cornerRadiusB, showTailB: layoutSettings.showTailB, flipBalloonB: layoutSettings.flipBalloonB,
                bubbleBx: layoutSettings.bubbleBx, bubbleBy: layoutSettings.bubbleBy,
                bubbleMaxWidthA: layoutSettings.bubbleMaxWidthA, bubbleMaxHeightA: layoutSettings.bubbleMaxHeightA, bubbleMaxWidthB: layoutSettings.bubbleMaxWidthB, bubbleMaxHeightB: layoutSettings.bubbleMaxHeightB,
                activeBalloonA: layoutSettings.activeBalloonA, activeBalloonB: layoutSettings.activeBalloonB, balloonInsetA: layoutSettings.balloonInsetA, balloonInsetB: layoutSettings.balloonInsetB,
                balloonFixedA: layoutSettings.balloonFixedA, balloonFixedB: layoutSettings.balloonFixedB, balloonScaleA: layoutSettings.balloonScaleA, balloonScaleB: layoutSettings.balloonScaleB,
                textOffsetX_A: layoutSettings.textOffsetX_A, textOffsetY_A: layoutSettings.textOffsetY_A, textOffsetX_B: layoutSettings.textOffsetX_B, textOffsetY_B: layoutSettings.textOffsetY_B,
                imageA: previewImageA, imageB: previewImageB,
                textA: previewText(previewConvo?.charA_text, character: "A"), textB: previewText(previewConvo?.charB_text, character: "B"),
                showCharB: previewImageB != nil,
                size: previewSize,
                background: backgroundSettings.widgetBackground, backgroundColor: backgroundSettings.widgetBackgroundColor,
                onSelect: previewSelected,
                onMoveBubble: moveBubble,
                onResizeBubble: resizeBubble,
                onBubbleFrame: { c, f in if bubbleAnchors[c] != f { bubbleAnchors[c] = f } },
                onMoveCharacter: moveCharacter,
                onResizeCharacter: resizeCharacter,
                // The menu is shown while its settings are open
                menuLabels: navPath.last == SettingsPage.menu ? sampleMenuLabels() : nil,
                menuPosition: layoutSettings.menuPosition, menuX: layoutSettings.menuX, menuY: layoutSettings.menuY, menuWidth: layoutSettings.menuWidth, menuFontSize: layoutSettings.menuFontSize,
                menuColors: layoutSettings.menuColors, menuTextColor: layoutSettings.menuTextColor, menuButtonColor: layoutSettings.menuButtonColor, menuOpacity: layoutSettings.menuOpacity,
                onMoveMenu: { x, y in layoutSettings.menuX = x; layoutSettings.menuY = y }
            )
            // Laid out at the real widget's size, then shown smaller
            .scaleEffect(width / previewSize.width)
            .frame(width: width, height: previewSize.height * width / previewSize.width)
            .padding(.top, 10)
            // Try the settings on other lines, and on the longest one (the one most likely to overflow)
            HStack(spacing: 16) {
                Button("Next Line") { previewLongest = false; previewLineIndex += 1; updatePreview() }
                Button("Longest Line") { previewLongest = true; updatePreview() }
            }
            .font(.caption).buttonStyle(.bordered).controlSize(.small)
            .padding(.top, 6).padding(.bottom, 8)

        }
    }

    private var settings: some View {
        NavigationStack(path: $navPath) {
            Form {
                Section {
                    WhenDefaultsInstalled(importer: importer) {
                        Picker("Ghost", selection: Binding(get: { activeGhost }, set: { switchGhost(to: $0) })) {
                            ForEach(availableGhosts, id: \.self) { Text($0) }
                        }
                        .onChange(of: activeGhost) {
                            fetchShells()
                            DispatchQueue.main.async { updatePreview() }
                        }
                    }
                } footer: {
                    Text("The ghost the widget shows, unless a widget was set to another in Edit Widget (touch and hold it on the home screen). Its look is kept per ghost.")
                }
                Section {
                    NavigationLink("Main Character (Right)", value: SettingsPage.characterA)
                    NavigationLink("Partner (Left)", value: SettingsPage.characterB)
                    NavigationLink("Balloons", value: SettingsPage.balloons)
                } header: {
                    Text("Characters and Balloons")
                } footer: {
                    Text("Tip: tap a character or a balloon in the preview to jump to its settings, or drag it to move it.")
                }
                Section("Look") {
                    NavigationLink("Layers", value: SettingsPage.layers)
                    NavigationLink("Background", value: SettingsPage.background)
                }
                Section("Playback") {
                    NavigationLink("Timing and Topics", value: SettingsPage.behavior)
                }
                Section {
                    NavigationLink("Presets", value: SettingsPage.presets)
                    Button { showLayoutImporter = true } label: { Label("Import Layout…", systemImage: "square.and.arrow.down") }
                    if let url = layoutExportURL {
                        ShareLink(item: url, preview: SharePreview("\(activeGhost)'s widget layout")) {
                            Label("Export \(activeGhost)'s Layout", systemImage: "square.and.arrow.up")
                        }
                    }
                    if let packaged = GhostLayout.loadDefault(activeGhost, defaults: defaults) {
                        Button("Reset to \(activeGhost)'s Own Layout") { applyLayout(packaged); updatePreview() }
                    }
                } header: {
                    Text("Layouts")
                } footer: {
                    Text(layoutImportMessage ?? "A layout is a ghost's whole look on the widget, shared as widget_layout.json. Importing one applies it to \(activeGhost); Save to Widget keeps it.")
                }
                Section {
                    Button("Reset Widget to Defaults", role: .destructive) { showConfirmReset = true }
                }
            }
            .navigationTitle("Widget")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: SettingsPage.self) { settingsPage($0) }
            .toolbar {
                if let onClose {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { if hasChanges { confirmDiscard = true } else { onClose() } }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save to Widget") { saveToWidget() }.font(.headline).disabled(!hasChanges)
                }
            }
            .fileImporter(isPresented: $showLayoutImporter, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result { importLayout(from: url) }
            }
            .onAppear { writeLayoutExport() }
            .onChange(of: layoutSettings) { writeLayoutExport() }
            .onChange(of: activeGhost) { layoutImportMessage = nil; writeLayoutExport() }
        }
    }

    /// Saves the draft for the widget, which starts a fresh round with it
    private func saveToWidget() {
        saveSettings()
        clearWidgetSequence()
        updatePreview()
        WidgetCenter.shared.reloadAllTimelines()
        saved = draft
        onSave()
    }

    private func balloonsPage() -> some View {
        Form {
            Section(header: Text("Balloon Files"), footer: Text("Each character can use a different balloon, or Custom Bubble to draw one from its colour, corner and tail settings. These are the widget's; a ghost's balloon on the stage is chosen in its menu, and follows the widget's unless you pick another.")) {
                Button(action: { showBalloonFileImporter = true }) { HStack { Image(systemName: "square.and.arrow.down"); Text("Import Balloon (.nar / .zip)") } }
                if balloonImporter.isImporting { ProgressView(value: balloonImporter.importProgress) }
                else if let err = balloonImporter.importError { Text(err).foregroundColor(.red).font(.caption) }
            }
            Section(footer: Text("Tip: tap a balloon in the preview to jump to its settings, drag it to move it, and drag its corner handle to resize it.")) {
                NavigationLink("Main Character's Balloon", value: SettingsPage.balloonA)
                NavigationLink("Partner's Balloon", value: SettingsPage.balloonB)
                NavigationLink("Choice Menu", value: SettingsPage.menu)
            }
            Section(header: Text("Long Messages"), footer: Text("Long messages are split into pages that fit each balloon, worked out from its size and font size. Max Chars per Page shortens pages further if you like; at its highest it adds no limit.")) {
                Toggle("Split Long Messages into Pages", isOn: $behavior.autoPaginate)
                if behavior.autoPaginate { HStack { Text("Max Chars per Page"); Slider(value: $behavior.charsPerPage, in: 20...BalloonLayout.noPageCap, step: 10).onChange(of: behavior.charsPerPage) { updatePreview() }; Text(behavior.charsPerPage >= BalloonLayout.noPageCap ? "No limit" : "\(Int(behavior.charsPerPage))") } }
            }
        }
        .navigationTitle("Balloons")
        .fileImporter(isPresented: $showBalloonFileImporter, allowedContentTypes: [.zip, .nar]) { result in
            switch result {
            case .success(let url):
                let name = url.deletingPathExtension().lastPathComponent
                balloonImporter.importBalloon(from: url, name: name) { ok in if ok { fetchBalloons() } }
            case .failure(let error): print(error)
            }
        }
    }

    private func layersPage() -> some View {
        Form {
            Section(footer: Text("Whether speech bubbles are drawn over the characters or behind them.")) {
                Picker("Bubbles", selection: $layoutSettings.masterStackOrder) { ForEach(masterOrders, id: \.self) { Text($0) } }.onChange(of: layoutSettings.masterStackOrder) { updatePreview() }
            }
            Section(footer: Text("Which character, and which bubble, is in front where they overlap.")) {
                DisclosureGroup("Overlap Order") {
                    Picker("Characters", selection: $layoutSettings.charStackOrder) { ForEach(stackOrders, id: \.self) { Text($0) } }.onChange(of: layoutSettings.charStackOrder) { updatePreview() }
                    Picker("Bubbles", selection: $layoutSettings.bubbleStackOrder) { ForEach(stackOrders, id: \.self) { Text($0) } }.onChange(of: layoutSettings.bubbleStackOrder) { updatePreview() }
                }
            }
        }
        .navigationTitle("Layers")
    }

    private func behaviorPage() -> some View {
        Form {
            Section(header: Text("Message Timing"), footer: Text("Each message stays up for at least the minimum time. With scaling on, longer messages stay up longer, based on the reading speed.")) {
                HStack { Text("Min. per Message (sec)"); Slider(value: $behavior.conversationFrequency, in: 1...15, step: 1.0); Text("\(Int(behavior.conversationFrequency))") }
                Toggle("Scale Time to Message Length", isOn: $behavior.dynamicTiming)
                if behavior.dynamicTiming { HStack { Text("Reading Speed (chars/sec)"); Slider(value: $behavior.readingSpeed, in: 2...20, step: 1.0); Text("\(Int(behavior.readingSpeed))") } }
                Toggle("Fade Between Messages", isOn: $behavior.fadeMessages)
            }
            Section(header: Text("Touch"), footer: Text("Tap a character's head, face, etc. on the widget for a reaction (if the ghost and shell support it). Turn this on to see the tap areas.")) {
                Toggle("Show Tap Areas", isOn: $behavior.showTapAreas)
            }
            Section(header: Text("Topics"), footer: Text("The widget plays 3 topics, then holds on the last message. Tap the widget to move on, or it starts new topics on its own after this interval.\n\nGreetings, the time signal and quiet hours are in Settings > Time of Day, for the stage too.")) {
                HStack { Text("Topic Turn (min)"); Slider(value: $behavior.topicFrequency, in: 1...60, step: 1.0); Text("\(Int(behavior.topicFrequency))") }
            }
        }.navigationTitle("Timing and Topics")
    }

    private func presetsPage() -> some View {
        Form { Section(header: Text("Save Current"), footer: Text("A preset keeps the ghost, its shell and its whole look on the widget: characters, balloons, text and the choice menu. Loading one saves it to the widget straight away.")) { HStack { TextField("Preset Name", text: $savedPreset); Button("Save") { savePreset(name: savedPreset) }.disabled(savedPreset.isEmpty) } }; if !presets.isEmpty { Section("Saved Presets") { List { ForEach(presets, id: \.self) { presetName in Button(action: { loadPreset(name: presetName) }) { Text("Load/Override: \(presetName)") } }.onDelete(perform: deletePreset) } } } }.navigationTitle("Presets")
    }

    /// Labels for the preview's menu: the active ghost's first menu (from a tap reaction or event), else placeholders
    private func sampleMenuLabels() -> [String] {
        for file in ["touch.json", "events.json", "choices.json"] {
            let lines = GhostDictionary.loadEvents(file, ghostName: activeGhost, groupURL: groupGroup)
            for key in lines.keys.sorted() {
                if let labels = lines[key]?.compactMap({ $0.choices }).first(where: { !$0.isEmpty })?.map(\.label) { return labels }
            }
        }
        return ["First choice", "Second choice", "Third choice"]
    }

    /// How a ghost's questions look on the widget: where the menu goes, its size and its colours. Saved per ghost.
    private func choiceMenuPage() -> some View {
        Form {
            Section(footer: Text("When a ghost asks a question, its answers show up as buttons. Drag the menu in the preview to move it; it always stays on the widget.")) {
                // Changing where it's anchored starts it there, without the old offset
                Picker("Position", selection: Binding(get: { layoutSettings.menuPosition }, set: { layoutSettings.menuPosition = $0; layoutSettings.menuX = 0; layoutSettings.menuY = 0 })) {
                    Text("Over the Partner").tag("B")
                    Text("Over the Main Character").tag("A")
                    Text("Center").tag("center")
                }
                HStack { Text("Offset X"); Slider(value: $layoutSettings.menuX, in: -400...400, step: 1); Text("\(Int(layoutSettings.menuX))") }
                HStack { Text("Offset Y"); Slider(value: $layoutSettings.menuY, in: -400...400, step: 1); Text("\(Int(layoutSettings.menuY))") }
                Button("Reset Position") { layoutSettings.menuX = 0; layoutSettings.menuY = 0 }
            }
            Section("Size") {
                HStack { Text("Width"); Slider(value: $layoutSettings.menuWidth, in: 100...340, step: 5); Text("\(Int(layoutSettings.menuWidth))") }
                HStack { Text("Font Size"); Slider(value: $layoutSettings.menuFontSize, in: 8...20, step: 1); Text("\(Int(layoutSettings.menuFontSize))") }
            }
            Section(header: Text("Colors"), footer: Text("Matching a balloon uses its colour and the text colour set for it, switching the text to black or white if it would be hard to read.")) {
                Picker("Colors", selection: $layoutSettings.menuColors) {
                    Text("The Main Character's Balloon").tag("balloonA")
                    Text("The Partner's Balloon").tag("balloonB")
                    Text("Custom").tag("custom")
                }
                if layoutSettings.menuColors == "custom" {
                    ColorPicker("Text", selection: $layoutSettings.menuTextColor, supportsOpacity: false)
                    ColorPicker("Buttons", selection: $layoutSettings.menuButtonColor, supportsOpacity: false)
                }
                HStack { Text("Button Opacity"); Slider(value: $layoutSettings.menuOpacity, in: 0.2...1.0, step: 0.05); Text(String(format: "%.2f", layoutSettings.menuOpacity)) }
            }
        }
        .navigationTitle("Choice Menu")
    }

    /// What's behind the ghosts: a picture (the meadow unless the user picks a photo), a colour, nothing, or glass.
    private func backgroundPage() -> some View {
        Form {
            Section {
                Picker("Background", selection: $backgroundSettings.widgetBackground) {
                    Text("Image").tag("image")
                    Text("Solid Color").tag("color")
                    Text("None").tag("none")
                    // Liquid Glass needs iOS 26
                    if #available(iOS 26, *) { Text("Liquid Glass (Experimental)").tag("glass") }
                }
                .pickerStyle(.inline).labelsHidden()
                .onChange(of: backgroundSettings.widgetBackground) { updatePreview() }
            } footer: {
                switch backgroundSettings.widgetBackground {
                case "none": Text("The widget has no background of its own; what shows behind the ghosts is up to iOS (usually its plain widget colour).")
                case "glass": Text("Widgets are drawn ahead of time and can't see your wallpaper, so this may show as real glass, a plain frosted tint, or nothing, depending on iOS. For guaranteed Liquid Glass, set your home screen to the Clear or Tinted look (long-press the home screen, Edit, Customize): iOS then puts glass behind the widget whatever is chosen here, and keeps the ghosts in full colour.")
                default: EmptyView()
                }
            }
            if backgroundSettings.widgetBackground == "image" {
                Section(footer: Text("A meadow at sunset is used unless you choose your own photo. The stage's background is set in Settings > Stage, where it can also match this one.")) {
                    Toggle("Use My Photo", isOn: $backgroundSettings.useCustomBg).onChange(of: backgroundSettings.useCustomBg) { updatePreview() }
                    if backgroundSettings.useCustomBg {
                        PhotosPicker("Choose Photo", selection: $selectedBgImage, matching: .images)
                            .onChange(of: selectedBgImage) { _, item in Task { await saveBackgroundPhoto(item) } }
                        Button("Remove Photo") {
                            selectedBgImage = nil
                            if let url = appGroupImageURL() { try? FileManager.default.removeItem(at: url) }
                            updatePreview()
                        }.foregroundColor(.red)
                    }
                }
            } else if backgroundSettings.widgetBackground == "color" {
                Section { ColorPicker("Color", selection: $backgroundSettings.widgetBackgroundColor, supportsOpacity: false) }
            }
        }
        .navigationTitle("Background")
    }

    /// Saves a chosen background photo for the widget (at most 800 points on its long side, as JPEG)
    private func saveBackgroundPhoto(_ item: PhotosPickerItem?) async {
        guard let data = try? await item?.loadTransferable(type: Data.self), let image = UIImage(data: data), let url = appGroupImageURL() else { return }
        let maxDim: CGFloat = 800.0
        let scale = min(maxDim / image.size.width, maxDim / image.size.height)
        var output = image
        if scale < 1.0, let thumb = image.preparingThumbnail(of: CGSize(width: image.size.width * scale, height: image.size.height * scale)) { output = thumb }
        if let jpegData = output.jpegData(compressionQuality: 0.8) { try? jpegData.write(to: url) }
        await MainActor.run { updatePreview() }
    }

    // MARK: Per-ghost layouts

    /// The layout settings as they are now (GhostLayout.keys)
    private func currentLayout() -> [String: Any] { layoutSettings.dictionary }

    /// Sets the layout settings from a saved layout (keys it doesn't have are left as they are)
    private func applyLayout(_ layout: [String: Any]) { layoutSettings.apply(layout) }

    /// Saves the layout on screen as widget_layout.json in a temporary folder, for the Export Layout share sheet
    private func writeLayoutExport() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Layouts/\(GhostFactory.folderSafeName(activeGhost))")
        let url = dir.appendingPathComponent(GhostLayout.widgetLayoutFile)
        guard let data = GhostLayout.json(currentLayout()),
              (try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)) != nil,
              (try? data.write(to: url)) != nil else { layoutExportURL = nil; return }
        layoutExportURL = url
    }

    /// A widget_layout.json chosen with Import: applied to the selected ghost (kept by Save to Widget, like any change)
    private func importLayout(from url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), let layout = GhostLayout.parse(data) else {
            layoutImportMessage = "\(url.lastPathComponent) isn't a widget layout, so nothing was changed."
            return
        }
        applyLayout(layout)
        updatePreview()
        layoutImportMessage = "Layout from \(url.lastPathComponent) applied to \(activeGhost) (\(layout.count) settings). Save to Widget keeps it."
    }

    /// Switches the ghost being edited. The current layout is kept for the ghost being left, and the new ghost's own
    /// layout comes back. A ghost without one starts from the defaults with its bundled balloon, if it has one
    /// (GhostLayout.starting), rather than keeping the last ghost's. Layouts are saved with the other settings by Save to Widget.
    private func switchGhost(to ghost: String) {
        if shellToSelect?.ghost != ghost { shellToSelect = nil }
        guard ghost != activeGhost else { return }
        pendingLayouts[activeGhost] = currentLayout()
        activeGhost = ghost
        applyLayout(pendingLayouts[ghost] ?? GhostLayout.load(ghost, defaults: defaults) ?? GhostLayout.starting(for: ghost, defaults: defaults))
        updatePreview()
    }

    /// Every settings page. All of them are pushed by value through navPath: a page pushed with a view-destination
    /// NavigationLink isn't in navPath, so a value link inside it (e.g. Balloons > Character A Balloon) rebuilt the
    /// stack from navPath and dropped the page straight back out.
    enum SettingsPage: Hashable { case balloons, layers, behavior, background, presets, balloonA, balloonB, characterA, characterB, menu }

    @ViewBuilder private func settingsPage(_ page: SettingsPage) -> some View {
        switch page {
        case .balloons: balloonsPage()
        case .layers: layersPage()
        case .behavior: behaviorPage()
        case .background: backgroundPage()
        case .presets: presetsPage()
        case .menu: choiceMenuPage()
        case .balloonA: balloonSettingsA().navigationTitle("Main Character's Balloon")
        case .balloonB: balloonSettingsB().navigationTitle("Partner's Balloon")
        case .characterA: Form { Section(footer: Text("Drag the character in the preview to move it along the bottom.")) {
            HStack { Text("Scale"); Slider(value: $layoutSettings.charAScale, in: 0.1...characterLimits("A").maxScale, step: 0.05).onChange(of: layoutSettings.charAScale) { keepCharacterInside("A"); updatePreview() }; Text(String(format: "%.1f", layoutSettings.charAScale)) }
            HStack { Text("Position X"); Slider(value: $layoutSettings.charAx, in: characterLimits("A").x, step: 1.0).onChange(of: layoutSettings.charAx) { updatePreview() }; Text("\(Int(layoutSettings.charAx))") }
            HStack { Text("Position Y"); Slider(value: $layoutSettings.charAy, in: characterLimits("A").y, step: 1.0).onChange(of: layoutSettings.charAy) { updatePreview() }; Text("\(Int(layoutSettings.charAy))") }
        } }.navigationTitle("Main Character")
        case .characterB: Form { Section(footer: Text("Drag the character in the preview to move it along the bottom.")) {
            HStack { Text("Scale"); Slider(value: $layoutSettings.charBScale, in: 0.1...characterLimits("B").maxScale, step: 0.05).onChange(of: layoutSettings.charBScale) { keepCharacterInside("B"); updatePreview() }; Text(String(format: "%.1f", layoutSettings.charBScale)) }
            HStack { Text("Position X"); Slider(value: $layoutSettings.charBx, in: characterLimits("B").x, step: 1.0).onChange(of: layoutSettings.charBx) { updatePreview() }; Text("\(Int(layoutSettings.charBx))") }
            HStack { Text("Position Y"); Slider(value: $layoutSettings.charBy, in: characterLimits("B").y, step: 1.0).onChange(of: layoutSettings.charBy) { updatePreview() }; Text("\(Int(layoutSettings.charBy))") }
        } }.navigationTitle("Partner")
        }
    }

    private func balloonSettingsA() -> some View {
        let limits = bubbleLimits("A")
        return Form {
            Section {
                balloonPicker(selection: Binding(get: { layoutSettings.activeBalloonA }, set: { layoutSettings.activeBalloonA = $0; balloonChosen($0, character: "A") }))
                // Only the settings that apply to the chosen kind of balloon
                if layoutSettings.activeBalloonA != "None" {
                    Toggle("Keep Balloon Shape", isOn: $layoutSettings.balloonFixedA)
                    if layoutSettings.balloonFixedA {
                        HStack { Text("Balloon Size"); Slider(value: $layoutSettings.balloonScaleA, in: 0.2...max(0.25, limits.maxScale), step: 0.05); Text(String(format: "%.2f", layoutSettings.balloonScaleA)) }
                    } else {
                        HStack { Text("Image Insets"); Slider(value: $layoutSettings.balloonInsetA, in: 5...60, step: 1.0); Text("\(Int(layoutSettings.balloonInsetA))") }
                        HStack { Text("Padding"); Slider(value: $layoutSettings.bubblePaddingA, in: 4...40, step: 1.0).onChange(of: layoutSettings.bubblePaddingA) { updatePreview() }; Text("\(Int(layoutSettings.bubblePaddingA))") }
                        HStack { Text("Max Width"); Slider(value: $layoutSettings.bubbleMaxWidthA, in: 60...max(65, limits.maxWidth), step: 5).onChange(of: layoutSettings.bubbleMaxWidthA) { updatePreview() }; Text("\(Int(layoutSettings.bubbleMaxWidthA))") }
                        HStack { Text("Max Height"); Slider(value: $layoutSettings.bubbleMaxHeightA, in: 40...max(45, limits.maxHeight), step: 5).onChange(of: layoutSettings.bubbleMaxHeightA) { updatePreview() }; Text("\(Int(layoutSettings.bubbleMaxHeightA))") }
                    }
                    Toggle("Flip Horizontally", isOn: $layoutSettings.flipBalloonA).onChange(of: layoutSettings.flipBalloonA) { updatePreview() }
                } else {
                    ColorPicker("Bubble Color", selection: $layoutSettings.bubbleColorA).onChange(of: layoutSettings.bubbleColorA) { updatePreview() }
                    HStack { Text("Padding"); Slider(value: $layoutSettings.bubblePaddingA, in: 4...40, step: 1.0).onChange(of: layoutSettings.bubblePaddingA) { updatePreview() }; Text("\(Int(layoutSettings.bubblePaddingA))") }
                    HStack { Text("Max Width"); Slider(value: $layoutSettings.bubbleMaxWidthA, in: 60...max(65, limits.maxWidth), step: 5).onChange(of: layoutSettings.bubbleMaxWidthA) { updatePreview() }; Text("\(Int(layoutSettings.bubbleMaxWidthA))") }
                    HStack { Text("Max Height"); Slider(value: $layoutSettings.bubbleMaxHeightA, in: 40...max(45, limits.maxHeight), step: 5).onChange(of: layoutSettings.bubbleMaxHeightA) { updatePreview() }; Text("\(Int(layoutSettings.bubbleMaxHeightA))") }
                    HStack { Text("Corner Radius"); Slider(value: $layoutSettings.cornerRadiusA, in: 0...30, step: 1.0).onChange(of: layoutSettings.cornerRadiusA) { updatePreview() }; Text("\(Int(layoutSettings.cornerRadiusA))") }
                    Toggle("Show Tail", isOn: $layoutSettings.showTailA).onChange(of: layoutSettings.showTailA) { updatePreview() }
                    if layoutSettings.showTailA { Toggle("Tail on Other Side", isOn: $layoutSettings.flipBalloonA).onChange(of: layoutSettings.flipBalloonA) { updatePreview() } }
                }
                HStack { Text("Opacity"); Slider(value: $layoutSettings.bubbleOpacityA, in: 0.1...1.0, step: 0.05).onChange(of: layoutSettings.bubbleOpacityA) { updatePreview() }; Text(String(format: "%.2f", layoutSettings.bubbleOpacityA)) }
                HStack { Text("Font Size"); Slider(value: $layoutSettings.fontSizeA, in: 4...36, step: 0.5).onChange(of: layoutSettings.fontSizeA) { updatePreview() }; Text(String(format: "%g", layoutSettings.fontSizeA)) }
                ColorPicker("Font Color", selection: $layoutSettings.fontColorA).onChange(of: layoutSettings.fontColorA) { updatePreview() }
                HStack { Text("Bubble X"); Slider(value: $layoutSettings.bubbleAx, in: limits.x, step: 1.0).onChange(of: layoutSettings.bubbleAx) { updatePreview() }; Text("\(Int(layoutSettings.bubbleAx))") }
                HStack { Text("Bubble Y"); Slider(value: $layoutSettings.bubbleAy, in: limits.y, step: 1.0).onChange(of: layoutSettings.bubbleAy) { updatePreview() }; Text("\(Int(layoutSettings.bubbleAy))") }
                // Nudges the text inside its bubble; rarely needed now that balloon images place text themselves
                DisclosureGroup("Text Offset") {
                    HStack { Text("X"); Slider(value: $layoutSettings.textOffsetX_A, in: -50...50, step: 1.0).onChange(of: layoutSettings.textOffsetX_A) { updatePreview() }; Text("\(Int(layoutSettings.textOffsetX_A))") }
                    HStack { Text("Y"); Slider(value: $layoutSettings.textOffsetY_A, in: -50...50, step: 1.0).onChange(of: layoutSettings.textOffsetY_A) { updatePreview() }; Text("\(Int(layoutSettings.textOffsetY_A))") }
                }
            }
        }
    }

    private func balloonSettingsB() -> some View {
        let limits = bubbleLimits("B")
        return Form {
            Section {
                balloonPicker(selection: Binding(get: { layoutSettings.activeBalloonB }, set: { layoutSettings.activeBalloonB = $0; balloonChosen($0, character: "B") }))
                // Only the settings that apply to the chosen kind of balloon
                if layoutSettings.activeBalloonB != "None" {
                    Toggle("Keep Balloon Shape", isOn: $layoutSettings.balloonFixedB)
                    if layoutSettings.balloonFixedB {
                        HStack { Text("Balloon Size"); Slider(value: $layoutSettings.balloonScaleB, in: 0.2...max(0.25, limits.maxScale), step: 0.05); Text(String(format: "%.2f", layoutSettings.balloonScaleB)) }
                    } else {
                        HStack { Text("Image Insets"); Slider(value: $layoutSettings.balloonInsetB, in: 5...60, step: 1.0); Text("\(Int(layoutSettings.balloonInsetB))") }
                        HStack { Text("Padding"); Slider(value: $layoutSettings.bubblePaddingB, in: 4...40, step: 1.0).onChange(of: layoutSettings.bubblePaddingB) { updatePreview() }; Text("\(Int(layoutSettings.bubblePaddingB))") }
                        HStack { Text("Max Width"); Slider(value: $layoutSettings.bubbleMaxWidthB, in: 60...max(65, limits.maxWidth), step: 5).onChange(of: layoutSettings.bubbleMaxWidthB) { updatePreview() }; Text("\(Int(layoutSettings.bubbleMaxWidthB))") }
                        HStack { Text("Max Height"); Slider(value: $layoutSettings.bubbleMaxHeightB, in: 40...max(45, limits.maxHeight), step: 5).onChange(of: layoutSettings.bubbleMaxHeightB) { updatePreview() }; Text("\(Int(layoutSettings.bubbleMaxHeightB))") }
                    }
                    Toggle("Flip Horizontally", isOn: $layoutSettings.flipBalloonB).onChange(of: layoutSettings.flipBalloonB) { updatePreview() }
                } else {
                    ColorPicker("Bubble Color", selection: $layoutSettings.bubbleColorB).onChange(of: layoutSettings.bubbleColorB) { updatePreview() }
                    HStack { Text("Padding"); Slider(value: $layoutSettings.bubblePaddingB, in: 4...40, step: 1.0).onChange(of: layoutSettings.bubblePaddingB) { updatePreview() }; Text("\(Int(layoutSettings.bubblePaddingB))") }
                    HStack { Text("Max Width"); Slider(value: $layoutSettings.bubbleMaxWidthB, in: 60...max(65, limits.maxWidth), step: 5).onChange(of: layoutSettings.bubbleMaxWidthB) { updatePreview() }; Text("\(Int(layoutSettings.bubbleMaxWidthB))") }
                    HStack { Text("Max Height"); Slider(value: $layoutSettings.bubbleMaxHeightB, in: 40...max(45, limits.maxHeight), step: 5).onChange(of: layoutSettings.bubbleMaxHeightB) { updatePreview() }; Text("\(Int(layoutSettings.bubbleMaxHeightB))") }
                    HStack { Text("Corner Radius"); Slider(value: $layoutSettings.cornerRadiusB, in: 0...30, step: 1.0).onChange(of: layoutSettings.cornerRadiusB) { updatePreview() }; Text("\(Int(layoutSettings.cornerRadiusB))") }
                    Toggle("Show Tail", isOn: $layoutSettings.showTailB).onChange(of: layoutSettings.showTailB) { updatePreview() }
                    if layoutSettings.showTailB { Toggle("Tail on Other Side", isOn: $layoutSettings.flipBalloonB).onChange(of: layoutSettings.flipBalloonB) { updatePreview() } }
                }
                HStack { Text("Opacity"); Slider(value: $layoutSettings.bubbleOpacityB, in: 0.1...1.0, step: 0.05).onChange(of: layoutSettings.bubbleOpacityB) { updatePreview() }; Text(String(format: "%.2f", layoutSettings.bubbleOpacityB)) }
                HStack { Text("Font Size"); Slider(value: $layoutSettings.fontSizeB, in: 4...36, step: 0.5).onChange(of: layoutSettings.fontSizeB) { updatePreview() }; Text(String(format: "%g", layoutSettings.fontSizeB)) }
                ColorPicker("Font Color", selection: $layoutSettings.fontColorB).onChange(of: layoutSettings.fontColorB) { updatePreview() }
                HStack { Text("Bubble X"); Slider(value: $layoutSettings.bubbleBx, in: limits.x, step: 1.0).onChange(of: layoutSettings.bubbleBx) { updatePreview() }; Text("\(Int(layoutSettings.bubbleBx))") }
                HStack { Text("Bubble Y"); Slider(value: $layoutSettings.bubbleBy, in: limits.y, step: 1.0).onChange(of: layoutSettings.bubbleBy) { updatePreview() }; Text("\(Int(layoutSettings.bubbleBy))") }
                // Nudges the text inside its bubble; rarely needed now that balloon images place text themselves
                DisclosureGroup("Text Offset") {
                    HStack { Text("X"); Slider(value: $layoutSettings.textOffsetX_B, in: -50...50, step: 1.0).onChange(of: layoutSettings.textOffsetX_B) { updatePreview() }; Text("\(Int(layoutSettings.textOffsetX_B))") }
                    HStack { Text("Y"); Slider(value: $layoutSettings.textOffsetY_B, in: -50...50, step: 1.0).onChange(of: layoutSettings.textOffsetY_B) { updatePreview() }; Text("\(Int(layoutSettings.textOffsetY_B))") }
                }
            }
        }
    }

    /// Reset Widget: every ghost's widget layout, the widget's playback and its background back to the defaults (ghosts,
    /// presets, the stage and App Settings are left alone), then the editor starts over
    private func resetToDefaults() {
        for key in GhostLayout.keys + BehaviorSettings.keys + BackgroundSettings.keys { defaults.removeObject(forKey: key) }
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("ghostLayout.") { defaults.removeObject(forKey: key) }
        clearWidgetSequence()
        WidgetCenter.shared.reloadAllTimelines()
        onReset()
    }
    private func loadSettings() {
        if let p = defaults.stringArray(forKey: "savedPresetsList") { presets = p }
        if let saved = defaults.string(forKey: "activeGhost") { activeGhost = saved }
        layoutSettings.load(from: defaults)
        behavior.load(from: defaults)
        backgroundSettings.load(from: defaults)
    }
    private func saveSettings() {
        // (A ghost's shell is saved at once, in the Ghost Library or the stage's menu, not here.)
        // Each ghost's layout: those switched away from since the last save, and the current one
        for (ghost, layout) in pendingLayouts { GhostLayout.save(layout, for: ghost, defaults: defaults) }
        pendingLayouts = [:]
        GhostLayout.save(currentLayout(), for: activeGhost, defaults: defaults)
        defaults.set(activeGhost, forKey: "activeGhost")
        // Also saved globally: the widget falls back on these for a ghost without its own layout
        layoutSettings.save(to: defaults)
        behavior.save(to: defaults)
        backgroundSettings.save(to: defaults)
    }

    /// A preset is saved as one entry, "preset.<name>": the ghost, its shell and the whole layout (GhostLayout.keys:
    /// characters, balloons, text and the choice menu)
    private static let presetPrefix = "preset."
    /// Presets from before were saved as separate "preset_<name>_<setting>" entries, with fewer settings
    private static let legacyPresetKeys = GhostLayout.keys + ["activeGhost", "bubbleOpacity", "fontSize", "bubblePadding", "fontColorHex", "bubbleColorHex"]

    private func savePreset(name: String) {
        defaults.set(["ghost": activeGhost, "shell": activeShell, "layout": currentLayout()], forKey: Self.presetPrefix + name)
        removeLegacyPreset(name)
        if !presets.contains(name) { presets.append(name); defaults.set(presets, forKey: "savedPresetsList") }
        savedPreset = ""
    }

    /// Loads a preset and applies it straight away (switching to its ghost, if that's still installed)
    private func loadPreset(name: String) {
        var ghost = activeGhost, shell: String?, layout = [String: Any]()
        if let saved = defaults.dictionary(forKey: Self.presetPrefix + name), let l = saved["layout"] as? [String: Any] {
            ghost = saved["ghost"] as? String ?? ghost
            shell = saved["shell"] as? String
            layout = l
        } else {
            // An older preset: read what it has and save it in the current form
            let px = "preset_\(name)_"
            guard defaults.object(forKey: px + "bubbleOpacityA") != nil || defaults.object(forKey: px + "bubbleOpacity") != nil else { return }
            ghost = defaults.string(forKey: px + "activeGhost") ?? ghost
            for key in GhostLayout.keys { if let v = defaults.object(forKey: px + key) { layout[key] = v } }
            // From before bubbles were set per character
            for (shared, a, b) in [("bubbleOpacity", "bubbleOpacityA", "bubbleOpacityB"), ("fontSize", "fontSizeA", "fontSizeB"),
                                   ("bubblePadding", "bubblePaddingA", "bubblePaddingB"), ("fontColorHex", "fontColorHexA", "fontColorHexB"),
                                   ("bubbleColorHex", "bubbleColorHexA", "bubbleColorHexB")] {
                guard let v = defaults.object(forKey: px + shared) else { continue }
                if layout[a] == nil { layout[a] = v }
                if layout[b] == nil { layout[b] = v }
            }
            defaults.set(["ghost": GhostFactory.normalize(ghost), "layout": layout], forKey: Self.presetPrefix + name)
            removeLegacyPreset(name)
        }
        ghost = GhostFactory.normalize(ghost)
        if availableGhosts.contains(ghost) { switchGhost(to: ghost) }
        applyLayout(layout)
        // The preset may switch ghost: pick up that ghost's shells, then the preset's shell if it's still there
        fetchShells()
        if let shell = shell, availableShells.contains(shell) { activeShell = shell; GhostLibrary.setShell(shell, for: activeGhost) }
        saveToWidget()
    }

    private func deletePreset(at offsets: IndexSet) {
        for name in offsets.map({ presets[$0] }) {
            defaults.removeObject(forKey: Self.presetPrefix + name)
            removeLegacyPreset(name)
        }
        presets.remove(atOffsets: offsets); defaults.set(presets, forKey: "savedPresetsList")
    }

    private func removeLegacyPreset(_ name: String) {
        for key in Self.legacyPresetKeys { defaults.removeObject(forKey: "preset_\(name)_\(key)") }
    }
}

