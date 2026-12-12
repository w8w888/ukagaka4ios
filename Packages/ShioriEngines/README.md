# ShioriEngines

The ghosts' own dictionary engines (SHIORI), built into the app and the widget so ghosts run their real logic, and
the Swift host that runs ghosts on them. See `Engine_Plan.md` at the repository root for the plan and the test
results that led to it.

## Layout

```text
Packages/ShioriEngines/
├── Sources/
│   ├── ShioriEngines/    The host (Swift): ShioriHost, ShioriEngine, SHIORI/3.0 messages, and Kawari7 (converts
│   │                     Kawari 7 ghosts to run on Kawari 8)
│   ├── CKawari/vendor/   Kawari 8.2.8 (src/ is the upstream build/src folder)
│   ├── CSatori/vendor/   Satori (satoriya-shiori-unicode): satori/, _/ (its utility library), deelx/
│   ├── CYAYA/vendor/     YAYA 600, with its git submodules filled in (deelx, gumbo, parson, sqlite, tinyxml2)
│   └── CLzma/vendor/     The LZMA decoder of the LZMA SDK 25.01 (LzmaDec), for .nar files packed with LZMA
├── Package.swift         The Swift package that builds them (see below)
├── Tests/                Engine tests against real sample ghosts
├── PATCHES.md            Every change made to the upstream sources, and why
└── THIRD_PARTY_NOTICES.md   Licences of everything under vendor/ (the app must show these)
```

Everything under a `vendor/` folder is upstream code, unmodified except as listed in PATCHES.md. Our own code for each
engine (its bridge to Swift) sits beside it in the same target.

## Using it

```swift
import ShioriEngines

let host = try ShioriHost(directory: ghostMasterFolder)   // detects Kawari, Satori or YAYA
defer { host.close() }                                    // OnClose, then unload (the ghost saves)
let greeting = host.boot()                                // a SakuraScript string, or nil
let talk = host.randomTalk()
let reaction = host.tap(character: 0, part: "Head")
```

*   **Scripts come back ready to play:** `\![raise]`, `\![embed]` and `\![notify]` are already followed, and `%`
    words are filled in. Input boxes are answered straight away: a box asking the user's name gets the name in
    `Environment`, and any other box is closed, as if dismissed. Everything else (surfaces, choices, waits) is for
    the player.
*   **`ShioriHost.Environment`** holds what the host tells the ghost: the user's name and birthday, the installed
    ghosts, the shell.
*   **One host, one task.** A host is synchronous and not thread-safe. Engine calls from different hosts are
    serialized by one lock, and a file lock on the ghost's folder keeps the app and the widget from running the
    same ghost at once.

## Building and testing

*   **`Package.swift`:** one C/C++ target per engine (`CKawari`, `CSatori`, `CYAYA`), each with the file list and
    compiler settings of its upstream makefile, plus `UKAGAKA_EMBEDDED`, which switches off what iOS doesn't allow.
*   **Each engine's interface:** its `include/C<Engine>.h` header: `<engine>_shiori_load`, `_request`, `_unload`, for
    several ghosts at once. They're implemented in our `bridge/` code. Only the host calls them.
*   **Tests:** `Tests/ShioriEnginesTests`:
    *   `HostLogicTests`: the host against a scripted stand-in engine (messages, raise/embed, `%` words, locking).
    *   `HostEngineTests`: the real sample ghosts from `reference_files/` through the host. They greet, talk, react
        to taps and answer choices.
    *   `EngineTests`: raw requests to each engine.

    They run in `scripts/check/check.sh` (or `check.sh engines`), or with
    `swift test --package-path Packages/ShioriEngines`.
*   **Calls must be made one at a time.** The engines keep global state, so `NativeShioriEngine` serializes every
    call, and the suites that use real engines are serialized too.

## Where the sources came from

| Engine | Archive in `reference_files/` | SHA-256 |
|---|---|---|
| Kawari 8.2.8 | `kawari8_8.2.8.orig.tar.gz` (contains `kawari-828.zip`) | `326b4a8a893e93b68d0fa4c46c69862c9faa6ab6b4425f524a508bd9c8f6aa59` |
| Satori | `satoriya-shiori-unicode.zip` | `0779c085c179dc6e9720aaafc23515f2a6f9dfb8b9fb4651f2b7b667ea09f76d` |
| YAYA 600 | `yaya-shiori-600.zip` | `f1f7ec78f3251c80fa525c3613e1214268522f77ea46b9f093c300e55cfcfe8a` |
| LZMA SDK 25.01 | not kept: `lzma2501.7z` from 7-zip.org/sdk.html (`C/LzmaDec.c`, `LzmaDec.h`, `7zTypes.h`, `Precomp.h`, `Compiler.h`, `DOC/lzma-sdk.txt`) | `cbc3babd589d971e45971d787ff100be8aaa5eab15b2694497ec3e447009e1f2` |

YAYA's zip leaves its git submodules empty. They were cloned on 2026-10-14 at these commits:

| Library | Repository | Commit |
|---|---|---|
| deelx | github.com/ponapalt/deelx | `0af0457a760fa4d2a0a535a7d47442f6b5a33f7a` |
| gumbo | github.com/ponapalt/gumbo-parser-mirror | `c8846007c4d9a86046102c99fdbbd295f366f813` |
| parson | github.com/kgabis/parson | `ec53fb6528b45811df9db0db22cab96a94a96a11` |
| sqlite | github.com/ponapalt/sqlite-amalgamation-new | `d68ff7728bb3cee6ae51b3f91ce42e3b1d2558a8` |
| tinyxml2 | github.com/ponapalt/tinyxml2 | `007577b22c50b4d8bc72f127644669f4096773bb` |

Satori uses the same deelx (copied to `satori/deelx/`).

### Left out

*   **Windows-only files:** prebuilt Windows binaries (`.exe`, `.dll`). Satori's other tools (sodate, obu, httpc)
    and Kawari's tools and Windows/Java/Python plugin hosts are present in `src/` but won't be compiled.
*   **The libraries' extras:** their tests, benchmarks, docs and examples. Only the sources YAYA compiles, and their
    licences, are kept.
*   **Agent instruction files:** the upstream archives contain `CLAUDE.md` files. They are instructions for AI tools
    working on *those* projects, and in this repo they would be read as instructions for ours. Don't add them back.

**ninix-kagari** (`reference_files/ninix-kagari-master.zip`) is not vendored. It's GPLv2: use it to check how a
baseware behaves, never copy its code.
