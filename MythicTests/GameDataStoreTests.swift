//
//  GameDataStoreTests.swift
//  MythicTests
//

import Foundation
import Testing
@testable import Mythic

/// Upstream issue #251: launch arguments are gone after quitting.
/// Games are classes, so editing one in place used to leave `library` untouched and nothing was saved.
@MainActor
struct GameDataStoreTests {
    static func makeStore() throws -> (GameDataStore, UserDefaults) {
        let defaults = try #require(UserDefaults(suiteName: "MythicTests.\(UUID().uuidString)"))
        return (GameDataStore(defaults: defaults), defaults)
    }

    static func storedGame(_ id: String, in defaults: UserDefaults) throws -> Game? {
        try defaults.decodeAndGet([AnyGame].self, forKey: "games")?.first(where: { $0.base.id == id })?.base
    }

    /// Waits for the store's deferred save; it runs on the next main-actor turn.
    static func settle() async {
        for _ in 0..<5 { await Task.yield() }
        try? await Task.sleep(for: .milliseconds(50))
    }

    @Test func addingAGameIsSaved() async throws {
        let (store, defaults) = try Self.makeStore()
        let game = GameLibraryCodingTests.makeLocalGame(title: "Added")

        store.library.insert(game)

        #expect(try Self.storedGame(game.id, in: defaults) != nil)
    }

    @Test func editingLaunchArgumentsInPlaceIsSaved() async throws {
        let (store, defaults) = try Self.makeStore()
        let game = GameLibraryCodingTests.makeLocalGame(title: "Args")
        store.library.insert(game)
        await Self.settle()

        game.launchArguments = ["-dx11", "-windowed"]
        await Self.settle()

        #expect(try Self.storedGame(game.id, in: defaults)?.launchArguments == ["-dx11", "-windowed"])
    }

    @Test func removingTheLastArgumentIsSaved() async throws {
        let (store, defaults) = try Self.makeStore()
        let game = GameLibraryCodingTests.makeLocalGame(title: "Remove")
        game.launchArguments = ["-dx11"]
        store.library.insert(game)
        await Self.settle()

        game.launchArguments.removeAll()
        await Self.settle()

        #expect(try Self.storedGame(game.id, in: defaults)?.launchArguments == [])
    }

    @Test func favouritingIsSavedAndSurvivesReload() async throws {
        let (store, defaults) = try Self.makeStore()
        let game = GameLibraryCodingTests.makeLocalGame(title: "Fav")
        store.library.insert(game)
        await Self.settle()

        game.isFavourited = true
        await Self.settle()

        // a fresh store on the same defaults is what the next app launch sees
        let reloaded = GameDataStore(defaults: defaults)
        #expect(reloaded.library.first(where: { $0.id == game.id })?.isFavourited == true)
    }
}
