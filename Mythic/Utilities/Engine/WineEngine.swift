//
//  WineEngine.swift
//  Mythic
//

// Copyright © 2023-2026 zenfty

import Foundation
import OSLog

/// A Wine build that containers can run on.
///
/// The managed Mythic Engine (`Engine`) is always available as `WineEngine.builtIn`. Other engines are
/// Wine builds that already exist on disk -- a folder, a `Wine Stable.app`, CrossOver -- and are only
/// referenced, never copied or deleted. Each container picks one through `Container.Settings.engineID`.
struct WineEngine: Codable, Hashable, Identifiable, Sendable {
    static let builtInID = "mythic"
    private static let log: Logger = .custom(category: "WineEngine")

    let id: String
    var name: String
    /// The folder holding Wine's `bin/` and `lib/`.
    var wineRoot: URL
    /// Set for engines installed from the catalog: the folder Mythic unpacked them into, which it owns
    /// and deletes on removal. `nil` for engines the user added from elsewhere (never deleted).
    var managedDirectory: URL?

    var isBuiltIn: Bool { id == Self.builtInID }
    var binDirectory: URL { wineRoot.appending(path: "bin", directoryHint: .isDirectory) }
    var libDirectory: URL { wineRoot.appending(path: "lib", directoryHint: .isDirectory) }
    var wineserverURL: URL { binDirectory.appending(path: "wineserver") }

    /// Wine 9 and later ship a single `wine` (WoW64); older builds have `wine64` for 64-bit programs.
    var wineExecutableURL: URL? {
        ["wine64", "wine"]
            .map { binDirectory.appending(path: $0) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    var isAvailable: Bool { wineExecutableURL != nil }

    /// D3DMetal installed into this engine's own libraries (Game Porting Toolkit layout).
    var hasD3DMetal: Bool {
        FileManager.default.fileExists(atPath: libDirectory.appending(path: "external/D3DMetal.framework").path)
    }

    /// `wine --version`, e.g. "wine-7.7" or "wine-10.0 (Staging)". `nil` if it can't be run.
    func versionString() -> String? {
        guard let wineExecutableURL else { return nil }
        let process: Process = .init()
        process.executableURL = wineExecutableURL
        process.arguments = ["--version"]
        guard let output = try? process.runWrapped().standardOutput else { return nil }
        return output.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }

    /// The major Wine version, from `wine --version`.
    func majorVersion() -> Int? {
        guard let version = versionString(),
              let match = version.firstMatch(of: /wine-(\d+)/) else { return nil }
        return Int(match.1)
    }

    struct UnavailableError: LocalizedError {
        let engineName: String
        var errorDescription: String? {
            String(localized: "The engine \"\(engineName)\" can't be found.")
        }
        var recoverySuggestion: String? {
            String(localized: "Reconnect the drive it's on, or choose another engine in the container's settings.")
        }
    }

    struct NotAWineBuildError: LocalizedError {
        var errorDescription: String? {
            String(localized: "That doesn't look like a Wine build.")
        }
        var recoverySuggestion: String? {
            String(localized: "Choose a folder containing bin/wine (or bin/wine64), or an app such as Wine Stable.app or CrossOver.")
        }
    }
}

// MARK: - Registry
extension WineEngine {
    static let addedEnginesKey = "addedEngines"

    static var builtIn: WineEngine {
        .init(id: builtInID, name: String(localized: "Mythic Engine"), wineRoot: Engine.directory.appending(path: "wine"))
    }

    /// Engines the user added, in the order they were added.
    static func added(in defaults: UserDefaults = .standard) -> [WineEngine] {
        (try? defaults.decodeAndGet([WineEngine].self, forKey: addedEnginesKey)) ?? []
    }

    static func all(in defaults: UserDefaults = .standard) -> [WineEngine] {
        [builtIn] + added(in: defaults)
    }

    /// The engine with this id. A missing or unknown id (an engine that was removed) means the Mythic Engine,
    /// so containers created before engines were selectable keep working unchanged.
    static func resolve(id: String?, in defaults: UserDefaults = .standard) -> WineEngine {
        guard let id, id != builtInID else { return builtIn }
        if let engine = added(in: defaults).first(where: { $0.id == id }) { return engine }
        log.warning("Engine \(id, privacy: .public) is no longer registered; using the Mythic Engine.")
        return builtIn
    }

    /// Finds Wine's root folder in something the user picked: the root itself, its `bin` folder,
    /// a Mythic-style engine folder, `Wine Stable.app` / `Wine Devel.app` (Gcenx builds), or CrossOver.app.
    static func locateWineRoot(in url: URL) -> URL? {
        let url = url.standardizedFileURL
        let candidates = [
            url,
            url.deletingLastPathComponent(), // picked bin/
            url.appending(path: "wine"), // Mythic Engine layout
            url.appending(path: "Contents/Resources/wine"), // Wine Stable.app, Wine Devel.app
            url.appending(path: "Contents/SharedSupport/CrossOver") // CrossOver.app
        ]
        return candidates.first { WineEngine(id: "", name: "", wineRoot: $0).isAvailable }
    }

    /// Registers an existing Wine build. Adding the same folder twice returns the existing entry.
    @discardableResult
    static func add(from url: URL, name: String? = nil, managedDirectory: URL? = nil,
                    in defaults: UserDefaults = .standard) throws -> WineEngine {
        guard let root = locateWineRoot(in: url) else { throw NotAWineBuildError() }

        var engines = added(in: defaults)
        if let existing = engines.first(where: { isSameFolder($0.wineRoot, root) }) {
            return existing
        }
        if isSameFolder(root, builtIn.wineRoot) { return builtIn }

        var engine = WineEngine(id: UUID().uuidString, name: "", wineRoot: root, managedDirectory: managedDirectory)
        engine.name = name ?? defaultName(for: url, engine: engine)
        engines.append(engine)
        try defaults.encodeAndSet(engines, forKey: addedEnginesKey)
        log.info("Added engine \(engine.name, privacy: .public) at \(root.path, privacy: .public)")
        return engine
    }

    /// Forgets an added engine; containers using it fall back to the Mythic Engine. A catalog-installed
    /// engine's folder is deleted too; anything the user added from elsewhere is left alone.
    static func remove(id: String, in defaults: UserDefaults = .standard) throws {
        let all = added(in: defaults)
        try defaults.encodeAndSet(all.filter { $0.id != id }, forKey: addedEnginesKey)
        if let managed = all.first(where: { $0.id == id })?.managedDirectory,
           isSameFolder(managed.deletingLastPathComponent(), EngineInstaller.enginesDirectory) {
            try? FileManager.default.removeItem(at: managed)
        }
    }

    static func rename(id: String, to name: String, in defaults: UserDefaults = .standard) throws {
        var engines = added(in: defaults)
        guard let index = engines.firstIndex(where: { $0.id == id }) else { return }
        engines[index].name = name
        try defaults.encodeAndSet(engines, forKey: addedEnginesKey)
    }

    /// Folder URLs may or may not carry a trailing slash, which URL equality counts.
    static func isSameFolder(_ lhs: URL, _ rhs: URL) -> Bool {
        lhs.standardizedFileURL.path(percentEncoded: false).trimmingSuffix("/")
            == rhs.standardizedFileURL.path(percentEncoded: false).trimmingSuffix("/")
    }

    /// "Wine Stable 10.0", "CrossOver (wine-9.0)" or the folder name with its version.
    private static func defaultName(for pickedURL: URL, engine: WineEngine) -> String {
        let base = pickedURL.pathExtension == "app"
            ? pickedURL.deletingPathExtension().lastPathComponent
            : pickedURL.lastPathComponent
        guard let version = engine.versionString() else { return base }
        return "\(base) (\(version))"
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
    func trimmingSuffix(_ suffix: String) -> String { hasSuffix(suffix) ? String(dropLast(suffix.count)) : self }
}
