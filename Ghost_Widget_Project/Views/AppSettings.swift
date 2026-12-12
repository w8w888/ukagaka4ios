import SwiftUI
import WidgetKit
import PhotosUI

/// Things about you and the whole app (App_Layout_Plan.md, L2), saved at once: your name and birthday, the language
/// ghosts speak in, how they behave at times of day (on the widget and the stage), and the stage itself.
struct AppSettingsView: View {
    @ObservedObject var desk: StageDesk
    /// After Reset All Settings: the stage starts over with the defaults
    var onReset: () -> Void = {}

    private static let store = GhostFactory.sharedDefaults
    @AppStorage("userName", store: store) private var userName = ""
    @AppStorage("userNameEnglish", store: store) private var userNameEnglish = ""
    @AppStorage("userBirthdayMonth", store: store) private var birthdayMonth = 0
    @AppStorage("userBirthdayDay", store: store) private var birthdayDay = 1
    @AppStorage("dialogueLanguage", store: store) private var language = "original"
    @AppStorage(TimeOfDay.greetingKey, store: store) private var greets = true
    @AppStorage(TimeOfDay.hourlyKey, store: store) private var signalsTheHour = true
    @AppStorage(TimeOfDay.quietKey, store: store) private var quietHours = false
    @AppStorage(TimeOfDay.quietStartKey, store: store) private var quietStart = 23
    @AppStorage(TimeOfDay.quietEndKey, store: store) private var quietEnd = 7
    @AppStorage(DayCycle.widgetKey, store: store) private var dayCycleWidget = true
    @AppStorage(StageSound.enabledKey, store: store) private var soundOn = false
    @State private var confirmReset = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Your Name", text: $userName)
                    TextField("Your Name in English", text: $userNameEnglish)
                    Picker("Your Birthday", selection: $birthdayMonth) {
                        Text("Not Set").tag(0)
                        ForEach(1...12, id: \.self) { Text(Calendar.current.monthSymbols[$0 - 1]).tag($0) }
                    }
                    if birthdayMonth > 0 {
                        Picker("Day", selection: $birthdayDay) { ForEach(1...31, id: \.self) { Text("\($0)").tag($0) } }
                    }
                } header: {
                    Text("You")
                } footer: {
                    Text("What ghosts call you (blank: the ghost's own default). Your Name is used in the original Japanese lines, where katakana reads most naturally (スキッパー); Your Name in English when lines are shown in English. Some ghosts have lines for your birthday.")
                }

                Section {
                    Picker("Language", selection: $language) {
                        Text("Original").tag("original")
                        Text("English").tag("en")
                    }
                    .onChange(of: language) { languageChanged() }
                } header: {
                    Text("Language")
                } footer: {
                    Text("English shows a ghost's lines in English once the ghost is translated: in Ghosts, on its page. Ghosts not translated yet keep speaking their own language.")
                }

                Section {
                    Toggle("Greet When a Conversation Starts", isOn: $greets)
                    Toggle("Hourly Time Signal", isOn: $signalsTheHour)
                    Toggle("Quiet Hours", isOn: $quietHours)
                    if quietHours {
                        Picker("From", selection: $quietStart) { ForEach(0..<24, id: \.self) { Text(Self.hourLabel($0)).tag($0) } }
                        Picker("Until", selection: $quietEnd) { ForEach(0..<24, id: \.self) { Text(Self.hourLabel($0)).tag($0) } }
                    }
                    Toggle("Day and Night on the Widget", isOn: $dayCycleWidget)
                } header: {
                    Text("Time of Day")
                } footer: {
                    Text("On the widget and the stage. Ghosts use their own greetings and on-the-hour lines, if they have them. In quiet hours there's no time signal, and ghosts on the stage don't start talking on their own (they still answer when you tap them). Day and Night lights the widget's background for the time of day, as it can the stage's (Stage Background, below).")
                }
                .onChange(of: [greets, signalsTheHour, quietHours, dayCycleWidget]) { WidgetCenter.shared.reloadAllTimelines() }
                .onChange(of: [quietStart, quietEnd]) { WidgetCenter.shared.reloadAllTimelines() }

                stageSection

                Section {
                    NavigationLink("About") { AboutView() }
                    Button("Reset All Settings", role: .destructive) { confirmReset = true }
                } footer: {
                    Text("Resetting puts every setting back to the way the app comes, for the stage and the widget. Your ghosts, balloons, presets, name and what ghosts remember are kept.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .alert("Reset All Settings?", isPresented: $confirmReset) {
                Button("Reset", role: .destructive) {
                    AppReset.all()
                    onReset()
                    dismiss()
                }
                Button("Cancel", role: .cancel) { }
            }
        }
    }

    @ViewBuilder private var stageSection: some View {
        StageBackgroundControls()
        Section("Sounds") {
            Toggle("Ghosts' Sounds", isOn: $soundOn)
                .onChange(of: soundOn) { _, on in if !on { desk.models.values.forEach { $0.silence() } } }
        }
    }

    /// Takes effect at once: the widget starts a fresh round in it, and the stage's ghosts start over in it
    private func languageChanged() {
        if let defaults = GhostFactory.sharedDefaults { BundledGhosts.clearWidgetSequence(defaults) }
        WidgetCenter.shared.reloadAllTimelines()
        Task { await desk.reload() }
    }

    /// "11 PM" style label for an hour, in the user's locale
    static func hourLabel(_ hour: Int) -> String {
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}

/// Reset All Settings: every setting back to its default, keeping what was installed or made (ghosts, balloons,
/// presets), your name and birthday, lines that only play once, and what ghosts remember
enum AppReset {
    static func all() {
        guard let defaults = GhostFactory.sharedDefaults else { return }
        let keep: Set<String> = ["installedGhosts", "installedBalloons", "defaultsInstallVersion", BundledGhosts.shellPacksVersionKey, BundledGhosts.beaverVersionKey,
                                 BundledGhosts.installedTestGhostsKey, BundledGhosts.testGhostsVersionKey, WelcomeTour.doneKey,
                                 "savedPresetsList", "userName", "userNameEnglish", "userBirthdayMonth", "userBirthdayDay", "widgetBirthday"]
        // Presets; the layouts and balloons that came with ghost packages (part of the installed ghosts, not settings);
        // lines that only play once (a ghost's introduction); what ghosts remember
        let keepPrefixes = ["preset_", "preset.", "ghostDefaultLayout.", "ghostBalloon.", "firstBootPlayed.", "ghostMemory."]
        for key in defaults.dictionaryRepresentation().keys where !keep.contains(key) && !keepPrefixes.contains(where: { key.hasPrefix($0) }) {
            defaults.removeObject(forKey: key)
        }
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// The stage's background, saved at once: the meadow, a soft gradient, a colour or a photo, or the same as the widget's, and
/// Day and Night. In Settings > Stage, and from the stage's menu (Background…), over the stage so it shows as it changes.
struct StageBackgroundControls: View {
    private static let store = GhostFactory.sharedDefaults
    @AppStorage(StageBackground.syncKey, store: store) private var sync = false
    @AppStorage(StageBackground.styleKey, store: store) private var style = StageBackground.meadow
    @AppStorage(StageBackground.colorKey, store: store) private var colorHex = StageBackground.defaultColor
    @AppStorage(DayCycle.stageKey, store: store) private var dayCycle = true
    @State private var photo: PhotosPickerItem?

    var body: some View {
        Section {
            Toggle("Same Background as the Widget", isOn: $sync)
            if !sync {
                Picker("Background", selection: $style) {
                    Text("Meadow").tag(StageBackground.meadow)
                    Text("Soft Gradient").tag(StageBackground.gradient)
                    Text("Solid Color").tag(StageBackground.color)
                    Text("My Photo").tag(StageBackground.photo)
                }
                if style == StageBackground.color {
                    ColorPicker("Color", selection: Binding(get: { Color(hex: colorHex) }, set: { colorHex = $0.toHex() }), supportsOpacity: false)
                }
                if style == StageBackground.photo {
                    PhotosPicker(StageBackground.hasPhoto ? "Choose Another Photo" : "Choose Photo", selection: $photo, matching: .images)
                        .onChange(of: photo) { _, item in Task { await StageBackground.savePhoto(item) } }
                }
            }
            Toggle("Day and Night", isOn: $dayCycle)
        } header: {
            Text("Stage Background")
        } footer: {
            Text((sync ? "The stage shows the widget's background (Widget Editor > Look > Background)."
                       : "A meadow at sunset unless you choose another. The widget's background is set separately, in the Widget Editor.")
                 + " Day and Night lights it for the time of day: twilight and a rosy sunrise, golden hour and a red sunset, dark blue at night.")
        }
    }
}
