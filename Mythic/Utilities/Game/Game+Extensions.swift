//
//  Game+Extensions.swift
//  Mythic
//
//  Created by zenfty on 15/11/2025.
//

// Copyright © 2023-2026 zenfty

import Foundation
import UniformTypeIdentifiers

extension Game {
    enum ImageType {
        case vertical
        case horizontal
        case custom(URL)
    }

    /// Enumeration containing the two different game platforms available.
    enum Platform: CustomStringConvertible, CaseIterable, Codable, Hashable, Equatable {
        case macOS
        case windows

        var description: String {
            switch self {
            case .macOS:    "macOS"
            case .windows:  "Windows®"
            }
        }

        var allowedExecutableContentTypes: [UTType] {
            switch self {
            case .macOS:    [.application] // technically a bundle but if you came into the codebase to say that then you're a nerd
            case .windows:  [.exe]
            }
        }
    }

    /// Enumeration containing all available game storefronts.
    enum Storefront: CustomStringConvertible, CaseIterable, Codable, Hashable {
        case epicGames
        case local
        case steam

        var description: String {
            switch self {
            case .epicGames:    String(localized: "Epic Games")
            case .local:        String(localized: "Local")
            case .steam:        String(localized: "Steam")
            }
        }
    }

    enum Compatibility: CustomStringConvertible, CaseIterable {
        case unplayable
        case launchable
        case runnable
        case playable
        case excellent

        var description: String {
            switch self {
            case .unplayable:   String(localized: "The game doesn't launch.")
            case .launchable:   String(localized: "The game launches, but you are unable to play.")
            case .runnable:     String(localized: "The game launches and you are able to play, but some game features are nonfunctional.")
            case .playable:     String(localized: "The game runs well, and is mostly feature-complete.")
            case .excellent:    String(localized: "The game runs well, and is feature-complete.")
            }
        }
    }

    enum InstallationState: CustomStringConvertible, Codable {
        case uninstalled
        case installed(location: URL, platform: Platform)

        var description: String {
            switch self {
            case .uninstalled:  String(localized: "Uninstalled")
            case .installed:    String(localized: "Installed")
            }
        }
    }
}

extension Game.InstallationState: Comparable {
    static func < (lhs: Game.InstallationState, rhs: Game.InstallationState) -> Bool {
        switch (lhs, rhs) {
        case (.uninstalled, .installed):    true
        default:                            false
        }
    }
}

// MARK: - Removable drives
// Upstream #298: a game on an ejected drive is still installed; say the drive is missing instead of failing oddly.
extension Game {
    /// The name of the drive this game is installed on, when that drive isn't connected; otherwise `nil`.
    final var disconnectedDriveName: String? {
        guard case .installed(let location, _) = installationState else { return nil }
        return Self.disconnectedDriveName(for: location)
    }

    /// `/Volumes/<name>/...` paths whose volume isn't mounted. Paths that resolve outside `/Volumes`
    /// (the boot volume's `/Volumes/Macintosh HD -> /` link, ordinary paths) are never "disconnected".
    static func disconnectedDriveName(for location: URL) -> String? {
        let components = location.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        guard components.count > 2, components[0] == "/", components[1] == "Volumes" else { return nil }

        let mountPoint = URL(filePath: "/Volumes").appending(path: components[2], directoryHint: .isDirectory)
        // mounted means the mount point is the root of its own volume, not a leftover folder on the boot disk
        let volume = (try? mountPoint.resourceValues(forKeys: [.volumeURLKey]))?.volume
        if let volume, volume.standardizedFileURL.path == mountPoint.standardizedFileURL.path {
            return nil
        }
        return components[2]
    }

    struct DriveDisconnectedError: LocalizedError {
        let gameTitle: String
        let driveName: String

        var errorDescription: String? {
            String(localized: "\"\(gameTitle)\" is on the drive \"\(driveName)\", which isn't connected.")
        }
        var recoverySuggestion: String? {
            String(localized: "Connect the drive and try again.")
        }
    }
}
