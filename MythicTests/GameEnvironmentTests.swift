//
//  GameEnvironmentTests.swift
//  MythicTests
//

import Foundation
import Testing
@testable import Mythic

/// Per-game environment variables (upstream #275).
struct GameEnvironmentTests {
    @Test func gameVariablesGoOnTopOfTheContainers() {
        let environment = Game.launchEnvironment(base: ["WINEMSYNC": "1", "MTL_HUD_ENABLED": "1"],
                                                 game: ["MTL_HUD_ENABLED": "0", "SteamDeck": "1"])
        #expect(environment == ["WINEMSYNC": "1", "MTL_HUD_ENABLED": "0", "SteamDeck": "1"])
    }

    @Test func dllOverridesAreCombinedNotReplaced() {
        // DXVK's container override must survive a game override, and the game's comes last
        let environment = Game.launchEnvironment(base: ["WINEDLLOVERRIDES": "d3d10core,d3d11=n,b"],
                                                 game: ["WINEDLLOVERRIDES": "dinput8=n,b"])
        #expect(environment["WINEDLLOVERRIDES"] == "d3d10core,d3d11=n,b;dinput8=n,b")
    }

    @Test func gameOnlyOverridesPassThrough() {
        #expect(Game.launchEnvironment(base: [:], game: ["WINEDLLOVERRIDES": "dinput8=n,b"])["WINEDLLOVERRIDES"] == "dinput8=n,b")
    }

    @Test func variablesAreSavedAndOldEntriesStillLoad() throws {
        let game = GameLibraryCodingTests.makeLocalGame(title: "Env")
        game.environmentVariables = ["SteamDeck": "1"]
        let data = try PropertyListEncoder().encode([AnyGame(game)])
        let restored = try #require(try PropertyListDecoder().decode([AnyGame].self, from: data).first?.base)
        #expect(restored.environmentVariables == ["SteamDeck": "1"])

        // an entry written before this field existed
        let old = try PropertyListEncoder().encode([AnyGame(GameLibraryCodingTests.makeLocalGame(title: "Old"))])
        let plist = try #require(PropertyListSerialization.propertyList(from: old, format: nil) as? [[String: Any]])
        #expect(plist.first?["environmentVariables"] == nil)
        #expect(try PropertyListDecoder().decode([AnyGame].self, from: old).first?.base.environmentVariables == [:])
    }

    @Test(arguments: [
        ("SteamDeck=1", "SteamDeck", "1"),
        ("export DXVK_HUD=full", "DXVK_HUD", "full"),
        ("WINEDLLOVERRIDES=\"dinput8=n,b\"", "WINEDLLOVERRIDES", "dinput8=n,b"),
        (" KEY = spaced value ", "KEY", "spaced value"),
        ("EMPTY=", "EMPTY", "")
    ])
    func parsesEntries(text: String, key: String, value: String) throws {
        let parsed = try #require(EnvironmentVariablesEditor.parse(text))
        #expect(parsed.key == key)
        #expect(parsed.value == value)
    }

    @Test(arguments: ["no equals sign", "=value", "1ABC=x", "BAD-NAME=x", "SPACE NAME=x"])
    func rejectsBadEntries(text: String) {
        #expect(EnvironmentVariablesEditor.parse(text) == nil)
    }
}

/// Per-game Performance HUD / AVX2 (M6), stored as the game's own environment variables.
struct GameSettingOverrideTests {
    @Test func performanceHUDSetsBothHUDs() {
        var environment: [String: String] = ["SteamDeck": "1"]
        GameSettingOverride.performanceHUD.apply(.on, to: &environment)
        #expect(environment == ["SteamDeck": "1", "MTL_HUD_ENABLED": "1", "DXVK_HUD": "full"])
        #expect(GameSettingOverride.performanceHUD.choice(in: environment) == .on)

        GameSettingOverride.performanceHUD.apply(.off, to: &environment)
        #expect(environment["MTL_HUD_ENABLED"] == "0")
        #expect(GameSettingOverride.performanceHUD.choice(in: environment) == .off)

        GameSettingOverride.performanceHUD.apply(.containerDefault, to: &environment)
        #expect(environment == ["SteamDeck": "1"])
        #expect(GameSettingOverride.performanceHUD.choice(in: environment) == .containerDefault)
    }

    @Test func overrideWinsOverTheContainer() {
        var game: [String: String] = [:]
        GameSettingOverride.avx2.apply(.off, to: &game)
        let environment = Game.launchEnvironment(base: ["ROSETTA_ADVERTISE_AVX": "1", "WINEMSYNC": "1"], game: game)
        #expect(environment["ROSETTA_ADVERTISE_AVX"] == "0")
        #expect(environment["WINEMSYNC"] == "1")
    }
}
