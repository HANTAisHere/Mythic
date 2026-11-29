//
//  InstallerScanTests.swift
//  MythicTests
//

import Foundation
import Testing
@testable import Mythic

/// Finding the game an installer put into a container (Install from .exe flow).
struct InstallerScanTests {
    /// A fake container; files are (path under drive_c, size in bytes).
    static func makeContainer(_ files: [(String, Int)]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "MythicTests-\(UUID().uuidString)")
        for (path, size) in files {
            let url = root.appending(path: "drive_c/\(path)")
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(count: size).write(to: url)
        }
        return root
    }

    @Test func findsOnlyNewGameExecutables() throws {
        let container = try Self.makeContainer([
            ("windows/system32/notepad.exe", 10),
            ("Program Files/Existing/Old.exe", 10)
        ])
        let before = InstallerScan.executables(inContainerAt: container)
        #expect(before.count == 1)                       // windows/ is skipped

        for (path, size) in [("Program Files (x86)/Cool Game/CoolGame.exe", 50_000_000),
                             ("Program Files (x86)/Cool Game/unins000.exe", 3_000_000),
                             ("Program Files (x86)/Cool Game/_CommonRedist/vcredist_x64.exe", 20_000_000),
                             ("Program Files (x86)/Cool Game/Engine/Binaries/CrashReportClient.exe", 30_000_000),
                             ("Program Files (x86)/Cool Game/tools/ModTool.exe", 2_000_000)] {
            let url = container.appending(path: "drive_c/\(path)")
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(count: size).write(to: url)
        }

        let candidates = InstallerScan.newGameExecutables(before: before, after: InstallerScan.executables(inContainerAt: container))
        #expect(candidates.map(\.lastPathComponent) == ["CoolGame.exe", "ModTool.exe"])
    }

    @Test func shallowerWinsWhenSizesAreClose() throws {
        let container = try Self.makeContainer([("Games/X/x.exe", 1_000_000), ("Games/X/bin/deep/x64.exe", 1_500_000)])
        let ranked = InstallerScan.rank(Array(InstallerScan.executables(inContainerAt: container)))
        #expect(ranked.first?.lastPathComponent == "x.exe")
    }

    @Test func muchBiggerWinsEvenWhenDeeper() throws {
        let container = try Self.makeContainer([("Games/X/launcher.exe", 1_000_000), ("Games/X/bin/x64/game.exe", 90_000_000)])
        let ranked = InstallerScan.rank(Array(InstallerScan.executables(inContainerAt: container)))
        #expect(ranked.first?.lastPathComponent == "game.exe")
    }

    @Test(arguments: [
        ("Program Files (x86)/Cool Game/bin/CoolGame.exe", "Cool Game"),
        ("GOG Games/Witcher 3/bin/x64/witcher3.exe", "Witcher 3"),
        ("users/me/AppData/Local/Thing/thing.exe", "thing"),
        ("Program Files/loose.exe", "loose")
    ])
    func suggestsTitles(path: String, title: String) {
        let container = URL(filePath: "/tmp/c")
        #expect(InstallerScan.suggestedTitle(for: container.appending(path: "drive_c/\(path)"), inContainerAt: container) == title)
    }
}

/// Files dropped onto the library (upstream #285).
struct DroppedFileTests {
    @Test(arguments: [
        ("/Applications/Game.app", "game-macOS"),
        ("/tmp/Game.exe", "game-windows"),
        ("/tmp/GameSetup.exe", "installer"),
        ("/tmp/setup_witcher3_v4.04.exe", "installer"),
        ("/tmp/Install Game.exe", "installer"),
        ("/tmp/game.msi", "installer"),
        ("/tmp/unins000.exe", "none"),
        ("/tmp/readme.txt", "none")
    ])
    func classifies(path: String, expected: String) {
        let result: String = switch DroppedFile.classify(URL(filePath: path)) {
        case .game(_, .macOS): "game-macOS"
        case .game(_, .windows): "game-windows"
        case .installer: "installer"
        case nil: "none"
        }
        #expect(result == expected)
    }
}
