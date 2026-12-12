# App Layout Plan

**Status (2026-10-29):** done (L1–L5), with your decisions: all six recommendations, plus your additions — the
stage has its own background (Bliss by default; since replaced by a meadow photo) and its own balloon per ghost, each with a way to follow the widget's
("Same Background as the Widget" in Settings > Stage; "Same as the Widget", the default, for a ghost's balloon on the
stage). Left out: the chattiness setting (each engine keeps its own talk interval), and split views for Ghosts and
Settings on iPad (they open as sheets; the Widget Editor does put its preview beside the settings there). The draft
object (`WidgetDraft`) wasn't needed: the editor keeps its three settings models and compares them with what was
last saved.

The app opens on the stage now, but everything else in it was built when the widget was the whole product. This plan
looks at every screen and setting, says what's wrong with where things are, and proposes a layout where the stage is
the home, the ghosts are things you manage directly, and the widget is one place your ghosts appear.

---

## 1. What's there now

### The stage (the app's home)

*   **Top bar, left: ☰ menu.** Settings, Conversation Log, Ghosts' Sounds (a switch), Welcome Tour, About.
*   **Top bar, middle: zoom button** (only with several ghosts out): one ghost at a time, or all of them.
*   **Top bar, right: Ghosts menu.**
    *   "Menus": each ghost on the stage's own menu.
    *   "On the stage": every installed ghost, ticked if it's out; tapping one brings it out or takes it off (up to 4).
*   **A ghost's menu** (two-finger tap on it, or Ghosts > *Name*'s Menu): Talk to…, size on the stage, put back where
    they stood, recommended and portal sites, dress-up, shell, take off the stage.
*   **Gestures:** tap and stroke the characters, two fingers for the menu, press and hold to drag, pinch to zoom, swipe
    between ghosts.

### Settings (a full-screen cover from ☰ > Settings)

*   **Pinned at the top of every page:** the widget preview, with Next Line and Longest Line.
*   **Toolbar:** Done (closes without saving) and Apply (saves and reloads the widgets, after "Are you sure?").
*   **Root list:**
    *   "Content & Assets": Ghosts, Shells, Balloons.
    *   Then without a header: Layers, Behavior, Background, Presets, Conversation Log, About, Welcome Tour, Reset to
        Defaults.

| Page | What's on it | Applies to | Saved |
|---|---|---|---|
| **Ghosts** | Dialogue Language and translation | widget and stage | language on Apply; translation at once |
| | Your Name, Your Name in English, Your Birthday | widget and stage | at once |
| | Select Ghost (the widget's default ghost) | widget (and the stage's first ghost) | on Apply |
| | Import (ghost, shell or layout) | everything | at once |
| | Character A (Right) / B (Left): position and size | widget | on Apply |
| | Reset to the ghost's layout, Export layout | widget | on Apply / at once |
| | Engine (on/off, try again), Memory (forget) | widget and stage | at once |
| | Delete ghost | everything | at once |
| **Shells** | Active Shell (one picker) | widget and stage (shared map) | on Apply |
| **Balloons** | Character A / B balloon (image or drawn bubble, colours, font), Choice Menu, Long Messages | widget, and the stage's balloon choice and colours | on Apply |
| **Layers** | Stacking order of characters and bubbles | widget | on Apply |
| **Behavior** | Message timing, fade, greetings, time signal, quiet hours, tap areas, topic interval | widget only | on Apply |
| **Background** | Picture (XP or your photo), colour, none, glass | widget only | on Apply |
| **Presets** | Save or load a ghost + shell + look | widget | at once |
| **Conversation Log, About, Welcome Tour** | (same as the stage's ☰ menu) | — | — |
| **Reset to Defaults** | Every widget setting | widget | at once |

---

## 2. What's wrong with it

1.  **Settings is the widget's editor, wearing the app's name.** The widget preview is pinned above every page,
    including ones that have nothing to do with it: the engine, memory, translation, the log, About. "Ukagaka
    Settings" opens onto a widget.
2.  **Two meanings of "your ghost".** Settings > Ghosts > Select Ghost picks the widget's default ghost (and needs
    Apply). The stage has its own list of ghosts out, chosen from the Ghosts menu, which saves at once. Nothing tells
    you which one a setting is about.
3.  **Managing ghosts is buried.** Importing, deleting, the engine, memory and translation are all on one long page
    under Settings > Ghosts, mixed in with widget layout (Character A/B, layout export). From the stage, adding a ghost
    is: ☰ > Settings > Ghosts > Import, then Done, then the Ghosts menu.
4.  **Apply means different things on the same page.** On Settings > Ghosts, your name and the engine switch save at
    once, while the language and the selected ghost wait for Apply. Done without Apply quietly drops some changes and
    not others.
5.  **The stage has no settings of its own.** Sound is a switch in ☰. Size, dress-up and shell are in each ghost's
    menu. There's nothing for the stage as a whole: background, sound, how often ghosts talk.
6.  **Hidden ties between the two.** The stage's balloons come from the widget's balloon settings (activeBalloonA/B
    and colours, per ghost), so a widget-only page silently restyles the stage, but only after Apply. Shells go both
    ways: the stage's menu changes the shared shell at once, and Settings > Shells changes it on Apply.
7.  **Duplicates.** Conversation Log, About and Welcome Tour are in both the ☰ menu and Settings.
8.  **Pages that are too thin or too wide.** Shells is a page holding one picker. Behavior mixes widget timing with
    things a person would think of as the ghost's (greetings, the time signal, quiet hours) but that only the widget
    obeys.
9.  **A ghost's own menu is hard to find.** It needs a two-finger tap, or Ghosts > *Name*'s Menu, and the Ghosts menu
    holds both "menus" and "who's out", which are different jobs.
10. **Names written for the old app.** "Content & Assets", "Legacy Balloons", "Character A (Right)", "Ukagaka
    Settings", and a root list where most rows have no section.
11. **iPad.** Settings is a phone-shaped column in a full-screen cover; the stage is wide but Settings doesn't use the
    room.

---

## 3. The proposed layout

Three places, each with one job, reached from the stage.

```
Stage (home)
├── ☰ menu
│   ├── Ghosts            → the Ghost Library (sheet)
│   ├── Widget            → the Widget Editor (full screen)
│   ├── Settings          → App Settings (sheet)
│   ├── Conversation Log
│   ├── Ghosts' Sounds    (switch, kept here too for speed)
│   └── Help: Welcome Tour, About
├── "Ghosts" button (right) → who's on the stage: tick to bring out / take off, "Manage Ghosts…" at the bottom
└── a ghost's menu (two fingers, or a long press on its name in the Ghosts button's list)
    ├── Talk to…, size, put back, dress-up, shell, sites, take off   (as now)
    └── About This Ghost…  → its page in the Ghost Library
```

### A. Ghost Library (new): your ghosts, for the stage and the widget alike

*   **List:** every installed ghost with a small picture of its first character, its engine, and badges: on the stage,
    on the widget, translated. Import at the top (a ghost, shell, balloon or layout file), as now.
*   **A ghost's page:**
    *   Put on the stage / take off; Show on the widget (makes it the widget's default ghost, saved at once).
    *   Shell (the one shared picker, saved at once, the same map the stage menu writes).
    *   Language: its translation (Translate / Resume / Update), shown when English is chosen in App Settings.
    *   Engine (on/off, try again) and Memory (forget).
    *   Its widget layout: Reset to the ghost's own, Export.
    *   Delete.
*   Replaces: Settings > Ghosts (all but the widget layout parts and your own details), Settings > Shells, and Settings
    > Presets' ghost choice.

### B. Widget Editor (today's Settings, narrowed to the widget)

*   **The preview is pinned here and only here**, with Next Line and Longest Line.
*   **Top:** which ghost the widget shows by default (a picker; the same setting as the library's "Show on the widget").
*   **Sections on one root list:**
    *   Characters: A and B (position, size). Tip about dragging in the preview stays.
    *   Balloons: A, B, Choice Menu, Long Messages.
    *   Look: Layers, Background.
    *   Playback: Message Timing, Fade, Topics, Tap Areas.
    *   Presets.
    *   Reset Widget to Defaults.
*   **Apply stays, but only here**, renamed "Save to Widget" with no confirmation dialog (Done asks "Discard changes?"
    when there are any). Everything in the editor is a draft; nothing outside it is.
*   Names: "Character A (Right)" becomes "Main Character (right)", "Character B (Left)" "Partner (left)"; "Legacy
    Balloons" becomes "Balloon".

### C. App Settings (new): things about you and the whole app, saved at once

*   **You:** Your Name, Your Name in English, Your Birthday.
*   **Language:** Original or English (saved at once; the widget follows on its next reload), with the note about
    translation and a link to the library for translating each ghost.
*   **Time of Day:** greeting when a conversation starts, the hourly time signal, quiet hours. These become ghost
    behaviour for both the widget and the stage. Today only the widget obeys them; on the stage a ghost on its engine
    keeps its own clock, so quiet hours would hold the stage's random talk, and the greeting switch would decide
    whether a ghost greets when the stage opens. See decision L3.
*   **Stage:** Background (Bliss, plain, your photo), Ghosts' Sounds, how chatty ghosts are (the random-talk interval
    the engine is given, where the engine honours it).
*   **Reset All Settings** (asks first), and Licenses / About.

### D. What the stage menus change

*   ☰ loses Settings' duplicates and gains Ghosts, Widget and Settings; Welcome Tour and About go under a Help
    submenu.
*   The Ghosts button keeps only "who's out" plus Manage Ghosts…; a ghost's menu is opened from its row (long press /
    context menu) rather than a separate "Menus" section.
*   A ghost's menu gains About This Ghost… (its library page).
*   **Balloons on the stage get their own choice**, defaulting to what the widget uses today, so changing the widget's
    balloon no longer restyles the stage. See decision L4.

### Where every current setting goes

| Now | Goes to |
|---|---|
| Settings > Ghosts > Dialogue Language | App Settings > Language |
| … translation controls | Ghost Library > ghost > Language |
| … Your Name / in English / Birthday | App Settings > You |
| … Select Ghost | Widget Editor top picker, and Library "Show on the widget" |
| … Import | Ghost Library (top) |
| … Character A / B | Widget Editor > Characters |
| … Reset / Export layout | Ghost Library > ghost > Widget Layout |
| … Engine, Memory, Delete | Ghost Library > ghost |
| Settings > Shells | Ghost Library > ghost > Shell (and the stage menu, as now) |
| Settings > Balloons (A, B, Choice Menu, Long Messages) | Widget Editor > Balloons |
| Settings > Layers, Background | Widget Editor > Look |
| Settings > Behavior > timing, fade, topics, tap areas | Widget Editor > Playback |
| Settings > Behavior > greetings, time signal, quiet hours | App Settings > Time of Day |
| Settings > Presets | Widget Editor > Presets |
| Settings > Conversation Log, About, Welcome Tour | ☰ only |
| Settings > Reset to Defaults | Widget Editor (widget look), App Settings (everything) |
| ☰ > Ghosts' Sounds | ☰ (kept) and App Settings > Stage |
| (none) | App Settings > Stage > Background; stage balloon choice |

---

## 4. Implementation

Each phase is a commit (or a few), testable on its own, with the old Settings working until phase L3 replaces it.
The UserDefaults keys stay as they are, so nobody's settings or layouts are lost and the widget needs no changes
until L5.

### L1. Ghost Library

*   New `Ghost_Widget_Project/Views/GhostLibrary.swift`: `GhostLibraryView` (list, import, badges) and
    `GhostDetailView` (one ghost's page).
*   Move out of `ContentView.swift`, unchanged in behaviour: `GhostEngineSection`, `GhostMemorySection`,
    `TranslationControls` (and the translator's `.translationTask`, which moves with it), the import flow
    (`fileImporter`, `importer`), delete, layout reset/export.
*   The shell picker saves to `ghostShellMap` at once (as the stage menu does); a stage showing the ghost reloads it
    (`StageDesk.reload(ghost)`).
*   "Put on the stage" calls `StageDesk.toggle`; the library is presented from `StageHome`, which owns the desk.
*   ☰ gains Ghosts; the Ghosts button gains Manage Ghosts….
*   Settings > Ghosts keeps working (it links to the library for the moved parts) until L3.
*   Tests: the existing importer/engine tests cover the moved logic; add a test that the shell picker and the stage
    menu write the same map.

### L2. App Settings

*   New `Ghost_Widget_Project/Views/AppSettings.swift`: You, Language, Time of Day, Stage, Reset.
*   Language saves at once and reloads the widgets; the stage's models rebuild their translation
    (`StageDesk.reload()`).
*   Stage background: `StageBackground` reads `stageBackground` ("bliss" default, "plain", "photo") and a photo saved
    in the App Group, as the widget's background does.
*   Time of Day saved at once; the widget reads the same keys as now.
*   ☰ gains Settings (this one); the old Settings becomes ☰ > Widget.

### L3. Widget Editor

*   Rename `ContentView` to `WidgetEditor` (file and type), and cut it down to the widget: remove the moved sections
    and pages (Ghosts, Shells, Conversation Log, About, Welcome Tour), regroup the root into Characters, Balloons,
    Look, Playback, Presets, Reset.
*   Its draft state (`layoutSettings`, `behavior`, `backgroundSettings`, the selected ghost) moves into one
    `WidgetDraft` observable object, so the editor's pages stop passing dozens of values through `ContentView`.
    `PreviewWidget`'s long initializer takes the draft instead.
*   Apply becomes Save to Widget (no alert); Done asks only when the draft differs from what's saved.
*   The top picker sets the widget's default ghost (`activeGhost`), the same key the library writes.
*   Renames: Main Character / Partner, Balloon.

### L4. Stage menus and balloons

*   ☰ menu: Ghosts, Widget, Settings, Conversation Log, Ghosts' Sounds, Help (Welcome Tour, About).
*   Ghosts button: who's out (tick), each row's context menu opens that ghost's menu, Manage Ghosts… at the bottom.
*   `StageGhostMenu`: About This Ghost….
*   Stage balloons: `StageBalloonStyle` reads stage keys (`stageBalloonA/B`, per ghost, in the ghost's layout) and falls
    back on the widget's, so nothing changes until someone picks a stage balloon. The choice goes in the ghost's menu
    (Balloon) and its library page.

### L5. iPad and polish

*   Ghost Library and App Settings as `NavigationSplitView` on regular width (list left, page right).
*   Widget Editor on iPad: the preview on the left at full size, the settings on the right.
*   Welcome Tour: Mr. Beaver's tips that say "Settings > Ghosts" or "Apply" are rewritten for the new places
    (`WelcomeTour.swift`, `scripts/beaver_ghost/dialogue.py`, then rebuild `beaver_ghost.nar` and raise
    `defaultsInstallVersion`).
*   `Codebase_Documentation.md`, `todo.md`: updated.

### Checks for each phase

*   `scripts/check/check.sh` (typecheck, tests, engines, iOS).
*   On the simulator: import a ghost from the library and put it on the stage; change a shell in the library and see
    the stage follow; change the widget's balloon and see the stage stay as it was (after L4); switch language and
    see the stage and widget follow.
*   On your device: the widget after Save to Widget; the Widget Editor's preview against the real widget.

---

## 5. Decisions needed from you

*   **L1. Keep a draft-and-save model for the widget?** Recommended: yes, only in the Widget Editor (widget reloads
    are budgeted, and dragging things in the preview makes many small changes), with Save to Widget and no
    confirmation. Everything else saves at once.
*   **L2. Where does the widget's ghost get chosen?** Recommended: both the Widget Editor's top picker and the
    library's "Show on the widget", writing the same setting. The alternative is the library only.
*   **L3. Time of Day for the stage too?** Recommended: yes. Greetings, the time signal and quiet hours become the
    ghost's behaviour everywhere, so quiet hours also quiet the stage. The alternative keeps them widget-only, in the
    Widget Editor.
*   **L4. Separate balloons for the stage?** Recommended: yes, defaulting to the widget's, so the two can differ (the
    stage has room for a ghost's real balloon while the widget may want a small drawn bubble).
*   **L5. Presets: keep?** Recommended: keep in the Widget Editor as they are (they're a widget look). The
    alternative is to drop them, since each ghost now keeps its own layout.
*   **L6. Stage background choices?** Recommended: Bliss (default), plain (the old gradient), and your own photo.

---

## 6. Risks

*   **`ContentView.swift` is 1,269 lines of shared state.** Moving pages out one at a time (L1, L2) before the
    rename (L3) keeps each step small, and the draft object (L3) is what makes the rest manageable.
*   **Saving at once where Apply used to wait.** The language and shell take effect sooner; both already reload the
    widgets and the stage when changed, so the risk is extra reloads, not wrong state. The app's foreground reloads
    don't count against the widget's budget.
*   **Muscle memory.** People used to Settings > Ghosts find the library from ☰ > Ghosts, and the old Settings page
    links there during L1–L2.
