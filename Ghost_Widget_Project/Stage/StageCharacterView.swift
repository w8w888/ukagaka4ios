import SwiftUI
import UIKit

/// One character on the stage: its animation player and the shell's images
final class StageCharacter {
    /// 0 the main character (sakura), 1 the partner (kero)
    let index: Int
    let assets: StageAssets
    let player: SerikoPlayer

    /// The character's usual surface, shown when a script asks for one the shell doesn't have: 0 and 10 for the main
    /// two, the shell's `charN.seriko.defaultsurface` for the others (or none until the script gives one)
    let defaultSurface: Int

    init(index: Int, assets: StageAssets, now: Date = Date()) {
        self.index = index
        self.assets = assets
        defaultSurface = index == 0 ? 0 : index == 1 ? 10 : assets.defaultSurface(character: index) ?? -1
        player = SerikoPlayer(shell: assets.seriko, surface: defaultSurface, now: now)
    }

    /// Changes expression (\s[n]); a surface the shell has no image for falls back to the usual one, as in the widget
    func setSurface(_ id: Int, now: Date = Date()) {
        // An alias shows one of the surfaces it stands for (sakura.surface.alias)
        let id = assets.aliases.resolve(id, character: index)
        let shown = assets.hasImage(id) || defaultSurface < 0 ? id : defaultSurface
        if shown != player.surface { player.setSurface(shown, now: now) }
    }

    /// The size the character is laid out at, in the shell's pixels: its usual surface's
    var size: CGSize { assets.image(defaultSurface)?.size ?? assets.image(player.surface)?.size ?? CGSize(width: 1, height: 1) }

    /// The see-through margins left and right of the usual surface, in the shell's pixels: the stage lets these
    /// overlap the other character and the screen's edge, so only what's drawn takes room
    var margins: (left: Double, right: Double) {
        guard let span = assets.visibleSpan(defaultSurface >= 0 ? defaultSurface : player.surface) else { return (0, 0) }
        return (span.left, max(Double(size.width) - span.right, 0))
    }

    /// The width that shows anything, in the shell's pixels
    var visibleWidth: Double { max(Double(size.width) - margins.left - margins.right, 1) }

    /// Whether the shell has this character at all (a ghost without a partner has no surface10)
    var exists: Bool { assets.hasImage(defaultSurface) }
}

/// Draws a stage character, advancing its animations every frame while `active`. The picture is drawn again only
/// when what it shows changes: most frames nothing does.
struct StageCharacterView: View {
    let character: StageCharacter
    /// Points per shell pixel
    let scale: CGFloat
    var active = true

    var body: some View {
        let size = character.size
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !active)) { timeline in
            let player = character.player
            let _ = player.advance(to: timeline.date)
            StageCharacterPicture(character: character, scale: scale, layers: player.layers, offset: player.offset)
                .equatable()
        }
        .frame(width: size.width * scale, height: size.height * scale)
        .accessibilityHidden(true)
    }
}

/// One frame of a character: its layers, drawn as SSP blends them
struct StageCharacterPicture: View, Equatable {
    let character: StageCharacter
    let scale: CGFloat
    let layers: [SerikoPlayer.Layer]
    let offset: (x: Double, y: Double)

    static func == (a: Self, b: Self) -> Bool {
        a.character === b.character && a.scale == b.scale && a.layers == b.layers && a.offset == b.offset
    }

    var body: some View {
        Canvas { context, _ in
            let (dx, dy) = offset
            for layer in layers {
                guard let image = character.assets.image(layer.surface) else { continue }
                let rect = CGRect(x: (layer.x + dx) * scale, y: (layer.y + dy) * scale,
                                  width: image.size.width * scale, height: image.size.height * scale)
                // Each method blends as SSP does: over what's drawn only (overlayfast), under it (interpolate),
                // cutting it (reduce), or in its place, see-through parts too (replace)
                switch layer.method {
                case "overlayfast": context.blendMode = .sourceAtop
                case "interpolate": context.blendMode = .destinationOver
                case "reduce": context.blendMode = .destinationIn
                case "replace": context.blendMode = .copy
                default: context.blendMode = .normal
                }
                context.draw(Image(uiImage: image), in: rect)
                context.blendMode = .normal
            }
        }
    }
}
