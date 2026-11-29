//
//  EngineIntegrationTests.swift
//  MythicTests
//

import Foundation
import Testing
@testable import Mythic

/// Real Wine, real containers: creates one container per engine through `Wine.createContainer` and runs
/// Tools/d3dtest on it the way a game launch does (`assembleEnvironmentVariables` + `transformProcess`).
///
/// Opt-in and slow (a wineboot per engine). Run with:
///   TEST_RUNNER_MYTHIC_ENGINE_ROOTS="<wine root>:<wine root>" TEST_RUNNER_MYTHIC_D3DTEST=<path to d3dtest.exe> \
///   xcodebuild test -only-testing:MythicTests/EngineIntegrationTests ...
/// It registers engines and containers in the app's real defaults for the duration, and removes them after.
private let engineTestsConfigured = ProcessInfo.processInfo.environment["MYTHIC_ENGINE_ROOTS"] != nil

@Suite(.serialized, .enabled(if: engineTestsConfigured, "set MYTHIC_ENGINE_ROOTS to run"))
@MainActor
struct EngineIntegrationTests {
    nonisolated static var environment: [String: String] { ProcessInfo.processInfo.environment }

    nonisolated static var engineRoots: [URL] {
        (environment["MYTHIC_ENGINE_ROOTS"] ?? "").split(separator: ":").map { URL(filePath: String($0)) }
    }

    struct Outcome: CustomStringConvertible {
        let engine: String
        let wineBinary: String
        let version: String
        let result: String
        var description: String { "\(engine) | \(wineBinary) | \(version) | \(result)" }
    }

    @Test(.timeLimit(.minutes(15)))
    func containersRunOnTheirOwnEngine() async throws {
        let d3dtest = try #require(Self.environment["MYTHIC_D3DTEST"].map { URL(filePath: $0) })
        let base = FileManager.default.temporaryDirectory.appending(path: "MythicEngineE2E-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)

        // the Mythic Engine plus every engine given
        var engines: [WineEngine] = [.builtIn]
        var addedIDs: [String] = []
        var containerURLs: [URL] = []
        defer {
            for url in containerURLs { try? Wine.killAll(at: url); try? Wine.deleteContainer(containerURL: url) }
            for id in addedIDs { try? WineEngine.remove(id: id) }
            try? FileManager.default.removeItem(at: base)
        }
        for root in Self.engineRoots {
            let engine = try WineEngine.add(from: root)
            if !engine.isBuiltIn, !addedIDs.contains(engine.id) { addedIDs.append(engine.id) }
            engines.append(engine)
        }

        var outcomes: [Outcome] = []
        for (index, engine) in engines.enumerated() {
            try #require(engine.isAvailable, "\(engine.name) is not available")

            let container = try await Wine.createContainer(
                baseURL: base,
                name: "engine-\(index)",
                settings: .init(engineID: engine.isBuiltIn ? nil : engine.id)
            )
            containerURLs.append(container.url)

            // the container resolves to the engine it was created with
            #expect(Wine.engine(forContainerAt: container.url) == engine)

            // launch exactly like LocalGameManager does
            let process: Process = .init()
            process.arguments = [d3dtest.path]
            process.environment = try Wine.assembleEnvironmentVariables(forContainerAtURL: container.url)
            Wine.transformProcess(process, containerURL: container.url)
            let binary = try #require(process.executableURL)
            // <wine root>/bin/wine[64]
            #expect(WineEngine.isSameFolder(binary.deletingLastPathComponent().deletingLastPathComponent(), engine.wineRoot),
                    "\(engine.name) ran \(binary.path)")

            let output = try await process.runWrapped()
            let stdout: [String] = (output.standardOutput ?? "").components(separatedBy: "\n")
            let stderrTail: String = (output.standardError ?? "").components(separatedBy: "\n").suffix(3).joined(separator: " | ")
            let resultLine: String? = stdout.last(where: { $0.hasPrefix("RESULT") })
            let result: String = resultLine ?? "no RESULT (exit \(process.terminationStatus)): \(stderrTail)"
            let adapter: String = stdout.first(where: { $0.hasPrefix("adapter 0") }) ?? "no adapter"

            outcomes.append(.init(engine: engine.name, wineBinary: binary.lastPathComponent,
                                  version: engine.versionString() ?? "?", result: "\(result) [\(adapter)]"))
        }

        for outcome in outcomes { print("ENGINE-E2E \(outcome)") }
        // the Mythic Engine path must be unaffected by the change
        #expect(outcomes.first?.result.hasPrefix("RESULT d3d11=PASS d3d12=PASS") == true, "\(outcomes.first?.description ?? "")")
    }
}

/// The "Install from .exe" flow with real Wine and an installer that hands off to a child process and exits
/// at once (Tools/fake-installer). Opt-in like the suite above:
///   TEST_RUNNER_MYTHIC_FAKE_INSTALLER=<path to fake-setup.exe> xcodebuild test -only-testing:MythicTests/InstallerIntegrationTests ...
private let installerTestConfigured = ProcessInfo.processInfo.environment["MYTHIC_FAKE_INSTALLER"] != nil

@Suite(.serialized, .enabled(if: installerTestConfigured, "set MYTHIC_FAKE_INSTALLER to run"))
@MainActor
struct InstallerIntegrationTests {
    @Test(.timeLimit(.minutes(10)))
    func waitsForTheRealInstallerAndFindsTheGame() async throws {
        let installer = try #require(ProcessInfo.processInfo.environment["MYTHIC_FAKE_INSTALLER"].map { URL(filePath: $0) })
        let base = FileManager.default.temporaryDirectory.appending(path: "MythicInstallerE2E-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let container = try await Wine.createContainer(baseURL: base, name: "installer")
        defer {
            try? Wine.killAll(at: container.url)
            try? Wine.deleteContainer(containerURL: container.url)
            try? FileManager.default.removeItem(at: base)
        }

        let before = InstallerScan.executables(inContainerAt: container.url)
        let started = Date.now
        try await Wine.runInstaller(at: installer, containerURL: container.url)
        let elapsed = Date.now.timeIntervalSince(started)

        // the child installs after 3 s; returning sooner would mean we only waited for setup.exe
        #expect(elapsed >= 3, "returned after \(elapsed) s")
        let candidates = InstallerScan.newGameExecutables(before: before,
                                                          after: InstallerScan.executables(inContainerAt: container.url))
        #expect(candidates.first?.lastPathComponent == "FakeGame.exe", "\(candidates.map(\.path))")
        #expect(!candidates.contains { $0.lastPathComponent.hasPrefix("unins") })
        let first = try #require(candidates.first)
        #expect(InstallerScan.suggestedTitle(for: first, inContainerAt: container.url) == "Fake Game")
    }
}
