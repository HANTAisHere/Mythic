//
//  LocalGameMoveTests.swift
//  MythicTests
//

import Foundation
import Testing
@testable import Mythic

/// Upstream issue #235 ("Can't move game location"); fix in upstream PR #290.
/// Before the fix, `LocalGameManager.move` builds an operation labelled `.uninstall` and never queues it,
/// so nothing is moved.
@MainActor
struct LocalGameMoveTests {
    @Test func moveIsLabelledAsMove() async throws {
        let (game, _, destination) = try Self.makeInstalledGame()

        let operation = try await LocalGameManager.move(game: game, to: destination)

        #expect(operation.type == .move)
    }

    @Test func moveActuallyMovesTheFiles() async throws {
        let (game, source, destination) = try Self.makeInstalledGame()

        try await LocalGameManager.move(game: game, to: destination)

        // the operation runs on GameOperationManager's queue; give it a moment
        for _ in 0..<50 where !FileManager.default.fileExists(atPath: destination.path) {
            try await Task.sleep(for: .milliseconds(100))
        }

        #expect(FileManager.default.fileExists(atPath: destination.path))
        #expect(!FileManager.default.fileExists(atPath: source.path))
        if case .installed(let location, _) = game.installationState {
            #expect(location == destination)
        } else {
            Issue.record("game is no longer installed")
        }
    }

    static func makeInstalledGame() throws -> (LocalGame, source: URL, destination: URL) {
        let root = FileManager.default.temporaryDirectory.appending(path: "MythicTests-\(UUID().uuidString)")
        let source = root.appending(path: "old/Game.exe")
        let destination = root.appending(path: "new/Game.exe")
        try FileManager.default.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("test".utf8).write(to: source)

        let game = LocalGame(title: "MoveTest",
                             installationState: .installed(location: source, platform: .windows),
                             containerURL: root.appending(path: "Container"))
        return (game, source, destination)
    }
}
