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
    /// as a newer build (e.g. one with GOG) would write it.
    static func libraryWithUnknownStorefront() throws -> Data {
        let entries = [AnyGame(makeLocalGame(title: "Known")), AnyGame(makeLocalGame(title: "FromNewerBuild"))]
        let data = try PropertyListEncoder().encode(entries)

        var plist = try #require(
            PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]]
        )
        plist[1]["storefront"] = ["gog": [String: Any]()]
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

    /// PR #292 alone kept the unknown entry as a plain `Game`, so saving the library again dropped its
    /// storefront tag. `UnknownStorefrontGame` keeps the stored entry and writes it back unchanged.
    @Test func unknownStorefrontTagSurvivesResave() throws {
        let decoded = try PropertyListDecoder().decode([AnyGame].self, from: Self.libraryWithUnknownStorefront())
        let resaved = try PropertyListEncoder().encode(decoded)

        let plist = try #require(
            PropertyListSerialization.propertyList(from: resaved, format: nil) as? [[String: Any]]
        )
        #expect(plist.count == 2)
        #expect(plist.last?["storefront"] != nil, "storefront tag of the unknown entry was dropped on re-save")
    }

    /// Every field of the unknown entry -- not just the tag -- comes back byte-for-byte equivalent,
    /// including types a naive round trip gets wrong (Bool vs Int, Date, Data, nesting).
    @Test func unknownEntryIsRewrittenUnchanged() throws {
        let entry: [String: Any] = [
            "id": "1623730", "title": "From a newer build",
            "storefront": ["gog": [String: Any]()],
            "installationState": ["uninstalled": [String: Any]()],
            "launchArguments": ["-dx12"], "isFavourited": true,
            "playTime": 3600, "rating": 4.5, "added": Date(timeIntervalSince1970: 1_800_000_000),
            "blob": Data([0, 1, 2]), "nested": ["depth": [["a": false]]]
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: [entry], format: .binary, options: 0)

        let decoded = try PropertyListDecoder().decode([AnyGame].self, from: data)
        #expect(decoded.first?.base is UnknownStorefrontGame)
        #expect(decoded.first?.base.title == "From a newer build")

        let resaved = try PropertyListEncoder().encode(decoded)
        let before = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? NSArray)
        let after = try #require(PropertyListSerialization.propertyList(from: resaved, format: nil) as? NSArray)
        #expect(before == after)
        // NSNumber equality treats true == 1; check the Bool stayed a Bool
        let flag = try #require((after.firstObject as? NSDictionary)?["isFavourited"] as? NSNumber)
        #expect(CFGetTypeID(flag) == CFBooleanGetTypeID())
    }
}

struct UnknownEntryVisibilityTests {
    @Test func onlyKnownStorefrontsAreActionable() throws {
        let data = try GameLibraryCodingTests.libraryWithUnknownStorefront()
        let decoded = try PropertyListDecoder().decode([AnyGame].self, from: data).map(\.base)
        #expect(decoded.filter(UnknownStorefrontGame.isActionable).map(\.title) == ["Known"])
        #expect(!UnknownStorefrontGame.isActionable(Game(id: "x", title: "bare", installationState: .uninstalled)))
    }
}
