//
//  EngineCatalogTests.swift
//  MythicTests
//

import Foundation
import Testing
@testable import Mythic

/// Release resolution against real GitHub API responses (Fixtures/Engines, captured 2026-11-29, trimmed
/// to the fields used).
struct EngineCatalogTests {
    static func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/Engines/\(name)"))
    }

    static func entry(_ id: String) throws -> EngineCatalog.Entry {
        try #require(EngineCatalog.entries.first { $0.id == id })
    }

    static func resolve(_ id: String, fixture: String) throws -> EngineCatalog.Release? {
        guard case .gitHubRelease(_, let prefix, let suffix) = try entry(id).source else { return nil }
        return try EngineCatalog.latestGitHubRelease(in: try Self.fixture(fixture), assetPrefix: prefix, assetSuffix: suffix)
    }

    @Test func winecxGPTK() throws {
        let release = try #require(try Self.resolve("winecx-gptk", fixture: "dappermint_winecx-gptk-releases.json"))
        #expect(release.version == "runtime-v4.8.1")
        #expect(release.downloadURL.lastPathComponent == "Libraries.tar.gz")   // not the .sha256 beside it
        // the checksum we verified by hand earlier for this exact file
        #expect(release.sha256 == "e8b23bafa4e41be6c8ad468581bc92b86758bfd13c6fb4091585a33a4ec257d7")
        #expect(release.size == 458_712_088)
    }

    @Test func wineHQDevelAndStaging() throws {
        let devel = try #require(try Self.resolve("winehq-devel", fixture: "Gcenx_macOS_Wine_builds-releases.json"))
        #expect(devel.version == "11.21")
        #expect(devel.downloadURL.lastPathComponent == "wine-devel-11.21-osx64.tar.xz")
        #expect(devel.sha256?.count == 64)

        let staging = try #require(try Self.resolve("winehq-staging", fixture: "Gcenx_macOS_Wine_builds-releases.json"))
        #expect(staging.version == "11.21")
        #expect(staging.downloadURL.lastPathComponent == "wine-staging-11.21-osx64.tar.xz")
    }

    @Test func skipsDraftsAndPrereleasesAndPicksNewest() throws {
        let json = """
            [
              {"tag_name":"2.0-beta","draft":false,"prerelease":true,"published_at":"2026-11-20T00:00:00Z",
               "assets":[{"name":"wine-devel-2.0-osx64.tar.xz","size":1,"browser_download_url":"https://x/b","digest":null}]},
              {"tag_name":"1.9","draft":true,"published_at":"2026-11-10T00:00:00Z","prerelease":false,
               "assets":[{"name":"wine-devel-1.9-osx64.tar.xz","size":1,"browser_download_url":"https://x/d","digest":null}]},
              {"tag_name":"1.7","draft":false,"prerelease":false,"published_at":"2026-10-01T00:00:00Z",
               "assets":[{"name":"wine-devel-1.7-osx64.tar.xz","size":1,"browser_download_url":"https://x/7","digest":null}]},
              {"tag_name":"1.8","draft":false,"prerelease":false,"published_at":"2026-11-01T00:00:00Z",
               "assets":[{"name":"wine-devel-1.8-osx64.tar.xz","size":1,"browser_download_url":"https://x/8","digest":"sha256:ABCD"}]}
            ]
            """
        let release = try #require(try EngineCatalog.latestGitHubRelease(in: Data(json.utf8), assetPrefix: "wine-devel-", assetSuffix: "-osx64.tar.xz"))
        #expect(release.version == "1.8")
        #expect(release.sha256 == "abcd")
    }

    @Test func everyEntryHasAWineRoot() {
        for entry in EngineCatalog.entries { #expect(!entry.wineRootInArchive.isEmpty, "\(entry.id)") }
        #expect(EngineCatalog.entries.filter(\.isRecommended).count == 1)
    }
}

/// The install pipeline (download, checksum, unpack, register, remove) on a small fake engine archive
/// served from a file URL, so no network is needed. It installs into the app's real Engines folder and
/// removes what it added.
@MainActor
struct EngineInstallerTests {
    static func makeArchive(appName: String) throws -> (archive: URL, sha256: String) {
        let work = FileManager.default.temporaryDirectory.appending(path: "MythicTests-\(UUID().uuidString)")
        let root = work.appending(path: "\(appName)/Contents/Resources/wine")
        try WineEngineTests.makeFakeWine(at: root, version: "11.99")
        let archive = work.appending(path: "engine.tar.xz")
        let tar: Process = .init()
        tar.executableURL = URL(filePath: "/usr/bin/tar")
        tar.arguments = ["-cJf", archive.path, "-C", work.path, appName]
        try tar.run(); tar.waitUntilExit()
        return (archive, try EngineInstaller.sha256(of: archive))
    }

    static let fakeEntry = EngineCatalog.Entry(id: "mythictests-fake", name: "Fake Wine", summary: "",
                                               source: .gitHubRelease(repository: "x/y", assetPrefix: "", assetSuffix: ""),
                                               wineRootInArchive: "Fake Wine.app/Contents/Resources/wine", isRecommended: false)

    @Test func installsVerifiesAndRemoves() async throws {
        let defaults = try WineEngineTests.defaults()
        let (archive, sha256) = try Self.makeArchive(appName: "Fake Wine.app")
        let release = EngineCatalog.Release(version: "11.99", downloadURL: archive, size: nil, sha256: sha256, published: nil)

        let engine = try await EngineInstaller.install(Self.fakeEntry, release: release, in: defaults)
        let managed = try #require(engine.managedDirectory)
        #expect(engine.isAvailable)
        #expect(engine.versionString() == "wine-11.99")
        #expect(engine.name == "Fake Wine (11.99)")
        #expect(WineEngine.isSameFolder(managed.deletingLastPathComponent(), EngineInstaller.enginesDirectory))

        try WineEngine.remove(id: engine.id, in: defaults)
        #expect(!FileManager.default.fileExists(atPath: managed.path))      // managed: files deleted
    }

    @Test func rejectsATamperedDownload() async throws {
        let suite = "MythicTests.\(UUID().uuidString)"
        let (archive, _) = try Self.makeArchive(appName: "Fake Wine.app")
        let release = EngineCatalog.Release(version: "11.98", downloadURL: archive, size: nil,
                                            sha256: String(repeating: "0", count: 64), published: nil)
        await #expect(throws: EngineInstaller.ChecksumMismatchError.self) {
            try await EngineInstaller.install(Self.fakeEntry, release: release, in: UserDefaults(suiteName: suite)!)
        }
        #expect(WineEngine.added(in: try #require(UserDefaults(suiteName: suite))).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: EngineInstaller.enginesDirectory.appending(path: "mythictests-fake-11.98").path))
    }

    @Test func findsWineWhenTheLayoutMoved() async throws {
        let defaults = try WineEngineTests.defaults()
        // the archive's top folder isn't the one the entry expects
        let (archive, sha256) = try Self.makeArchive(appName: "Renamed Wine.app")
        let release = EngineCatalog.Release(version: "11.97", downloadURL: archive, size: nil, sha256: sha256, published: nil)
        let engine = try await EngineInstaller.install(Self.fakeEntry, release: release, in: defaults)
        #expect(engine.isAvailable)
        try WineEngine.remove(id: engine.id, in: defaults)
    }

    @Test func addedEnginesAreNeverDeleted() throws {
        let defaults = try WineEngineTests.defaults()
        let root = try WineEngineTests.makeFakeWine(at: WineEngineTests.tempDirectory())
        let engine = try WineEngine.add(from: root, in: defaults)
        try WineEngine.remove(id: engine.id, in: defaults)
        #expect(FileManager.default.fileExists(atPath: root.path))
    }
}

/// Importing D3DMetal with real D3DMetal 4.0b3 files and real ntdll.dll builds, through disk images laid out
/// like Apple's GPTK download (outer .dmg -> "Evaluation environment ….dmg" -> redist/lib). Opt-in, since
/// D3DMetal can't be redistributed:
///   TEST_RUNNER_MYTHIC_D3DMETAL_LIB=<a lib folder containing external/D3DMetal.framework and wine/>
///   TEST_RUNNER_MYTHIC_OLD_NTDLL=<a Wine 7.7 ntdll.dll>  TEST_RUNNER_MYTHIC_NEW_NTDLL=<a Wine 9+ ntdll.dll>
private let gptkConfigured = ProcessInfo.processInfo.environment["MYTHIC_D3DMETAL_LIB"] != nil

@Suite(.serialized, .enabled(if: gptkConfigured, "set MYTHIC_D3DMETAL_LIB to run"))
struct GPTKImportTests {
    static var environment: [String: String] { ProcessInfo.processInfo.environment }

    /// A minimal engine: a runnable fake `bin/wine` and a real ntdll.dll, which is all the check reads.
    static func makeEngine(ntdll: URL) throws -> WineEngine {
        let root = try WineEngineTests.makeFakeWine(at: WineEngineTests.tempDirectory().appending(path: "wine"))
        let windows = root.appending(path: "lib/wine/x86_64-windows")
        try FileManager.default.createDirectory(at: windows, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: ntdll, to: windows.appending(path: "ntdll.dll"))
        return WineEngine(id: UUID().uuidString, name: "Test engine", wineRoot: root)
    }

    static func run(_ tool: String, _ arguments: [String]) throws {
        let process: Process = .init()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        try process.run(); process.waitUntilExit()
        try #require(process.terminationStatus == 0, "\(tool) \(arguments)")
    }

    /// Builds GPTK's nesting from the D3DMetal files: just D3DMetal's own pieces, as Apple ships them.
    static func makeGPTKImage() throws -> URL {
        let source = URL(filePath: try #require(environment["MYTHIC_D3DMETAL_LIB"]))
        let work = try WineEngineTests.tempDirectory()
        let lib = work.appending(path: "eval/redist/lib")
        for path in ["external", "wine/x86_64-unix", "wine/x86_64-windows"] {
            try FileManager.default.createDirectory(at: lib.appending(path: path), withIntermediateDirectories: true)
        }
        try run("/usr/bin/ditto", [source.appending(path: "external").path, lib.appending(path: "external").path])
        for dll in ["d3d10", "d3d11", "d3d12", "d3d12core", "dxgi"] {
            for (folder, ext) in [("x86_64-windows", "dll"), ("x86_64-unix", "so")] {
                let file = source.appending(path: "wine/\(folder)/\(dll).\(ext)")
                if FileManager.default.fileExists(atPath: file.path) {
                    try run("/usr/bin/ditto", [file.path, lib.appending(path: "wine/\(folder)/\(dll).\(ext)").path])
                }
            }
        }
        let outer = work.appending(path: "outer")
        try FileManager.default.createDirectory(at: outer, withIntermediateDirectories: true)
        try run("/usr/bin/hdiutil", ["create", "-quiet", "-fs", "HFS+", "-srcfolder", work.appending(path: "eval").path,
                                     outer.appending(path: "Evaluation environment for Windows games 9.9.dmg").path])
        let image = work.appending(path: "Game_Porting_Toolkit_9.9.dmg")
        try run("/usr/bin/hdiutil", ["create", "-quiet", "-fs", "HFS+", "-srcfolder", outer.path, image.path])
        return image
    }

    @Test func refusesAWine77EngineAndImportsIntoWine9() async throws {
        let image = try Self.makeGPTKImage()
        let old = try Self.makeEngine(ntdll: URL(filePath: try #require(Self.environment["MYTHIC_OLD_NTDLL"])))
        let new = try Self.makeEngine(ntdll: URL(filePath: try #require(Self.environment["MYTHIC_NEW_NTDLL"])))
        #expect(!GPTKImport.hasUnixCallDispatcher(engine: old))
        #expect(GPTKImport.hasUnixCallDispatcher(engine: new))

        await #expect(throws: GPTKImport.IncompatibleEngineError.self) {
            try await GPTKImport.importD3DMetal(from: image, into: old)
        }
        #expect(!old.hasD3DMetal)

        let version = try await GPTKImport.importD3DMetal(from: image, into: new)
        #expect(version.hasPrefix("4."))
        #expect(new.hasD3DMetal)
        #expect(FileManager.default.fileExists(atPath: new.libDirectory.appending(path: "wine/x86_64-windows/d3d12.dll").path))
    }

    @Test func rejectsSomethingThatIsntGPTK() async throws {
        let folder = try WineEngineTests.tempDirectory()
        let engine = try Self.makeEngine(ntdll: URL(filePath: try #require(Self.environment["MYTHIC_NEW_NTDLL"])))
        await #expect(throws: GPTKImport.NotGPTKError.self) {
            try await GPTKImport.importD3DMetal(from: folder, into: engine)
        }
    }
}

/// The real recommended engine archive through the whole install, verified against the SHA-256 GitHub
/// publishes. Opt-in (437 MB): TEST_RUNNER_MYTHIC_WINECX_ARCHIVE=<Libraries.tar.gz of winecx-gptk runtime-v4.8.1>
private let realArchive = ProcessInfo.processInfo.environment["MYTHIC_WINECX_ARCHIVE"]

@Suite(.enabled(if: realArchive != nil, "set MYTHIC_WINECX_ARCHIVE to run"))
@MainActor
struct RealEngineInstallTests {
    @Test(.timeLimit(.minutes(10)))
    func installsTheRecommendedEngine() async throws {
        let defaults = try WineEngineTests.defaults()
        let entry = try #require(EngineCatalog.entries.first { $0.id == "winecx-gptk" })
        let published = try #require(try EngineCatalogTests.resolve("winecx-gptk", fixture: "dappermint_winecx-gptk-releases.json"))
        // same version and checksum, served from the local copy
        let release = EngineCatalog.Release(version: published.version, downloadURL: URL(filePath: try #require(realArchive)),
                                            size: published.size, sha256: published.sha256, published: published.published)

        let engine = try await EngineInstaller.install(entry, release: release, in: defaults)
        defer { try? WineEngine.remove(id: engine.id, in: defaults) }

        #expect(engine.isAvailable)
        #expect(engine.versionString()?.hasPrefix("wine-11.") == true, "\(engine.versionString() ?? "nil")")
        #expect(engine.wineExecutableURL?.lastPathComponent == "wine64")
        #expect(GPTKImport.hasUnixCallDispatcher(engine: engine))   // D3DMetal 4 can go in
        #expect(!engine.hasD3DMetal)                                  // but isn't bundled
    }
}
