//
//  GPTKImport.swift
//  Mythic
//

// Copyright © 2023-2026 zenfty

import Foundation
import OSLog

/// Copies D3DMetal from Apple's Game Porting Toolkit into an engine. Apple's licence doesn't allow
/// redistributing D3DMetal, so the user downloads GPTK and Mythic imports it, the same as other launchers.
enum GPTKImport {
    private static let log: Logger = .custom(category: "GPTKImport")

    struct IncompatibleEngineError: LocalizedError {
        let d3dMetalVersion: String
        let engineName: String
        var errorDescription: String? {
            String(localized: "D3DMetal \(d3dMetalVersion) can't run on \(engineName).")
        }
        var recoverySuggestion: String? {
            String(localized: "It needs a newer Wine (9 or later). Install the CrossOver-based Wine 11 engine and import it there.")
        }
    }

    struct NotGPTKError: LocalizedError {
        var errorDescription: String? { String(localized: "That isn't Apple's Game Porting Toolkit (no D3DMetal found).") }
        var recoverySuggestion: String? {
            String(localized: "Choose the Game Porting Toolkit .dmg from developer.apple.com, or its redist folder.")
        }
    }

    /// Imports D3DMetal into `engine` and returns its version (e.g. "4.0b3").
    /// - Parameter source: the GPTK .dmg, the "Evaluation environment" .dmg inside it, or a `redist` / `redist/lib` folder.
    @discardableResult
    static func importD3DMetal(from source: URL, into engine: WineEngine) async throws -> String {
        var mounts: [URL] = []
        defer { for mount in mounts.reversed() { detach(mount) } }

        guard let lib = try await findRedistLib(in: source, mounts: &mounts) else { throw NotGPTKError() }
        let version = d3dMetalVersion(inLib: lib) ?? "unknown"

        // D3DMetal 3+ calls into Wine through ntdll's __wine_unix_call_dispatcher, which Wine 7.7 doesn't
        // have: there it fails with "d3d11.dll failed to initialize" and every D3D game breaks.
        if requiresUnixCallDispatcher(lib: lib), !hasUnixCallDispatcher(engine: engine) {
            throw IncompatibleEngineError(d3dMetalVersion: version, engineName: engine.name)
        }

        let process: Process = .init()
        process.executableURL = URL(filePath: "/usr/bin/ditto")
        process.arguments = [lib.path(percentEncoded: false), engine.libDirectory.path(percentEncoded: false)]
        let result = try await process.runWrappedAsync()
        guard process.terminationStatus == 0 else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: result.standardError ?? "ditto failed"])
        }
        log.notice("Imported D3DMetal \(version, privacy: .public) into \(engine.name, privacy: .public)")
        return version
    }

    // MARK: - Finding D3DMetal

    /// `…/redist/lib`, mounting disk images (read-only) as needed; mounted points are appended to `mounts`.
    static func findRedistLib(in source: URL, mounts: inout [URL]) async throws -> URL? {
        if source.pathExtension.lowercased() == "dmg" {
            let mount = try await attach(source)
            mounts.append(mount)
            return try await findRedistLib(in: mount, mounts: &mounts)
        }
        for candidate in [source, source.appending(path: "lib"), source.appending(path: "redist/lib")] where isRedistLib(candidate) {
            return candidate
        }
        // the outer GPTK image holds the evaluation environment as another image
        let items = (try? FileManager.default.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)) ?? []
        if let inner = items.first(where: { $0.pathExtension.lowercased() == "dmg" && $0.lastPathComponent.localizedCaseInsensitiveContains("evaluation") }) {
            return try await findRedistLib(in: inner, mounts: &mounts)
        }
        return nil
    }

    static func isRedistLib(_ url: URL) -> Bool {
        let fileManager: FileManager = .default
        return fileManager.fileExists(atPath: url.appending(path: "external/D3DMetal.framework").path(percentEncoded: false))
            && fileManager.fileExists(atPath: url.appending(path: "wine").path(percentEncoded: false))
    }

    static func d3dMetalVersion(inLib lib: URL) -> String? {
        let framework = lib.appending(path: "external/D3DMetal.framework")
        let plist = ["Versions/A/Resources/Info.plist", "Resources/Info.plist"]
            .map { framework.appending(path: $0) }
            .first { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }
        return plist.flatMap { NSDictionary(contentsOf: $0)?["CFBundleShortVersionString"] as? String }
    }

    // MARK: - Compatibility

    static func requiresUnixCallDispatcher(lib: URL) -> Bool {
        fileContains(lib.appending(path: "wine/x86_64-windows/d3d11.dll"), "__wine_unix_call_dispatcher")
    }

    static func hasUnixCallDispatcher(engine: WineEngine) -> Bool {
        fileContains(engine.libDirectory.appending(path: "wine/x86_64-windows/ntdll.dll"), "__wine_unix_call_dispatcher")
    }

    private static func fileContains(_ url: URL, _ needle: String) -> Bool {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return false }
        return data.range(of: Data(needle.utf8)) != nil
    }

    // MARK: - Disk images

    private static func attach(_ image: URL) async throws -> URL {
        let mount = FileManager.default.temporaryDirectory.appending(path: "MythicGPTK-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        let process: Process = .init()
        process.executableURL = URL(filePath: "/usr/bin/hdiutil")
        process.arguments = ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint",
                             mount.path(percentEncoded: false), image.path(percentEncoded: false)]
        let result = try await process.runWrappedAsync()
        guard process.terminationStatus == 0 else {
            // hdiutil leads with a deprecation notice; the reason is on the lines after it
            let reason = (result.standardError ?? "").split(whereSeparator: \.isNewline)
                .filter { !$0.contains("WARNING:") }.joined(separator: " ")
            throw CocoaError(.fileReadUnknown, userInfo: [
                NSLocalizedDescriptionKey: String(localized: "Couldn't open \(image.lastPathComponent).") + (reason.isEmpty ? "" : " \(reason)")
            ])
        }
        return mount
    }

    /// Detaching can fail with "Resource busy" while macOS still has the fresh mount open (Spotlight),
    /// so retry, and force it as a last resort: a leftover mount makes the next import of the same image fail.
    private static func detach(_ mount: URL) {
        for attempt in 0..<4 {
            let process: Process = .init()
            process.executableURL = URL(filePath: "/usr/bin/hdiutil")
            process.arguments = ["detach", "-quiet"] + (attempt == 3 ? ["-force"] : []) + [mount.path(percentEncoded: false)]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            // terminationStatus raises unless the process ran and exited, so run and wait explicitly
            // (the synchronous runWrapped returns when output closes, which can be before exit)
            guard (try? process.run()) != nil else { continue }
            process.waitUntilExit()
            if process.terminationStatus == 0 { break }
            Thread.sleep(forTimeInterval: 0.5)
        }
        try? FileManager.default.removeItem(at: mount)
    }
}
