//
//  SteamCMDParsingTests.swift
//  MythicTests
//

import Foundation
import Testing
@testable import Mythic

/// The Steam parsers, checked against real SteamCMD output (MythicTests/Fixtures/Steam), captured on
/// 2026-11-29 with `login anonymous` on macOS: the self-update bootstrap, `app_info_print` for 1007
/// (Steamworks SDK Redist) and 440 (Team Fortress 2), `licenses_print`, an `app_update 1007` install, a
/// second already-up-to-date run, and the resulting appmanifest. Only the scratch folder path was replaced.
enum SteamFixtures {
    static let directory = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/Steam")

    static func text(_ name: String) throws -> String {
        try String(contentsOf: directory.appending(path: name), encoding: .utf8)
    }

    static func lines(_ name: String) throws -> [String] {
        try text(name).components(separatedBy: "\n")
    }
}

struct SteamCMDOutputTests {
    @Test func installProgressLines() throws {
        let progress = try SteamFixtures.lines("install.txt").compactMap { line -> SteamCMDOutput.Progress? in
            if case .progress(let progress) = SteamCMDOutput.classify(line) { return progress }
            return nil
        }
        // verbatim: (0x3) reconfiguring, (0x61) downloading x2, (0x0) unknown
        #expect(progress.map(\.phase) == [.reconfiguring, .downloading, .downloading, .unknown])
        #expect(progress[1].stateFlags == 0x61)
        #expect(progress[1].percentage == 26.27)
        #expect(progress[1].currentBytes == 17_825_792)
        #expect(progress[1].totalBytes == 67_863_136)
        #expect(progress[1].phase.isDownloading)
    }

    @Test func installSuccess() throws {
        let lines = try SteamFixtures.lines("install.txt").map(SteamCMDOutput.classify)
        #expect(lines.contains(.success(appID: "1007", wasAlreadyUpToDate: false)))
    }

    @Test func alreadyUpToDate() throws {
        let lines = try SteamFixtures.lines("uptodate.txt").map(SteamCMDOutput.classify)
        #expect(lines.contains(.success(appID: "1007", wasAlreadyUpToDate: true)))
    }

    @Test func anonymousLoginSucceeds() throws {
        let lines = try SteamFixtures.lines("bootstrap-and-info.txt").map(SteamCMDOutput.classify)
        // "Connecting anonymously to Steam Public...OK"
        #expect(lines.contains(.loginResult(succeeded: true, detail: nil)))
        #expect(!lines.contains { if case .failure = $0 { true } else { false } })
    }

    @Test func bootstrapUsesOnlyNumericPrefixes() throws {
        let lines = try SteamFixtures.lines("bootstrap-and-info.txt")
        let classified = lines.map(SteamCMDOutput.classify)
        let percentages: [Int] = classified.compactMap { if case .bootstrap(let value?) = $0 { value } else { nil } }
        let unnumbered = classified.filter { if case .bootstrap(nil) = $0 { true } else { false } }
        #expect(percentages.first == 0)              // "[  0%] Checking for available update..."
        #expect(percentages.contains(100))           // "[100%] Download Complete."
        #expect(!unnumbered.isEmpty)                 // "[----] Applying update..."
    }

    // Shapes the anonymous captures can't produce, quoted from the PR's real-account notes.
    @Test(arguments: [
        ("Logging in user 'someone' [U:1:0] to Steam Public...ERROR (Invalid Password)", SteamCMDOutput.Line.failure(.invalidPassword)),
        ("Logging in user 'someone' [U:1:0] to Steam Public...", .loginInProgress),
        ("Waiting for confirmation...", .awaitingMobileConfirmation),
        ("Waiting for confirmation...OK", .loginResult(succeeded: true, detail: nil)),
        ("ERROR! Failed to install app '440' (No subscription)", .failure(.installFailed(appID: "440", reason: "No subscription"))),
        ("Two-factor code:", .prompt(.twoFactorCode)),
        ("\u{1B}[0mSteam Guard code:", .prompt(.steamGuardCode))
    ])
    func otherLineShapes(line: String, expected: SteamCMDOutput.Line) {
        #expect(SteamCMDOutput.classify(line) == expected)
    }
}

struct ValveDataFormatTests {
    @Test func realAppManifest() throws {
        let manifest = try #require(try ValveDataFormat.parseAppManifest(SteamFixtures.text("appmanifest_1007.acf")))
        #expect(manifest.appID == "1007")
        #expect(manifest.name == "Steamworks SDK Redist")
        #expect(manifest.installDirectoryName == "Steamworks SDK Redist")
        #expect(manifest.buildID == 25_329_704)
        #expect(manifest.targetBuildID == 25_329_704)
        #expect(manifest.sizeOnDisk == 67_863_136)
        #expect(manifest.isFullyInstalled)          // StateFlags 4
        #expect(!manifest.isUpdateAvailable)
        #expect(!manifest.requiresVerification)
    }

    @Test func manifestWithNewerTargetBuildNeedsUpdate() throws {
        let text = try SteamFixtures.text("appmanifest_1007.acf")
            .replacingOccurrences(of: "\"TargetBuildID\"\t\t\"25329704\"", with: "\"TargetBuildID\"\t\t\"25400000\"")
            .replacingOccurrences(of: "\"StateFlags\"\t\t\"4\"", with: "\"StateFlags\"\t\t\"6\"")
        let manifest = try #require(try ValveDataFormat.parseAppManifest(text))
        #expect(manifest.targetBuildID == 25_400_000)
        #expect(manifest.isUpdateAvailable)
    }

    @Test func realAppInfoForATool() throws {
        let info = try #require(ValveDataFormat.parseAppInfo(appID: "1007", from: SteamFixtures.text("bootstrap-and-info.txt")))
        #expect(info.name == "Steamworks SDK Redist")
        #expect(info.type == "tool")                 // "Tool" in the capture; lowercased on purpose
        #expect(!info.isGame)                        // filtered out of the library
        #expect(info.operatingSystems == ["windows", "macos", "linux"])
    }

    @Test func realAppInfoForAGame() throws {
        let info = try #require(ValveDataFormat.parseAppInfo(appID: "440", from: SteamFixtures.text("bootstrap-and-info.txt")))
        #expect(info.name == "Team Fortress 2")
        #expect(info.isGame)
        #expect(info.operatingSystems.contains("windows"))
        #expect(!info.launchOptions.isEmpty)
        #expect(info.preferredLaunchOption(forOperatingSystem: "windows")?.executable.lowercased().hasSuffix(".exe") == true)
    }

    @Test func unknownAppIDIsNil() throws {
        #expect(ValveDataFormat.parseAppInfo(appID: "999999999", from: try SteamFixtures.text("bootstrap-and-info.txt")) == nil)
    }

    @Test func realTruncatedLicence() throws {
        let packages = ValveDataFormat.parseLicenses(from: try SteamFixtures.text("bootstrap-and-info.txt"))
        let package = try #require(packages.first)
        #expect(packages.count == 1)
        #expect(package.packageID == "17906")
        #expect(package.totalAppCount == 737)
        #expect(package.listedAppIDs.first == "5")
        #expect(package.listedAppIDs.contains("440"))
        #expect(package.isTruncated)                 // "... (737 in total)" -- needs package_info_print
    }

    @Test(arguments: [
        #""a" { "b" "c" }"#,
        #""key" "value"// trailing comment"#,
        "\"tabs\"\t\t\"ok\""
    ])
    func parsesSmallDocuments(text: String) throws {
        #expect(!(try ValveDataFormat.parse(text)).isEmpty)
    }

    @Test func rejectsMalformedDocuments() {
        #expect(throws: (any Error).self) { try ValveDataFormat.parse(#""a" { "b" "c""#) }
        #expect(throws: (any Error).self) { try ValveDataFormat.parse(#""unterminated"#) }
    }
}

struct SteamSignOutTests {
    @Test func signOutRemovesTheCachedLoginButNotGames() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "MythicTests-\(UUID().uuidString)/Steam")
        let fileManager: FileManager = .default
        for folder in ["config", "userdata/123456789", "userdata/anonymous", "steamapps/common/Game"] {
            try fileManager.createDirectory(at: root.appending(path: folder), withIntermediateDirectories: true)
        }
        for file in ["config/config.vdf", "config/loginusers.vdf", "config/libraryfolders.vdf",
                     "userdata/123456789/localconfig.vdf", "steamapps/common/Game/Game.exe"] {
            try Data("x".utf8).write(to: root.appending(path: file))
        }

        Steam.removeLocalSession(steamRoot: root)

        let exists = { (path: String) in fileManager.fileExists(atPath: root.appending(path: path).path) }
        #expect(!exists("config/config.vdf"))            // cached login token
        #expect(!exists("config/loginusers.vdf"))
        #expect(!exists("userdata/123456789"))           // what hasCachedSession looks for
        #expect(exists("userdata/anonymous"))
        #expect(exists("config/libraryfolders.vdf"))
        #expect(exists("steamapps/common/Game/Game.exe"))
    }
}

/// SteamCMD's console log on a first sign-in with emailed Steam Guard (real output, 2026-11-29, user
/// name removed). The prompt never reached stdout, so it's read from here.
struct SteamGuardConsoleLogTests {
    static let firstSignIn = """
        [2026-11-29 15:31:07] Cached credentials not found.
        [2026-11-29 15:31:07] \("")
        password: \("")
        [2026-11-29 15:31:07] \("")
        Proceeding with login using username/password.
        [2026-11-29 15:31:07] Logging in user 'someone' [U:1:0] to Steam Public...
        [2026-11-29 15:31:11] \("")
        This computer has not been authenticated for your account using Steam Guard.
        [2026-11-29 15:31:11] Please check your email for the message from Steam, and enter the Steam Guard
         code from that message.
        You can also enter this code at any time using 'set_steam_guard_code'
         at the console.
        Steam Guard code:
        """

    @Test func emailedCodePromptIsFound() {
        #expect(SteamCMD.containsCodePrompt(Self.firstSignIn))
    }

    @Test func passwordPromptAloneIsNotACodePrompt() {
        // logged on every sign-in, and answered on stdin
        #expect(!SteamCMD.containsCodePrompt("[2026-11-29 15:31:07] \npassword: \nProceeding with login using username/password."))
    }

    @Test func mobileApprovalIsNotACodePrompt() {
        #expect(!SteamCMD.containsCodePrompt("Please confirm the login in the Steam Mobile app on your phone.\nWaiting for confirmation..."))
    }
}
