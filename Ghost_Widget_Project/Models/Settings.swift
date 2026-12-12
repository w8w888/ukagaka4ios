import SwiftUI

/// A ghost's layout as edited in the app: everything GhostLayout keeps per ghost (character placement, balloon and
/// bubble look, text, choice menu). Saved values use GhostLayout's keys and plain values (colours as hex), the same
/// as the global settings the widget falls back on.
struct LayoutSettings: Equatable {
    var charAx = 10.0, charAy = 0.0, charAScale = 1.0
    var charBx = 15.0, charBy = 0.0, charBScale = 1.0
    var masterStackOrder = "Bubbles over Characters", charStackOrder = "A over B", bubbleStackOrder = "B over A"

    var bubbleOpacityA = 0.75, fontSizeA = 11.0, bubblePaddingA = 16.0, cornerRadiusA = 20.0
    var fontColorA = Color.black, bubbleColorA = Color.white
    var showTailA = true, flipBalloonA = false
    var bubbleAx = 0.0, bubbleAy = 0.0, bubbleMaxWidthA = 220.0, bubbleMaxHeightA = 300.0
    var activeBalloonA = "None", balloonInsetA = 20.0, balloonFixedA = true, balloonScaleA = 0.5
    var textOffsetX_A = 0.0, textOffsetY_A = 0.0

    var bubbleOpacityB = 0.75, fontSizeB = 11.0, bubblePaddingB = 16.0, cornerRadiusB = 20.0
    var fontColorB = Color.black, bubbleColorB = Color.white
    var showTailB = true, flipBalloonB = false
    var bubbleBx = 0.0, bubbleBy = 156.0, bubbleMaxWidthB = 220.0, bubbleMaxHeightB = 300.0
    var activeBalloonB = "None", balloonInsetB = 20.0, balloonFixedB = true, balloonScaleB = 0.5
    var textOffsetX_B = 0.0, textOffsetY_B = 0.0

    var menuPosition = ChoiceMenuLayout.defaultPosition, menuX = 0.0, menuY = 0.0
    var menuWidth = ChoiceMenuLayout.defaultWidth, menuFontSize = ChoiceMenuLayout.defaultFontSize
    var menuColors = "balloonA", menuTextColor = Color.black, menuButtonColor = Color.white, menuOpacity = 1.0

    // Every setting with its saved key (GhostLayout.keys), by type
    private static let numbers: [(String, WritableKeyPath<LayoutSettings, Double>)] = [
        ("charAx", \.charAx), ("charAy", \.charAy), ("charAScale", \.charAScale),
        ("charBx", \.charBx), ("charBy", \.charBy), ("charBScale", \.charBScale),
        ("bubbleOpacityA", \.bubbleOpacityA), ("fontSizeA", \.fontSizeA), ("bubblePaddingA", \.bubblePaddingA),
        ("cornerRadiusA", \.cornerRadiusA), ("bubbleAx", \.bubbleAx), ("bubbleAy", \.bubbleAy),
        ("bubbleMaxWidthA", \.bubbleMaxWidthA), ("bubbleMaxHeightA", \.bubbleMaxHeightA), ("balloonInsetA", \.balloonInsetA),
        ("balloonScaleA", \.balloonScaleA), ("textOffsetX_A", \.textOffsetX_A), ("textOffsetY_A", \.textOffsetY_A),
        ("bubbleOpacityB", \.bubbleOpacityB), ("fontSizeB", \.fontSizeB), ("bubblePaddingB", \.bubblePaddingB),
        ("cornerRadiusB", \.cornerRadiusB), ("bubbleBx", \.bubbleBx), ("bubbleBy", \.bubbleBy),
        ("bubbleMaxWidthB", \.bubbleMaxWidthB), ("bubbleMaxHeightB", \.bubbleMaxHeightB), ("balloonInsetB", \.balloonInsetB),
        ("balloonScaleB", \.balloonScaleB), ("textOffsetX_B", \.textOffsetX_B), ("textOffsetY_B", \.textOffsetY_B),
        ("menuX", \.menuX), ("menuY", \.menuY), ("menuWidth", \.menuWidth), ("menuFontSize", \.menuFontSize),
        ("menuOpacity", \.menuOpacity)
    ]
    private static let texts: [(String, WritableKeyPath<LayoutSettings, String>)] = [
        ("masterStackOrder", \.masterStackOrder), ("charStackOrder", \.charStackOrder), ("bubbleStackOrder", \.bubbleStackOrder),
        ("activeBalloonA", \.activeBalloonA), ("activeBalloonB", \.activeBalloonB),
        ("menuPosition", \.menuPosition), ("menuColors", \.menuColors)
    ]
    private static let flags: [(String, WritableKeyPath<LayoutSettings, Bool>)] = [
        ("showTailA", \.showTailA), ("flipBalloonA", \.flipBalloonA), ("balloonFixedA", \.balloonFixedA),
        ("showTailB", \.showTailB), ("flipBalloonB", \.flipBalloonB), ("balloonFixedB", \.balloonFixedB)
    ]
    private static let colors: [(String, WritableKeyPath<LayoutSettings, Color>)] = [
        ("fontColorHexA", \.fontColorA), ("bubbleColorHexA", \.bubbleColorA),
        ("fontColorHexB", \.fontColorB), ("bubbleColorHexB", \.bubbleColorB),
        ("menuTextColorHex", \.menuTextColor), ("menuButtonColorHex", \.menuButtonColor)
    ]

    /// Every key this saves (the same as GhostLayout.keys)
    static var keys: [String] { numbers.map(\.0) + texts.map(\.0) + flags.map(\.0) + colors.map(\.0) }

    /// The settings as a saved layout (GhostLayout keys)
    var dictionary: [String: Any] {
        var values = [String: Any]()
        for (key, path) in Self.numbers { values[key] = self[keyPath: path] }
        for (key, path) in Self.texts { values[key] = self[keyPath: path] }
        for (key, path) in Self.flags { values[key] = self[keyPath: path] }
        for (key, path) in Self.colors { values[key] = self[keyPath: path].toHex() }
        return values
    }

    /// Takes the settings a saved layout has; anything it doesn't have is left as it is
    mutating func apply(_ layout: [String: Any]) {
        for (key, path) in Self.numbers { if let v = layout[key] as? Double { self[keyPath: path] = v } }
        for (key, path) in Self.texts { if let v = layout[key] as? String { self[keyPath: path] = v } }
        for (key, path) in Self.flags { if let v = layout[key] as? Bool { self[keyPath: path] = v } }
        for (key, path) in Self.colors { if let v = layout[key] as? String { self[keyPath: path] = Color(hex: v) } }
    }

    /// The global settings (written on Apply), including those saved by older versions under other names
    mutating func load(from defaults: UserDefaults) {
        var saved = [String: Any]()
        for key in Self.keys { if let v = defaults.object(forKey: key) { saved[key] = v } }
        // Bubble settings used to be shared by both characters; each starts from the shared value
        for (shared, a, b) in [("bubbleOpacity", "bubbleOpacityA", "bubbleOpacityB"), ("fontSize", "fontSizeA", "fontSizeB"),
                               ("bubblePadding", "bubblePaddingA", "bubblePaddingB"), ("fontColorHex", "fontColorHexA", "fontColorHexB"),
                               ("bubbleColorHex", "bubbleColorHexA", "bubbleColorHexB"), ("bubbleMaxWidth", "bubbleMaxWidthA", "bubbleMaxWidthB"),
                               ("bubbleMaxHeight", "bubbleMaxHeightA", "bubbleMaxHeightB"), ("balloonInset", "balloonInsetA", "balloonInsetB")] {
            guard let v = defaults.object(forKey: shared) else { continue }
            if saved[a] == nil { saved[a] = v }
            if saved[b] == nil { saved[b] = v }
        }
        // ... and so was the balloon (useLegacyBalloons/activeBalloon)
        if defaults.bool(forKey: "useLegacyBalloons"), let balloon = defaults.string(forKey: "activeBalloon") {
            if saved["activeBalloonA"] == nil { saved["activeBalloonA"] = balloon }
            if saved["activeBalloonB"] == nil { saved["activeBalloonB"] = balloon }
        }
        apply(saved)
        // Write the new names now, so the widget picks them up without waiting for Apply
        let oldNames = ["bubbleMaxWidth", "bubbleMaxHeight", "activeBalloon", "useLegacyBalloons", "balloonInset"]
        if oldNames.contains(where: { defaults.object(forKey: $0) != nil }) {
            save(to: defaults)
            for key in oldNames { defaults.removeObject(forKey: key) }
        }
    }

    func save(to defaults: UserDefaults) {
        for (key, value) in dictionary { defaults.set(value, forKey: key) }
    }
}

/// How the widget plays (Widget Editor > Playback), saved globally. The time of day (greetings, the time signal,
/// quiet hours) is the ghosts' behaviour everywhere, in App Settings (TimeOfDay).
struct BehaviorSettings: Equatable {
    /// Minimum seconds a message stays up
    var conversationFrequency = 3.0
    /// Seconds between rounds of topics
    var topicFrequency = 60.0
    /// Characters per second, for scaling a message's time to its length
    var readingSpeed = 8.0
    var dynamicTiming = true
    /// Tint the widget's tap areas, to check where they are
    var showTapAreas = false
    var autoPaginate = true
    /// Messages, balloons and expressions fade from one to the next in the widget, rather than switching at once
    var fadeMessages = true
    var charsPerPage = BalloonLayout.noPageCap

    private static let numbers: [(String, WritableKeyPath<BehaviorSettings, Double>)] = [
        ("conversationFrequency", \.conversationFrequency), ("topicFrequency", \.topicFrequency),
        ("readingSpeed", \.readingSpeed), ("charsPerPage", \.charsPerPage)
    ]
    private static let flags: [(String, WritableKeyPath<BehaviorSettings, Bool>)] = [
        ("dynamicTiming", \.dynamicTiming), ("showTapAreas", \.showTapAreas), ("autoPaginate", \.autoPaginate),
        ("fadeMessages", \.fadeMessages)
    ]
    /// Every key these settings are saved under (Reset Widget clears them)
    static var keys: [String] { numbers.map(\.0) + flags.map(\.0) }

    /// Settings not saved yet keep their defaults
    mutating func load(from defaults: UserDefaults) {
        for (key, path) in Self.numbers where defaults.object(forKey: key) != nil { self[keyPath: path] = defaults.double(forKey: key) }
        for (key, path) in Self.flags where defaults.object(forKey: key) != nil { self[keyPath: path] = defaults.bool(forKey: key) }
    }

    func save(to defaults: UserDefaults) {
        for (key, path) in Self.numbers { defaults.set(self[keyPath: path], forKey: key) }
        for (key, path) in Self.flags { defaults.set(self[keyPath: path], forKey: key) }
    }
}

/// What's behind the ghosts (Background settings), saved globally
struct BackgroundSettings: Equatable {
    /// Every key these settings are saved under (Reset Widget clears them)
    static let keys = ["widgetBackground", "useCustomBg", "widgetBackgroundColorHex"]

    /// "image" (the meadow, or the user's photo with useCustomBg), "color", "none" or "glass" (iOS 26, experimental)
    var widgetBackground = "image"
    var useCustomBg = false
    var widgetBackgroundColor = Color(hex: "#3A6EA5")

    mutating func load(from defaults: UserDefaults) {
        useCustomBg = defaults.bool(forKey: "useCustomBg")
        // Replaces the experimental useGlassBg toggle
        widgetBackground = defaults.string(forKey: "widgetBackground") ?? (defaults.bool(forKey: "useGlassBg") ? "glass" : "image")
        if defaults.object(forKey: "useGlassBg") != nil {
            defaults.set(widgetBackground, forKey: "widgetBackground"); defaults.removeObject(forKey: "useGlassBg")
        }
        // Glass chosen on iOS 26 or later, then restored to an older iOS: shown (and offered) as the picture
        if widgetBackground == "glass" {
            if #available(iOS 26, *) {} else { widgetBackground = "image" }
        }
        widgetBackgroundColor = Color(hex: defaults.string(forKey: "widgetBackgroundColorHex") ?? "#3A6EA5")
    }

    func save(to defaults: UserDefaults) {
        defaults.set(useCustomBg, forKey: "useCustomBg")
        defaults.set(widgetBackground, forKey: "widgetBackground")
        defaults.set(widgetBackgroundColor.toHex(), forKey: "widgetBackgroundColorHex")
    }
}
