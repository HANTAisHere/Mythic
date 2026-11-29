//
//  InstallerScan.swift
//  Mythic
//

// Copyright © 2023-2026 zenfty

import Foundation

/// Finds what a Windows installer put into a container, so the "Install from .exe" flow can offer the
/// game's executable instead of making the user dig through `drive_c`.
enum InstallerScan {
    /// Every `.exe` under `drive_c`, except Windows itself.
    static func executables(inContainerAt containerURL: URL) -> Set<URL> {
        let driveC = containerURL.appending(path: "drive_c", directoryHint: .isDirectory)
        let fileManager: FileManager = .default
        guard let roots = try? fileManager.contentsOfDirectory(at: driveC, includingPropertiesForKeys: nil) else { return [] }

        var found: Set<URL> = []
        for root in roots where root.lastPathComponent.lowercased() != "windows" {
            guard let enumerator = fileManager.enumerator(at: root,
                                                          includingPropertiesForKeys: [.isRegularFileKey],
                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in enumerator where url.pathExtension.lowercased() == "exe" {
                found.insert(url.standardizedFileURL)
            }
        }
        return found
    }

    /// Executables that are new since `before`, likeliest game first; helpers and redistributables dropped.
    static func newGameExecutables(before: Set<URL>, after: Set<URL>) -> [URL] {
        rank(after.subtracting(before).filter { !isHelper($0) })
    }

    /// Names of things installers drop next to a game that are never the game.
    static func isHelper(_ url: URL) -> Bool {
        let name = url.deletingPathExtension().lastPathComponent.lowercased()
        let helperNames = ["unins", "uninst", "setup", "install", "vc_redist", "vcredist", "dxsetup", "dxwebsetup",
                           "dotnet", "ndp", "crashhandler", "crashreport", "crashpad", "unitycrashhandler",
                           "update", "updater", "patcher", "helper", "launcherhelper", "redist", "prereq",
                           "easyanticheat_setup", "eac_setup", "be_service", "cefprocess", "quicksfv", "dosbox"]
        if helperNames.contains(where: { name.hasPrefix($0) || name.hasSuffix($0) }) { return true }

        let folders = url.deletingLastPathComponent().pathComponents.map { $0.lowercased() }
        let helperFolders = ["redist", "_redist", "redistributables", "_commonredist", "commonredist",
                             "directx", "vcredist", "dotnet", "support", "__installer", "installers"]
        return folders.contains(where: helperFolders.contains)
    }

    /// Larger and shallower first: a game's main executable is usually the biggest one nearest its folder's top.
    static func rank(_ urls: [URL]) -> [URL] {
        func size(_ url: URL) -> Int { (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
        return urls
            .map { (url: $0, size: size($0), depth: $0.pathComponents.count) }
            .sorted { lhs, rhs in
                // more than 4x bigger wins outright; otherwise prefer the shallower file
                if lhs.size > rhs.size * 4 { return true }
                if rhs.size > lhs.size * 4 { return false }
                if lhs.depth != rhs.depth { return lhs.depth < rhs.depth }
                return lhs.size > rhs.size
            }
            .map(\.url)
    }

    /// The game's folder name under Program Files / GOG Games / similar, else the executable's name.
    static func suggestedTitle(for executable: URL, inContainerAt containerURL: URL) -> String {
        let driveC = containerURL.appending(path: "drive_c").standardizedFileURL.pathComponents
        let components = executable.standardizedFileURL.pathComponents
        let relative = Array(components.dropFirst(driveC.count))
        let containers: Set<String> = ["program files", "program files (x86)", "gog games", "games"]
        if let index = relative.firstIndex(where: { containers.contains($0.lowercased()) }), index + 1 < relative.count - 1 {
            return relative[index + 1]
        }
        return executable.deletingPathExtension().lastPathComponent
    }
}

/// A file dropped onto the library (upstream #285) and what to do with it.
enum DroppedFile: Identifiable, Equatable {
    /// An app or a game's own executable: import it as it is.
    case game(URL, platform: Game.Platform)
    /// An installer: run it, then import what it installed.
    case installer(URL)

    var id: URL { url }
    var url: URL {
        switch self {
        case .game(let url, _), .installer(let url): url
        }
    }

    static func classify(_ url: URL) -> DroppedFile? {
        let name = url.deletingPathExtension().lastPathComponent.lowercased()
        switch url.pathExtension.lowercased() {
        case "app":
            return .game(url, platform: .macOS)
        case "msi":
            return .installer(url)
        case "exe":
            if name.hasPrefix("unins") { return nil } // an uninstaller is neither
            let looksLikeInstaller = ["setup", "install", "installer"].contains { name.contains($0) }
            return looksLikeInstaller ? .installer(url) : .game(url, platform: .windows)
        default:
            return nil
        }
    }
}
