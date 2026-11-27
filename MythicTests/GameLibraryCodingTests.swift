//
//  GameLibraryCodingTests.swift
//  MythicTests
//

import Foundation
import Testing
@testable import Mythic

/// The library is persisted as `[AnyGame]` JSON in `UserDefaults` (see `GameDataStore`).
struct GameLibraryCodingTests {
    static let containerURL = URL(filePath: "/tmp/MythicTests/Container")

    static func makeLocalGame(title: String) -> LocalGame {
        LocalGame(title: title,
                  installationState: .installed(location: URL(filePath: "/tmp/MythicTests/\(title).exe"),
                                                platform: .windows),
                  containerURL: containerURL)
    }

    @Test func localGameRoundTrips() throws {
        let game = Self.makeLocalGame(title: "Example")
        game.launchArguments = ["-windowed"]
        game.isFavourited = true

        let data = try JSONEncoder().encode([AnyGame(game)])
        let decoded = try JSONDecoder().decode([AnyGame].self, from: data)

        let restored = try #require(decoded.first?.base as? LocalGame)
        #expect(restored.id == game.id)
        #expect(restored.title == "Example")
        #expect(restored.launchArguments == ["-windowed"])
        #expect(restored.isFavourited)
        #expect(restored.storefront == .local)
    }

    /// One entry from a storefront this build doesn't know (e.g. a Steam game written by a newer build)
    /// currently makes the whole array fail to decode, so the library shows up empty.
    /// Upstream issue #287/#288/#243, fix proposed in upstream PR #292.
    @Test func unknownStorefrontDoesNotEmptyLibrary() throws {
        let known = Self.makeLocalGame(title: "Known")
        let unknown = Self.makeLocalGame(title: "FromNewerBuild")

        var entries = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode([AnyGame(known), AnyGame(unknown)])) as? [[String: Any]]
        )
        entries[1]["storefront"] = ["steam": [String: String]()]
        let data = try JSONSerialization.data(withJSONObject: entries)

        withKnownIssue("Library decoding is all-or-nothing until the #292 fix lands") {
            let decoded = try JSONDecoder().decode([AnyGame].self, from: data)
            #expect(decoded.map(\.base.title) == ["Known"])
        }
    }
}
