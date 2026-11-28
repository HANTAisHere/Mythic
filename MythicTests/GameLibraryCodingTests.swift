//
//  GameLibraryCodingTests.swift
//  MythicTests
//

import Foundation
import Testing
@testable import Mythic

/// The library is persisted as `[AnyGame]` in `UserDefaults` with `PropertyListEncoder`
/// (see `GameDataStore` and `UserDefaults.encodeAndSet` / `decodeAndGet`).
struct GameLibraryCodingTests {
    static let containerURL = URL(filePath: "/tmp/MythicTests/Container")

    static func makeLocalGame(title: String) -> LocalGame {
        LocalGame(title: title,
                  installationState: .installed(location: URL(filePath: "/tmp/MythicTests/\(title).exe"),
                                                platform: .windows),
                  containerURL: containerURL)
    }

    /// A stored library where the second entry has a storefront tag this build doesn't know,
    /// as a newer build (e.g. one with Steam) would write it.
    static func libraryWithUnknownStorefront() throws -> Data {
        let entries = [AnyGame(makeLocalGame(title: "Known")), AnyGame(makeLocalGame(title: "FromNewerBuild"))]
        let data = try PropertyListEncoder().encode(entries)

        var plist = try #require(
            PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]]
        )
        plist[1]["storefront"] = ["steam": [String: Any]()]
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
    }

    @Test func localGameRoundTrips() throws {
        let game = Self.makeLocalGame(title: "Example")
        game.launchArguments = ["-windowed"]
        game.isFavourited = true

        let data = try PropertyListEncoder().encode([AnyGame(game)])
        let decoded = try PropertyListDecoder().decode([AnyGame].self, from: data)

        let restored = try #require(decoded.first?.base as? LocalGame)
        #expect(restored.id == game.id)
        #expect(restored.title == "Example")
        #expect(restored.launchArguments == ["-windowed"])
        #expect(restored.isFavourited)
        #expect(restored.storefront == .local)
    }

    /// Upstream issues #287/#288/#243; fix in upstream PR #292.
    /// Fails before the fix: the whole array throws, and `decodeAndGet` turns that into an empty library.
    @Test func unknownStorefrontDoesNotEmptyLibrary() throws {
        let data = try Self.libraryWithUnknownStorefront()

        let decoded = try PropertyListDecoder().decode([AnyGame].self, from: data)

        #expect(decoded.count == 2)
        #expect(decoded.first?.base is LocalGame)
        #expect(decoded.first?.base.title == "Known")
    }

    /// Goes through the app's real read path, which swallows errors into `nil`.
    @Test func unknownStorefrontThroughUserDefaults() throws {
        let defaults = try #require(UserDefaults(suiteName: "MythicTests.\(UUID().uuidString)"))
        defaults.set(try Self.libraryWithUnknownStorefront(), forKey: "games")

        let library = try defaults.decodeAndGet([AnyGame].self, forKey: "games")

        #expect(library?.count == 2)
    }

    /// What PR #292 does with the unknown entry: it is kept as a plain `Game`, so if the library is
    /// saved again its storefront tag is gone. This checks whether the tag survives a re-save.
    /// Known issue until unknown entries are preserved verbatim (planned with Steam support, M3).
    @Test func unknownStorefrontTagSurvivesResave() throws {
        let decoded = try PropertyListDecoder().decode([AnyGame].self, from: Self.libraryWithUnknownStorefront())
        let resaved = try PropertyListEncoder().encode(decoded)

        let plist = try #require(
            PropertyListSerialization.propertyList(from: resaved, format: nil) as? [[String: Any]]
        )
        #expect(plist.count == 2)
        withKnownIssue("PR #292 keeps unknown entries as plain Game, dropping their storefront tag on re-save") {
            #expect(plist.last?["storefront"] != nil, "storefront tag of the unknown entry was dropped on re-save")
        }
    }
}
