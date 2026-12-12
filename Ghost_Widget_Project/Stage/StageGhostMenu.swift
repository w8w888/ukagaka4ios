import SwiftUI
import UIKit

/// Whose menu is open on the stage
struct StageMenuRequest: Identifiable, Equatable {
    let character: Int
    var id: Int { character }
}

/// A site a ghost recommends (its `sakura.recommendsites`, `kero.recommendsites` and `sakura.portalsites`
/// resources): what SSP lists in its right-click menu
struct GhostSite: Identifiable, Equatable {
    let name: String
    let url: URL
    /// What the ghost says when it's chosen, if anything
    let talk: String?
    var id: String { name + url.absoluteString }

    /// A site list as SSP reads it: entries separated by byte 2, each `name`, `URL`, `banner`, `talk` separated by byte 1.
    /// A "-" entry is a separator, and entries without a web address are left out.
    static func list(_ resource: String?) -> [GhostSite] {
        guard let resource, !resource.isEmpty else { return [] }
        return resource.components(separatedBy: "\u{2}").compactMap { entry in
            let fields = entry.components(separatedBy: "\u{1}")
            guard fields.count >= 2, fields[0] != "-", let url = URL(string: fields[1].trimmingCharacters(in: .whitespaces)),
                  url.scheme == "http" || url.scheme == "https" else { return nil }
            let talk = fields.count > 3 && !fields[3].isEmpty ? fields[3] : nil
            return GhostSite(name: fields[0], url: url, talk: talk)
        }
    }
}

/// The stage's own menu for a ghost, as a desktop baseware's right-click menu: the ghost's recommended sites, its
/// shells, talking to it, and taking it off the stage
struct StageGhostMenu: View {
    @ObservedObject var stage: StageModel
    let character: Int
    var onRemove: (() -> Void)?
    @State private var recommended: [GhostSite] = []
    @State private var portals: [GhostSite] = []
    @State private var talkingTo = false
    @State private var said = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { talkingTo = true } label: { Label("Talk to \(stage.ghost)…", systemImage: "text.bubble") }
                }
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "person.fill").font(.caption).foregroundStyle(.secondary)
                        Slider(value: $stage.stageSize, in: StageModel.sizeRange)
                        Image(systemName: "person.fill").font(.title3).foregroundStyle(.secondary)
                    }
                    if abs(stage.stageSize - 1) > 0.01 {
                        Button("Usual Size") { withAnimation { stage.stageSize = 1 } }
                    }
                    if !stage.places.isEmpty {
                        Button("Put Back Where They Stood") { withAnimation { stage.putBack() } }
                    }
                } header: {
                    Text("Size on the Stage")
                } footer: {
                    Text("Press and hold a character, then drag, to move it. Only on the stage: the widget keeps its own sizes and places, set in Settings.")
                }
                if !recommended.isEmpty {
                    Section("Recommended") { ForEach(recommended) { site in siteRow(site) } }
                }
                if !portals.isEmpty {
                    Section("Portals") { ForEach(portals) { site in siteRow(site) } }
                }
                ForEach(Array(Set(stage.dressUp.parts.map(\.character))).sorted(), id: \.self) { character in
                    Section {
                        ForEach(stage.dressUp.categories(character: character), id: \.self) { category in
                            dressUpRow(character: character, category: category)
                        }
                    } header: {
                        Text(character == 0 ? "Dress-Up" : character == 1 ? "Partner's Dress-Up" : "Character \(character)'s Dress-Up")
                    } footer: {
                        if character == stage.dressUp.parts.map(\.character).max() {
                            Text("On the stage. The widget shows what the shell puts on by default.")
                        }
                    }
                }
                Section {
                    StageBalloonPicker(ghost: stage.ghost) { stage.balloonChanged() }
                } footer: {
                    Text("On the stage. The widget's balloons are set in the Widget Editor.")
                }
                if stage.shells.count > 1 {
                    Section("Shell") {
                        ForEach(stage.shells, id: \.self) { shell in
                            Button {
                                dismiss()
                                stage.changeShell(shell)
                            } label: {
                                if shell == stage.shell { Label(shell, systemImage: "checkmark") } else { Text(shell) }
                            }
                        }
                    }
                }
                Section {
                    if let onAbout = stage.onAbout {
                        Button { dismiss(); onAbout() } label: { Label("About This Ghost…", systemImage: "info.circle") }
                    }
                    if let onRemove {
                        Button(role: .destructive) { dismiss(); onRemove() } label: { Label("Take Off the Stage", systemImage: "xmark.circle") }
                    }
                }
            }
            .navigationTitle(stage.ghost)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .alert("Talk to \(stage.ghost)", isPresented: $talkingTo) {
                TextField("Say something", text: $said)
                Button("Send") {
                    let text = said
                    said = ""
                    dismiss()
                    stage.communicate(text)
                }
                Button("Cancel", role: .cancel) { said = "" }
            }
        }
        .task {
            let side = character == 0 ? "sakura" : "kero"
            recommended = GhostSite.list(await stage.brain?.resource("\(side).recommendsites"))
            portals = character == 0 ? GhostSite.list(await stage.brain?.resource("sakura.portalsites")) : []
        }
    }

    /// One category of a character's dress-up: switches for one that allows several parts, else a choice of one
    @ViewBuilder private func dressUpRow(character: Int, category: String) -> some View {
        let parts = stage.dressUp.parts(character: character).filter { $0.category == category }
        let options = stage.dressUp.options(character: character, category: category)
        let worn = stage.worn[character] ?? []
        if options.contains("multiple") || parts.count == 1 && !options.contains("mustselect") {
            ForEach(parts, id: \.id) { part in
                Toggle(parts.count == 1 ? "\(category): \(part.name)" : part.name,
                       isOn: Binding(get: { worn.contains(part.id) }, set: { stage.wear(part, $0) }))
            }
        } else {
            Picker(category, selection: Binding(
                get: { parts.first { worn.contains($0.id) }?.id ?? -1 },
                set: { id in
                    if let part = parts.first(where: { $0.id == id }) { stage.wear(part, true) }
                    else { stage.bind(character: character, category: category, part: "", value: nil) }
                })) {
                if !options.contains("mustselect") { Text("None").tag(-1) }
                ForEach(parts, id: \.id) { Text($0.name).tag($0.id) }
            }
        }
    }

    private func siteRow(_ site: GhostSite) -> some View {
        Button {
            dismiss()
            if let talk = site.talk { stage.play(talk) }
            stage.openURL(site.url)
        } label: {
            Label(site.name, systemImage: "safari")
        }
    }
}

/// A ghost's balloon on the stage: the same as the widget's, the plain bubble, or one of the installed balloons
struct StageBalloonPicker: View {
    let ghost: String
    var onChange: () -> Void = {}
    @State private var choice: String?

    var body: some View {
        Picker("Balloon on the Stage", selection: Binding(get: { choice ?? "" }, set: { value in
            choice = value.isEmpty ? nil : value
            StageBalloonStyle.setChoice(choice, for: ghost)
            onChange()
        })) {
            Text("Same as the Widget").tag("")
            Text("Plain Bubble").tag("None")
            ForEach(StageBalloonStyle.installed(), id: \.self) { Text($0).tag($0) }
        }
        .onAppear { choice = StageBalloonStyle.choice(ghost) }
    }
}

extension View {
    /// A mouse wheel or trackpad scrolling over the view (iPad): where, and how many notches up (positive) or down
    func wheel(_ action: @escaping (CGPoint, Int) -> Void) -> some View {
        #if canImport(UIKit)
        gesture(WheelScroll(action: action))
        #else
        self
        #endif
    }

    /// Two fingers tapping the view: where, in its own coordinates (the stage's right click)
    func twoFingerTap(_ action: @escaping (CGPoint) -> Void) -> some View {
        #if canImport(UIKit)
        gesture(TwoFingerTap(action: action))
        #else
        self
        #endif
    }
}

#if canImport(UIKit)
/// A UIKit two-finger tap, which SwiftUI's gestures don't offer
struct TwoFingerTap: UIGestureRecognizerRepresentable {
    let action: (CGPoint) -> Void

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        let recognizer = UITapGestureRecognizer()
        recognizer.numberOfTouchesRequired = 2
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UITapGestureRecognizer, context: Context) {
        guard recognizer.state == .ended else { return }
        action(context.converter.localLocation)
    }
}

/// Scrolling with a mouse wheel or trackpad, not a finger (which drags and strokes): a notch for every `step` points
struct WheelScroll: UIGestureRecognizerRepresentable {
    let action: (CGPoint, Int) -> Void
    static let step: CGFloat = 40

    final class Coordinator { var counted: CGFloat = 0 }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.allowedScrollTypesMask = .all
        recognizer.allowedTouchTypes = []
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began:
            context.coordinator.counted = 0
        case .changed:
            // Content pulled down is the wheel turned up, as on a desktop
            let notches = Int((recognizer.translation(in: recognizer.view).y - context.coordinator.counted) / Self.step)
            guard notches != 0 else { return }
            context.coordinator.counted += CGFloat(notches) * Self.step
            action(context.converter.localLocation, notches)
        default:
            break
        }
    }
}
#endif
