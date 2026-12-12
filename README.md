# Ukagaka Widget

Desktop *ukagaka* characters ("ghosts"), on iPhone and iPad.

Ukagaka (伺か) is a long-running Japanese hobby scene of desktop companions: usually two characters who chat in speech
balloons, react when you tap them, and run on scripts written in small, purpose-built languages. Thousands of ghosts
have been made since 2000 for Windows "baseware" such as SSP. This app brings them to iOS in two places:

*   **The stage** (the app's home screen) runs ghosts live, as a desktop baseware does. Their shells are animated,
    their scripts play at their own pace, and their own script engines run against a ticking clock. Up to four ghosts
    can be out at once.
*   **A home-screen widget** plays a ghost in timed rounds of conversation, with tappable characters and choice
    buttons.

You install ghosts yourself, from the standard `.nar` / `.zip` packages they're distributed in. The app comes with one
ghost of its own, Mr. Beaver, who walks you through it.

## Features

*   **Real ghost engines on iOS.**
    *   Kawari 8, Satori and YAYA (the scripting engines most ghosts are written for) are compiled from their
        upstream C/C++ source and hosted in Swift.
    *   Ghosts made for the AYA 5 engine run on YAYA, and Kawari 7 ghosts are converted to Kawari 8 when they're
        installed.
*   **Imports what people actually publish:**
    *   Shift-JIS, EUC-JP and UTF-8 text, and LZMA-packed archives;
    *   packages nested inside repository zips;
    *   shells built from parts with alpha masks;
    *   SERIKO animations, and hit regions.
*   **Much of SSP's behaviour:**
    *   SakuraScript;
    *   the events for ghosts calling, switching to and talking to each other;
    *   SSTP requests from links and from the local network port;
    *   input boxes, choice menus, extra balloons and sounds.
*   **A widget editor:** per-ghost layouts, balloons, choice-menu placement, presets, and a live preview.
*   **On-device translation** of Japanese ghosts into English, with Apple's Translation framework. Nothing is sent
    anywhere.
*   **Memory:** ghosts remember the day they met you, the topics they've talked about and where you've tapped them.

**What it deliberately doesn't do:** generate dialogue with AI (every line comes from the ghost), or let ghosts
download their own updates.

## Requirements

*   iOS / iPadOS 18 or later. Liquid Glass backgrounds need iOS 26.
*   Xcode 26 or later to build (developed with Xcode 27).

## Building

1.  Open `Ghost_Widget_Project.xcodeproj` and choose the **Ghost_Widget_Project** scheme.
2.  To run it on a device, change these to your own:
    *   the signing team;
    *   the bundle identifiers;
    *   the App Group, in both `.entitlements` files and in `GhostFactory.appGroupID`
        (`Shared/Models/Ghost.swift`).

    The app and the widget share all their data through the App Group, so the widget only works when both targets
    use the same group.
3.  Build and run. The first launch installs Mr. Beaver.

## Project layout

| Folder | What's in it |
|---|---|
| `Ghost_Widget_Project/` | The app: the stage, the ghost library, the widget editor, settings, the translator |
| `GhostWidget/` | The widget extension |
| `Shared/` | Code compiled into both: models, the package importer, the engine session, SakuraScript |
| `Packages/ShioriEngines/` | The engines (vendored upstream source, with every change logged in `PATCHES.md`) and the Swift host that runs them |
| `GhostWidgetTests/`, `GhostUITests/` | Unit tests (Swift Testing) and UI tests (XCUITest) |
| `scripts/` | The checker (`check/check.sh`), the Mr. Beaver build, and the licence page generator |
| `art/beavers/` | Mr. Beaver's source art |

**Documentation:**

*   [`Technical_Overview.md`](Technical_Overview.md): the architecture in one place. How the app and the widget
    share a ghost safely, the engines and their threading, the import pipeline and storage.
*   [`Codebase_Documentation.md`](Codebase_Documentation.md): a file-by-file guide.
*   [`Engine_Plan.md`](Engine_Plan.md) and [`Stage_Plan.md`](Stage_Plan.md): the design documents, with the
    decisions made along the way.
*   [`todo.md`](todo.md): what's open.

## Testing

*   **Unit tests:** the **GhostWidgetTests** scheme in Xcode (Cmd+U), on a simulator or a device.
*   **Engine tests:** `scripts/check/check.sh engines`, on a Mac.
*   **Everything:** `scripts/check/check.sh` type-checks both targets and runs the tests. Its header comment lists the
    other modes.

Many engine tests run real third-party ghosts that this repository can't redistribute. Those tests are skipped when
their ghost isn't there. To run them, put the ghost's `.nar` in `reference_files/`; the test names the package it
needs. `Ghost_Widget_Project/TestGhosts/` holds the three third-party ghosts whose licences do allow redistribution
(see [`THIRD_PARTY_GHOSTS.md`](THIRD_PARTY_GHOSTS.md)). Debug builds install them, and release builds leave them out.

## How it was made

Built by w8w888 with [Claude Code](https://claude.com/claude-code) as the implementation partner. I set the scope,
made the design decisions (the plan documents record the options and the choices), and tested on my own devices. Most
of the code was written by Claude under that direction, and checked by the test suites and on device. The
development history is kept privately. This repository starts at the first public release.

The behaviour follows the [UKADOC](https://ssp.shillest.net/ukadoc/manual/) specifications. The
[ninix-kagari](https://github.com/ninix-kagari/ninix-kagari) project (GPL) was consulted as a reference only; none of
its code is included.

## Licence

*   **This project's own code:** the BSD Zero Clause licence ([`LICENSE`](LICENSE)). Use it for anything, with or
    without credit.
*   **Mr. Beaver** (`art/beavers/`, `scripts/beaver_ghost/`, `Ghost_Widget_Project/DefaultNars/beaver_ghost.nar`), the
    art and the dialogue: dedicated to the public domain under
    [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).
*   **The engines and their libraries** keep their own licences: BSD, MIT, zlib, Apache 2.0, and public domain. They
    are listed in [`Packages/ShioriEngines/THIRD_PARTY_NOTICES.md`](Packages/ShioriEngines/THIRD_PARTY_NOTICES.md),
    and shown in the app under Settings > About.
    *   One of them, the DEELX regular-expression library (bundled by YAYA and Satori), has no formal licence file.
        Its author states it's free for personal and commercial use. The notices file explains this.
*   **The default background photo** (`meadow.jpg` in both asset catalogs):
    ["Fife Field Sunset"](https://www.flickr.com/photos/cosmicherb70/14277229595/) by Christopher Combe Photography,
    licensed under [CC BY 2.0](https://creativecommons.org/licenses/by/2.0/). It's been resized; nothing else is
    changed.
*   **The three test ghosts** keep their own terms, some of them non-commercial. See
    [`THIRD_PARTY_GHOSTS.md`](THIRD_PARTY_GHOSTS.md).

This project isn't affiliated with SSP, the UKADOC project, or any ghost's authors.
