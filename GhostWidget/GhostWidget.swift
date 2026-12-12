import WidgetKit
import SwiftUI
import AppIntents
import UIKit

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 6: (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        default: (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(.sRGB, red: Double(r)/255, green: Double(g)/255, blue: Double(b)/255, opacity: Double(a)/255)
    }
}







struct GhostWidget: Widget {
    let kind: String = "GhostWidget"





    
    var body: some WidgetConfiguration {
        // Each widget can show its own ghost (Edit Widget > Ghost)
        AppIntentConfiguration(kind: kind, intent: GhostWidgetConfiguration.self, provider: Provider()) { entry in
            let view = GhostWidgetEntryView(entry: entry)
            view.containerBackground(for: .widget) { view.backgroundView() }
        }
        .configurationDisplayName("Ukagaka Widget")
        .description("Your desktop mascot, now on your home screen.")
        .supportedFamilies([.systemLarge])
        .contentMarginsDisabled()
    }
}

/// A ghost to show on a widget
struct GhostEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Ghost"
    static var defaultQuery = GhostQuery()
    var id: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(id)") }
}

struct GhostQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [GhostEntity] { identifiers.map { GhostEntity(id: $0) } }
    func suggestedEntities() async throws -> [GhostEntity] { GhostDialogueStore.shared.installedGhosts.map { GhostEntity(id: $0) } }
}

/// Edit Widget: which ghost this widget shows. Unset = the ghost selected in the app (as before).
struct GhostWidgetConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Ghost"
    static var description = IntentDescription("Choose which ghost this widget shows. Leave it empty to show the ghost selected in the app.")

    @Parameter(title: "Ghost") var ghost: GhostEntity?

    init() {}
}

struct NextTopicIntent: AppIntent {
    static var title: LocalizedStringResource = "Next Topic"
    static var description = IntentDescription("Advances the ghost's conversation.")
    
    /// The tapped widget's ghost (playback is kept per ghost)
    @Parameter(title: "Ghost", default: "") var ghost: String

    init() {}
    init(ghost: String) { self.ghost = ghost }
    
    func perform() async throws -> some IntentResult {
        // WidgetKit reloads the timeline after this returns; the flag tells Provider the reload came from a tap
        // (skip to the next message / start new topics) rather than from the app or the system.
        GhostFactory.sharedDefaults?.set(true, forKey: WidgetPlayback.key(WidgetPlayback.advanceKey, ghost))
        return .result()
    }
}

/// Tapping one of the choices a ghost offers (SakuraScript \q)
struct ChoiceIntent: AppIntent {
    static var title: LocalizedStringResource = "Choose"
    static var description = IntentDescription("Answers the ghost's question.")

    @Parameter(title: "Choice", default: "") var choiceID: String
    @Parameter(title: "Ghost", default: "") var ghost: String

    init() {}
    init(id: String, ghost: String) { self.choiceID = id; self.ghost = ghost }

    func perform() async throws -> some IntentResult {
        // Provider reads this on the reload that follows and opens a new round with what the choice leads to
        GhostFactory.sharedDefaults?.set(choiceID, forKey: WidgetPlayback.key(WidgetPlayback.choiceKey, ghost))
        return .result()
    }
}

/// Tapping a hit region on a character (head, face, ...) or, for ghosts without regions, the character itself.
struct TouchIntent: AppIntent {
    static var title: LocalizedStringResource = "Touch Character"
    static var description = IntentDescription("Plays the ghost's reaction to being touched.")

    /// 0 = Character A, 1 = Character B
    @Parameter(title: "Character", default: 0) var character: Int
    /// Hit region name as the shell writes it ("Head", "Face", ...); empty = anywhere on the character. Converted
    /// reactions are looked up lowercased; a ghost on its engine gets the name as is.
    @Parameter(title: "Part", default: "") var part: String
    @Parameter(title: "Ghost", default: "") var ghost: String

    init() {}
    init(character: Int, part: String, ghost: String) {
        self.character = character
        self.part = part
        self.ghost = ghost
    }

    func perform() async throws -> some IntentResult {
        // Provider reads this on the reload that follows and opens a new batch with the reaction
        GhostFactory.sharedDefaults?.set(part.isEmpty ? "\(character)" : "\(character).\(part)", forKey: WidgetPlayback.key(WidgetPlayback.touchKey, ghost))
        return .result()
    }
}
