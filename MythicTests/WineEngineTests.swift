//
//  WineEngineTests.swift
//  MythicTests
//

import Foundation
import Testing
@testable import Mythic

/// Engines are found and registered without touching the real app defaults or any real Wine build:
/// each test builds a fake one whose `bin/wine` is a script that prints a version.
struct WineEngineTests {
    static func tempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "MythicTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func defaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "MythicTests.\(UUID().uuidString)"))
    }

    /// Creates `<root>/bin/<binary>` printing `wine-<version>`, plus `<root>/lib`.
    @discardableResult
    static func makeFakeWine(at root: URL, binary: String = "wine", version: String = "10.0") throws -> URL {
        let bin = root.appending(path: "bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appending(path: "lib"), withIntermediateDirectories: true)
        let script = bin.appending(path: binary)
        try Data("#!/bin/sh\necho wine-\(version)\n".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return root
    }

    // MARK: finding Wine in what the user picked

    @Test func findsRootPickedDirectly() throws {
        let root = try Self.makeFakeWine(at: Self.tempDirectory().appending(path: "wine-10"))
        #expect(WineEngine.locateWineRoot(in: root).map { WineEngine.isSameFolder($0, root) } == true)
    }

    @Test func findsRootFromItsBinFolder() throws {
        let root = try Self.makeFakeWine(at: Self.tempDirectory().appending(path: "wine-10"))
        #expect(WineEngine.locateWineRoot(in: root.appending(path: "bin")).map { WineEngine.isSameFolder($0, root) } == true)
    }

    @Test func findsRootInMythicEngineLayout() throws {
        let engine = try Self.tempDirectory().appending(path: "Engine")
        try Self.makeFakeWine(at: engine.appending(path: "wine"), binary: "wine64", version: "7.7")
        #expect(WineEngine.locateWineRoot(in: engine).map { WineEngine.isSameFolder($0, engine.appending(path: "wine")) } == true)
    }

    @Test func findsRootInsideWineApp() throws {
        let app = try Self.tempDirectory().appending(path: "Wine Stable.app")
        try Self.makeFakeWine(at: app.appending(path: "Contents/Resources/wine"))
        #expect(WineEngine.locateWineRoot(in: app).map { WineEngine.isSameFolder($0, app.appending(path: "Contents/Resources/wine")) } == true)
    }

    @Test func findsRootInsideCrossOver() throws {
        let app = try Self.tempDirectory().appending(path: "CrossOver.app")
        try Self.makeFakeWine(at: app.appending(path: "Contents/SharedSupport/CrossOver"))
        #expect(WineEngine.locateWineRoot(in: app) != nil)
    }

    @Test func rejectsAFolderWithoutWine() throws {
        let folder = try Self.tempDirectory()
        try FileManager.default.createDirectory(at: folder.appending(path: "bin"), withIntermediateDirectories: true)
        #expect(WineEngine.locateWineRoot(in: folder) == nil)
        #expect(throws: WineEngine.NotAWineBuildError.self) { try WineEngine.add(from: folder, in: Self.defaults()) }
    }

    // MARK: wine vs wine64

    @Test func newerBuildsUseWine() throws {
        let root = try Self.makeFakeWine(at: Self.tempDirectory(), binary: "wine")
        let engine = WineEngine(id: "x", name: "x", wineRoot: root)
        #expect(engine.wineExecutableURL?.lastPathComponent == "wine")
    }

    @Test func olderBuildsPreferWine64() throws {
        let root = try Self.makeFakeWine(at: Self.tempDirectory(), binary: "wine", version: "7.7")
        try Self.makeFakeWine(at: root, binary: "wine64", version: "7.7")
        let engine = WineEngine(id: "x", name: "x", wineRoot: root)
        #expect(engine.wineExecutableURL?.lastPathComponent == "wine64")
    }

    @Test func readsVersion() throws {
        let engine = WineEngine(id: "x", name: "x", wineRoot: try Self.makeFakeWine(at: Self.tempDirectory(), version: "11.2"))
        #expect(engine.versionString() == "wine-11.2")
        #expect(engine.majorVersion() == 11)
    }

    @Test func missingEngineIsUnavailable() {
        let engine = WineEngine(id: "x", name: "Gone", wineRoot: URL(filePath: "/Volumes/MythicTestsNoSuchDrive/wine"))
        #expect(!engine.isAvailable)
        #expect(engine.versionString() == nil)
    }

    // MARK: registry

    @Test func addResolveRemove() throws {
        let defaults = try Self.defaults()
        let app = try Self.tempDirectory().appending(path: "Wine Stable.app")
        try Self.makeFakeWine(at: app.appending(path: "Contents/Resources/wine"), version: "10.0")

        let added = try WineEngine.add(from: app, in: defaults)
        #expect(added.name == "Wine Stable (wine-10.0)")
        #expect(WineEngine.all(in: defaults).map(\.id) == [WineEngine.builtInID, added.id])
        #expect(WineEngine.resolve(id: added.id, in: defaults) == added)

        try WineEngine.remove(id: added.id, in: defaults)
        #expect(WineEngine.added(in: defaults).isEmpty)
        #expect(FileManager.default.fileExists(atPath: app.path), "removing an engine must not delete its files")
    }

    @Test func addingTheSameBuildTwiceKeepsOneEntry() throws {
        let defaults = try Self.defaults()
        let root = try Self.makeFakeWine(at: Self.tempDirectory())
        let first = try WineEngine.add(from: root, in: defaults)
        let second = try WineEngine.add(from: root.appending(path: "bin"), in: defaults)
        #expect(first.id == second.id)
        #expect(WineEngine.added(in: defaults).count == 1)
    }

    @Test(arguments: [nil, WineEngine.builtInID, "removed-engine-id"])
    func unknownOrMissingIDMeansMythicEngine(id: String?) throws {
        #expect(WineEngine.resolve(id: id, in: try Self.defaults()).isBuiltIn)
    }

    // MARK: container settings

    @Test func containerSettingsWithoutEngineIDStillDecode() throws {
        // a Properties.plist written before engines were selectable
        let old: [String: Any] = ["metalHUD": false, "msync": true, "retinaMode": true, "dxvk": false,
                                  "dxvkAsync": false, "scaling": 192, "avx2": true]
        let data = try PropertyListSerialization.data(fromPropertyList: old, format: .binary, options: 0)
        let settings = try PropertyListDecoder().decode(Wine.Container.Settings.self, from: data)
        #expect(settings.engineID == nil)
        #expect(settings.msync)
    }

    @Test func containerSettingsKeepEngineID() throws {
        let settings = Wine.Container.Settings(engineID: "abc")
        let decoded = try PropertyListDecoder().decode(Wine.Container.Settings.self,
                                                       from: PropertyListEncoder().encode(settings))
        #expect(decoded.engineID == "abc")
    }
}

/// `wineboot --init` success: Wine 11 stopped printing the "configuration … has been updated" line.
struct PrefixInitialisationTests {
    static func prefix(withDriveC: Bool, withSystemReg: Bool) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "MythicTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        if withDriveC { try FileManager.default.createDirectory(at: url.appending(path: "drive_c"), withIntermediateDirectories: true) }
        if withSystemReg { try Data().write(to: url.appending(path: "system.reg")) }
        return url
    }

    @Test func oldWineMessageCounts() throws {
        let url = try Self.prefix(withDriveC: false, withSystemReg: false)
        let result = Process.CommandResult(standardOutput: nil,
                                           standardError: "wine: configuration in L\"\(url.path)\" has been updated.\n")
        #expect(Wine.didInitialisePrefix(at: url, bootResult: result))
    }

    @Test func wine11WithoutMessageCountsWhenPrefixIsComplete() throws {
        let url = try Self.prefix(withDriveC: true, withSystemReg: true)
        let result = Process.CommandResult(standardOutput: nil, standardError: "[mvk-info] MoltenVK version 1.4.0\n")
        #expect(Wine.didInitialisePrefix(at: url, bootResult: result))
    }

    @Test func incompletePrefixFails() throws {
        let url = try Self.prefix(withDriveC: true, withSystemReg: false)
        #expect(!Wine.didInitialisePrefix(at: url, bootResult: .init(standardOutput: nil, standardError: "")))
    }
}
