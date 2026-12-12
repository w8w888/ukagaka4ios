// swift-tools-version:6.0
// The ghosts' own dictionary engines (SHIORI): Kawari, Satori and YAYA, built from the upstream sources in each
// target's vendor/ folder (see README.md and PATCHES.md), and the Swift host that runs ghosts on them
// (`import ShioriEngines`). Each C target's include/ header is its whole interface.
import PackageDescription

// Every engine is built as the app runs it: no starting other programs (YAYA's EXECUTE), on macOS too, so the tests
// here behave like the device. Upstream code is old and noisy, so its warnings are off.
let common: [CXXSetting] = [.define("UKAGAKA_EMBEDDED"), .unsafeFlags(["-w"])]
let commonC: [CSetting] = [.define("UKAGAKA_EMBEDDED"), .unsafeFlags(["-w"])]

let package = Package(
    name: "ShioriEngines",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "ShioriEngines", targets: ["ShioriEngines"]),
    ],
    targets: [
        // The host: SHIORI/3.0 requests and responses, host information, raise/embed, %words, random talk
        .target(
            name: "ShioriEngines",
            dependencies: ["CKawari", "CSatori", "CYAYA", "CSaori", "CLzma"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        // Plugins built into the app (SaoriBuiltins), which the engines ask for before they try to load a plugin file
        .target(name: "CSaori", path: "Sources/CSaori", publicHeadersPath: "include"),
        // Kawari 8.2.8: the files of upstream files.mak (CORESRC, KISSRC, CRYPTSRC), with our bridge in place of
        // shiori/shiori.cpp. No native plugin (SAORI) loader; plugins built into the app (CSaori) only.
        .target(
            name: "CKawari",
            dependencies: ["CSaori"],
            path: "Sources/CKawari",
            exclude: ["vendor/src/libkawari/kawari_rc.sjis"],  // the source kawari_rc_sjis_encoded.h was made from
            sources: [
                "vendor/src/libkawari",
                "vendor/src/kis",
                "vendor/src/misc/misc.cpp", "vendor/src/misc/mt19937ar.cpp", "vendor/src/misc/l10n.cpp",
                "vendor/src/misc/phttp.cpp", "vendor/src/misc/base64.cpp",
                "vendor/src/saori/saori.cpp", "vendor/src/saori/saori_module.cpp", "vendor/src/saori/saori_unique.cpp",
                "vendor/src/shiori/kawari_shiori.cpp", "vendor/src/shiori/shiori_object.cpp",
                "bridge",
            ],
            publicHeadersPath: "include",
            cxxSettings: common + [.headerSearchPath("vendor/src")],
            linkerSettings: [.linkedLibrary("iconv")]
        ),
        // Satori: LIBSATORI_OBJ of upstream satori/makefile.posix.
        .target(
            name: "CSatori",
            dependencies: ["CSaori"],
            path: "Sources/CSatori",
            sources: [
                "vendor/_/Sender.cpp", "vendor/_/charset.cpp", "vendor/_/Utilities.cpp", "vendor/_/calc.cpp",
                "vendor/_/calc_float.cpp", "vendor/_/stltool.cpp", "vendor/_/mt19937ar.cpp", "vendor/_/random.cpp",
                "vendor/satori/SakuraCS.cpp", "vendor/satori/SakuraClient.cpp", "vendor/satori/SakuraDLLClient.cpp",
                "vendor/satori/SakuraDLLHost.cpp", "vendor/satori/SaoriClient.cpp", "vendor/satori/SaoriHost.cpp",
                "vendor/satori/satori.cpp", "vendor/satori/satoriTranslate.cpp", "vendor/satori/satori_AnalyzeRequest.cpp",
                "vendor/satori/satori_builtin.cpp", "vendor/satori/satori_CreateResponce.cpp",
                "vendor/satori/satori_EventOperation.cpp", "vendor/satori/satori_Kakko.cpp",
                "vendor/satori/satori_load_dict.cpp", "vendor/satori/satori_load_unload.cpp",
                "vendor/satori/satori_sentence.cpp", "vendor/satori/satori_tool.cpp", "vendor/satori/shiori_plugin.cpp",
                "vendor/satori/ssu.cpp",
                "bridge",
            ],
            publicHeadersPath: "include",
            cxxSettings: common + [.define("POSIX"), .define("SATORI_DLL"),
                                   .headerSearchPath("vendor/satori"), .headerSearchPath("vendor/_")],
            linkerSettings: [.linkedLibrary("iconv")]
        ),
        // YAYA 600: LIBAYA5_OBJ of upstream makefile.posix.
        .target(
            name: "CYAYA",
            dependencies: ["CSaori"],
            path: "Sources/CYAYA",
            sources: [
                "vendor/aya5.cpp", "vendor/ayavm.cpp", "vendor/basis.cpp", "vendor/ccct.cpp", "vendor/comment.cpp",
                "vendor/crc32.c", "vendor/dir_enum.cpp", "vendor/duplevinfo.cpp", "vendor/file.cpp", "vendor/file1.cpp",
                "vendor/function.cpp", "vendor/globalvariable.cpp",
                "vendor/gumbo/src/attribute.c", "vendor/gumbo/src/char_ref.c", "vendor/gumbo/src/char_ref_gperf.c",
                "vendor/gumbo/src/error.c", "vendor/gumbo/src/parser.c", "vendor/gumbo/src/string_buffer.c",
                "vendor/gumbo/src/string_piece.c", "vendor/gumbo/src/tag.c", "vendor/gumbo/src/tokenizer.c",
                "vendor/gumbo/src/utf8.c", "vendor/gumbo/src/util.c", "vendor/gumbo/src/vector.c",
                "vendor/html.cpp", "vendor/jsonxml.cpp", "vendor/lib.cpp", "vendor/lib1.cpp", "vendor/localvariable.cpp",
                "vendor/log.cpp", "vendor/logexcode.cpp", "vendor/manifest.cpp", "vendor/md5c.c", "vendor/messages.cpp",
                "vendor/misc.cpp", "vendor/mt19937ar.cpp", "vendor/parson/parson.c", "vendor/parser0.cpp",
                "vendor/parser1.cpp", "vendor/selecter.cpp", "vendor/sha1.c", "vendor/sqlite3_yaya.c",
                "vendor/sqlitedb.cpp", "vendor/sysfunc.cpp", "vendor/tinyxml2/tinyxml2.cpp", "vendor/value.cpp",
                "vendor/variable.cpp", "vendor/wsex.cpp", "vendor/yamltoml.cpp", "vendor/posix_utils.cpp",
                "bridge",
            ],
            publicHeadersPath: "include",
            cSettings: commonC + [.define("POSIX"), .define("_FILE_OFFSET_BITS", to: "64"), .headerSearchPath("vendor")],
            cxxSettings: common + [.define("POSIX"), .define("_FILE_OFFSET_BITS", to: "64"), .headerSearchPath("vendor")],
            linkerSettings: [.linkedLibrary("iconv")]
        ),
        // The LZMA decoder of the LZMA SDK 25.01 (public domain), for .nar files whose entries are LZMA-compressed
        .target(
            name: "CLzma",
            path: "Sources/CLzma",
            exclude: ["vendor/lzma-sdk.txt"],
            sources: ["vendor/LzmaDec.c", "bridge"],
            publicHeadersPath: "include",
            cSettings: commonC
        ),
        .testTarget(
            name: "ShioriEnginesTests",
            dependencies: ["ShioriEngines", "CKawari", "CSatori", "CYAYA", "CSaori"],
            path: "Tests/ShioriEnginesTests"
        ),
    ],
    swiftLanguageModes: [.v5],
    cLanguageStandard: .gnu11,
    cxxLanguageStandard: .gnucxx11
)
