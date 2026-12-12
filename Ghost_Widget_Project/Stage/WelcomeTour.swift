import SwiftUI
import Combine
import UIKit

/// The first-launch tour: Mr. Beaver and Beaver Baby, live on a stage, walk through the app. Each step's lines go
/// with a card showing the part of the app they're about. Shown once (`doneKey`); About replays it.
struct WelcomeTour: View {
    static let doneKey = "welcomeTourDone"
    static let beaver = "Mr. Beaver"

    let onFinish: () -> Void
    @StateObject private var tour = TourModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            StageBackground()
            VStack(spacing: 0) {
                header
                Group {
                    if let stage = tour.stage {
                        StageStage(stage: stage, active: scenePhase == .active, topInset: 0)
                    } else {
                        VStack(spacing: 12) {
                            ProgressView()
                            Text("Mr. Beaver is setting up…").font(.callout).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(maxHeight: .infinity)
                TourCard(step: tour.step)
                    .padding(.horizontal, 20)
                    .id(tour.index)
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                            removal: .move(edge: .leading).combined(with: .opacity)))
                controls
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                    .padding(.bottom, 8)
            }
        }
        .task { await tour.waitForBeaver() }
        .onChange(of: tour.index) { tour.playStep() }
    }

    private var header: some View {
        HStack {
            // One dot per step, the current one long
            HStack(spacing: 6) {
                ForEach(tour.steps.indices, id: \.self) { i in
                    Capsule().fill(i == tour.index ? Color.accentColor : Color.secondary.opacity(0.3))
                        .frame(width: i == tour.index ? 22 : 7, height: 7)
                }
            }
            .animation(.spring(duration: 0.35), value: tour.index)
            .accessibilityElement()
            .accessibilityLabel("Step \(tour.index + 1) of \(tour.steps.count)")
            Spacer()
            if !tour.isLast {
                Button("Skip", action: finish).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }

    private var controls: some View {
        HStack(spacing: 12) {
            if tour.index > 0 {
                Button { withAnimation(.easeInOut(duration: 0.3)) { tour.index -= 1 } } label: {
                    Image(systemName: "chevron.left").font(.headline).frame(width: 52, height: 52)
                }
                .buttonStyle(.bordered).buttonBorderShape(.circle)
                .accessibilityLabel("Back")
            }
            Button {
                if tour.isLast { finish() } else { withAnimation(.easeInOut(duration: 0.3)) { tour.index += 1 } }
            } label: {
                Text(tour.isLast ? "Get Started" : "Next").font(.headline).frame(maxWidth: .infinity).frame(height: 52)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
        }
    }

    private func finish() {
        GhostFactory.sharedDefaults?.set(true, forKey: Self.doneKey)
        tour.stage?.player.stop()
        onFinish()
    }
}

/// What the tour shows and plays
@MainActor
final class TourModel: ObservableObject {
    @Published private(set) var stage: StageModel?
    @Published var index = 0
    let steps: [TourStep] = TourStep.all

    init() {
        #if DEBUG
        // Debug: `-tourStep N` starts at step N (for screenshots)
        index = min(max(UserDefaults.standard.integer(forKey: "tourStep"), 0), steps.count - 1)
        #endif
    }

    var step: TourStep { steps[index] }
    var isLast: Bool { index == steps.count - 1 }

    /// On a first launch Mr. Beaver is still being installed: wait for him, then start
    func waitForBeaver() async {
        while stage == nil, !Task.isCancelled {
            if GhostFactory.isInstalled(WelcomeTour.beaver), let model = StageModel(ghost: WelcomeTour.beaver) {
                model.brain = TourBrain()
                // A step's lines stay up until you move on
                model.player.balloonTimeout = 24 * 3600
                stage = model
                playStep()
                return
            }
            try? await Task.sleep(for: .milliseconds(400))
        }
    }

    func playStep() { stage?.play(step.script) }
}

/// The tour's lines are scripted; the beavers still react when tapped, and the last step's name box is answered
@MainActor
final class TourBrain: StageBrain {
    private var taps = 0
    func boot(instead: StageBoot?) async -> String? { nil }
    func tick(canTalk: Bool, now: Date) async -> String? { nil }

    func tap(character: Int, part: String) async -> String? {
        taps += 1
        if character == 1 {
            return [#"\1\s[13]Hey! That's my propeller zone!\0\s[5]Just like that. In the widget too."#,
                    #"\1\s[12]Head pats are my favorite.\0\s[6]Don't encourage that."#][taps % 2]
        }
        return [#"\0\s[7]Yes. Exactly. In the widget, tapping me opens the tour menu."#,
                #"\0\s[5]That's a tap. You're a natural.\1\s[10]Now try it on the Home Screen!"#][taps % 2]
    }

    func stroke(character: Int, part: String) async -> String? {
        character == 1 ? #"\1\s[16]Ehehe. Again!"# : #"\0\s[2]Pats. Not on the job, please."#
    }

    func choose(_ link: StageLink) async -> String? { nil }

    func answer(input: StageInput, text: String?) async -> String? {
        let name = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            return #"\0\s[0]No name? Fine. Mysterious.\1\s[10]You can tell us later, on the Ghosts page!"#
        }
        GhostFactory.sharedDefaults?.set(name, forKey: "userName")
        let safe = name.replacingOccurrences(of: "\\", with: "")
        return "\\1\\s[13]\(safe)! Great name!\\0\\s[0]Nice to meet you, \(safe). You can change it later on the Ghosts page."
    }

    func raise(_ event: String, references: [String]) async -> String? { nil }
    func close(showGoodbye: Bool) async -> String? { nil }
}

/// One step of the tour: the beavers' lines, and the card about the part of the app they mean
struct TourStep {
    enum Illustration {
        case hero
        case addWidget
        case tapping
        case rows([(icon: String, title: String)])
        case apply
        case topBar
        case name
        case done
    }

    let title: String
    let detail: String
    let illustration: Illustration
    let script: String

    static var all: [TourStep] {
        var steps: [TourStep] = [
            TourStep(title: "Ghosts on your Home Screen",
                     detail: "Characters from the desktop ukagaka world, talking in a widget.",
                     illustration: .hero,
                     script: #"\1\s[13]Hi! Hi!\0\s[0]Oh. You're here.\w8 I'm Mr. Beaver.\w5 This is my kid.\1\s[13]Beaver Baby! We live in your widget now!\0\s[5]Hard hat's on.\w5 Quick tour."#),
            TourStep(title: "This is the stage",
                     detail: "Ghosts live here. Two fingers on a ghost opens its menu. Ghosts, at the top right, brings more out: swipe to visit them, pinch to see them all.",
                     illustration: .topBar,
                     script: #"\0\s[5]This is the stage.\w5 Our home in the app.\1\s[13]Tap us! Two fingers for the menu!\0\s[5]Ghosts, at the top right, brings out more of us.\w5 Swipe sideways to visit.\w5 Pinch to see everyone."#),
            TourStep(title: "Add the widget",
                     detail: "Touch and hold the Home Screen, tap Edit, then Add Widget, and search for Ukagaka Widget.",
                     illustration: .addWidget,
                     script: #"\0\s[5]First, put us on your Home Screen.\1\s[10]Hold down on an empty spot, tap Edit, then Add Widget!\0\s[5]Search for Ukagaka.\w5 Medium or large.\w5 We need legroom."#),
            TourStep(title: "Tap to talk",
                     detail: "Tap the widget to skip ahead. Tap a character's head for a reaction. Questions come with buttons.",
                     illustration: .tapping,
                     script: #"\1\s[13]Tap anywhere on the widget to skip ahead!\0\s[5]Tap our heads for reactions.\w5 Mine opens the tour menu.\n\s[6]Questions come with buttons.\w5 Tap one.\w5 We answer.\1\s[10]Try it! Tap us right here!"#),
            TourStep(title: "Your ghosts",
                     detail: "The menu at the top left, then Ghosts: import more from .nar and .zip files, choose who's on the stage and the widget, and change their shells (outfits).",
                     illustration: .rows([("person.2.fill", "Ghosts"), ("tshirt.fill", "Shell")]),
                     script: #"\0\s[5]Ghosts are characters like us.\w5 Menu at the top left, then Ghosts.\1\s[10]You can import more! Old desktop ghosts come as .nar or .zip files!\0\s[5]Each ghost has a page.\w5 Stage, widget, outfit.\w5 All there."#),
            TourStep(title: "The widget's look",
                     detail: "Menu, then Widget. Its preview is the widget: tap or drag a balloon or a character to change it.",
                     illustration: .rows([("bubble.left.fill", "Balloons"), ("square.3.layers.3d", "Layers")]),
                     script: #"\0\s[5]Menu, then Widget.\w5 The preview up top is the widget.\w5 Live.\1\s[13]Tap a balloon in it to change it! Drag us around!\0\s[5]Balloons swaps speech bubbles.\w5 Layers decides who stands in front."#),
            TourStep(title: "Save to Widget",
                     detail: "Changes in the Widget Editor reach the widget when you tap Save to Widget, at its top right. Everything else saves by itself.",
                     illustration: .apply,
                     script: #"\0\s[6]Important part.\w5 Widget changes reach the widget when you press Save to Widget.\1\s[10]Top right!\0\s[5]Everything else saves itself.\w5 Presets keep a whole look for later."#),
            TourStep(title: "Pace and quiet",
                     detail: "Menu, then Settings: your name and birthday, the language, greetings and Quiet Hours (for the stage too), and the stage's background.",
                     illustration: .rows([("gearshape.fill", "Settings"), ("text.bubble", "Conversation Log")]),
                     script: #"\0\s[5]Settings is about you.\w5 And the time of day.\1\s[12]Quiet Hours! No hourly shouting at night.\0\s[5]The stage's background is there too.\w5 Missed something?\w5 The Conversation Log has it."#),
        ]
        steps += [
            TourStep(title: "What should we call you?",
                     detail: "Ghosts that know your name use it. You can change it later in Settings.",
                     illustration: .name,
                     script: #"\0\s[0]Last thing.\w5 What should we call you?\![open,inputbox,TourName,-1]"#),
            TourStep(title: "You're all set",
                     detail: "Mr. Beaver is already in your widget. Tap his head there any time for the tour menu, and come back to the stage whenever you like.",
                     illustration: .done,
                     script: #"\0\s[0]That's the tour.\w5 Hat's off.\1\s[13]See you on the Home Screen!"#),
        ]
        return steps
    }
}

/// The card under the stage: what this step is about, drawn like the part of the app it means
struct TourCard: View {
    let step: TourStep

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            illustration
                .frame(maxWidth: .infinity)
                .frame(height: 92)
            VStack(alignment: .leading, spacing: 6) {
                Text(step.title).font(.title3.weight(.semibold))
                Text(step.detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.12)))
    }

    @ViewBuilder private var illustration: some View {
        switch step.illustration {
        case .hero:
            HStack(spacing: 10) {
                Image(systemName: "sparkles").font(.system(size: 34)).foregroundStyle(.yellow)
                MockWidget(lines: ["We live here now.", "Rent's free."])
            }
        case .addWidget:
            HStack(spacing: 14) {
                MockPill(icon: "hand.point.up.left.fill", text: "Hold")
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                MockPill(icon: "plus", text: "Add Widget")
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                MockPill(icon: "magnifyingglass", text: "Ukagaka")
            }
        case .tapping:
            ZStack(alignment: .bottomTrailing) {
                MockWidget(lines: ["Tap to skip ahead!", "Tap my head!"], choice: "Show me around")
                Image(systemName: "hand.tap.fill").font(.system(size: 30)).foregroundStyle(Color.accentColor)
                    .offset(x: 10, y: 6).symbolEffect(.pulse)
            }
        case .rows(let rows):
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    HStack(spacing: 12) {
                        Image(systemName: row.icon).font(.callout).foregroundStyle(.white)
                            .frame(width: 28, height: 28).background(RoundedRectangle(cornerRadius: 7).fill(Color.accentColor))
                        Text(row.title).font(.body)
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 14).frame(height: 44)
                    if i < rows.count - 1 { Divider().padding(.leading, 54) }
                }
            }
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(uiColor: .secondarySystemGroupedBackground)))
            .frame(maxWidth: 300)
        case .apply:
            HStack {
                Text("Widget").font(.headline)
                Spacer()
                Text("Save to Widget").font(.headline).foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule().stroke(Color.accentColor, lineWidth: 2))
            }
            .padding(.horizontal, 16).frame(height: 52)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(uiColor: .secondarySystemGroupedBackground)))
            .frame(maxWidth: 320)
        case .topBar:
            HStack(spacing: 10) {
                Image(systemName: "line.3.horizontal").font(.headline).frame(width: 40, height: 40)
                    .background(Circle().fill(Color(uiColor: .secondarySystemGroupedBackground)))
                Spacer()
                Label("Ghosts", systemImage: "person.2.fill").font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12).frame(height: 40)
                    .background(Capsule().fill(Color(uiColor: .secondarySystemGroupedBackground)))
                Image(systemName: "hand.tap.fill").font(.title3).foregroundStyle(Color.accentColor).overlay(alignment: .topTrailing) {
                    Text("2").font(.caption2.bold()).foregroundStyle(.white).padding(3).background(Circle().fill(Color.accentColor)).offset(x: 8, y: -6)
                }
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: 320)
        case .name:
            Image(systemName: "person.crop.circle.badge.questionmark").font(.system(size: 54)).foregroundStyle(Color.accentColor)
        case .done:
            Image(systemName: "checkmark.seal.fill").font(.system(size: 54)).foregroundStyle(.green)
        }
    }
}

/// A small widget, drawn: two speech bubbles (and a choice)
private struct MockWidget: View {
    let lines: [String]
    var choice: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                Text(line).font(.caption2).foregroundStyle(.black).padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Capsule().fill(.white.opacity(0.92)))
                    .frame(maxWidth: .infinity, alignment: i == 0 ? .trailing : .leading)
            }
            if let choice {
                Text(choice).font(.caption2.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(Color.accentColor))
            }
        }
        .padding(10)
        .frame(width: 190, height: 88)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(LinearGradient(colors: [Color(red: 0.55, green: 0.75, blue: 0.95), Color(red: 0.6, green: 0.85, blue: 0.6)],
                                 startPoint: .top, endPoint: .bottom)))
    }
}

private struct MockPill: View {
    let icon: String
    let text: String
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.title3).foregroundStyle(Color.accentColor)
            Text(text).font(.caption2.weight(.medium))
        }
        .frame(width: 76, height: 70)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(uiColor: .secondarySystemGroupedBackground)))
    }
}
