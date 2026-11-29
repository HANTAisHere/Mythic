//
//  DisconnectedDriveTests.swift
//  MythicTests
//

import Foundation
import Testing
@testable import Mythic

/// Upstream #298: a game on an ejected drive should read as "drive disconnected", not break.
@MainActor
struct DisconnectedDriveTests {
    @Test func missingVolumeIsDisconnected() {
        let location = URL(filePath: "/Volumes/MythicTestsNoSuchDrive/Games/Game.exe")
        #expect(Game.disconnectedDriveName(for: location) == "MythicTestsNoSuchDrive")
    }

    @Test func bootVolumeLinkIsNotDisconnected() {
        // /Volumes/Macintosh HD is a symlink to / on every Mac
        #expect(Game.disconnectedDriveName(for: URL(filePath: "/Volumes/Macintosh HD/Applications")) == nil)
    }

    @Test func ordinaryPathIsNotDisconnected() {
        #expect(Game.disconnectedDriveName(for: FileManager.default.temporaryDirectory) == nil)
    }

    nonisolated static var mountedExternalVolumes: [URL] {
        ((try? FileManager.default.contentsOfDirectory(
            at: URL(filePath: "/Volumes"),
            includingPropertiesForKeys: [.volumeIsRootFileSystemKey]
        )) ?? []).filter {
            (try? $0.resourceValues(forKeys: [.volumeIsRootFileSystemKey]))?.volumeIsRootFileSystem == false
        }
    }

    // skipped where nothing is mounted under /Volumes besides the boot disk (CI runners)
    @Test(.enabled(if: !mountedExternalVolumes.isEmpty, "no external volume mounted"))
    func mountedExternalVolumeIsNotDisconnected() {
        for volume in Self.mountedExternalVolumes {
            #expect(Game.disconnectedDriveName(for: volume.appending(path: "Games/Game.exe")) == nil, "\(volume.path)")
        }
    }

    @Test func launchingFromADisconnectedDriveThrowsAClearError() async throws {
        let game = LocalGame(title: "Ejected",
                             installationState: .installed(location: URL(filePath: "/Volumes/MythicTestsNoSuchDrive/Ejected.app"),
                                                           platform: .macOS),
                             containerURL: nil)
        await #expect(throws: Game.DriveDisconnectedError.self) {
            try await game.launch()
        }
        #expect(game.lastLaunched == nil)
    }
}
