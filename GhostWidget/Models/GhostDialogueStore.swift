import Foundation
import WidgetKit

class GhostDialogueStore {
    static let shared = GhostDialogueStore()
    var ghostName: String {
        let defaults = GhostFactory.sharedDefaults
        return GhostFactory.normalize(defaults?.string(forKey: "activeGhost") ?? GhostFactory.defaultGhostName)
    }

    func conversations(for ghostName: String) -> [GhostConversation] {
        let groupGroup = GhostFactory.containerURL
        let ghost = GhostFactory.getGhost(name: ghostName)
        let convos = ghost.getConversations(groupURL: groupGroup, bundle: Bundle.main)
        if !convos.isEmpty { return convos }
        return [GhostConversation(charA_text: "こんにちは！", charA_surface: "surface0", charB_text: "どうも", charB_surface: "surface10")]
    }
    
    /// A random line of `ghost` with its ${entry} words filled in (for the widget gallery placeholder/snapshot).
    func randomConversation(ghost: String) -> GhostConversation {
        let ev = conversations(for: ghost)
        let groupURL = GhostFactory.containerURL
        let userName = GhostDictionary.userName(ghostName: ghost, groupURL: groupURL)
        return GhostDictionary.load(ghostName: ghost, groupURL: groupURL).expand(ev.randomElement() ?? ev[0], userName: userName)
    }

    /// Ghosts installed in the app (the defaults first), for choosing one per widget
    var installedGhosts: [String] { GhostFactory.installedGhostNames() }
}
