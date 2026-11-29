//
//  EngineInstaller.swift
//  Mythic
//

// Copyright © 2023-2026 zenfty

import Foundation
import CryptoKit
import OSLog

/// Downloads, verifies and unpacks catalog engines into `<app home>/Engines/<entry>-<version>/`, then
/// registers them as managed `WineEngine`s.
enum EngineInstaller {
    private static let log: Logger = .custom(category: "EngineInstaller")

    static var enginesDirectory: URL { Bundle.appHome!.appending(path: "Engines", directoryHint: .isDirectory) }

    enum Stage: Equatable, Sendable {
        case downloading(fraction: Double)
        case verifying
        case unpacking
        case registering
    }

    struct ChecksumMismatchError: LocalizedError {
        let expected: String
        let actual: String
        var errorDescription: String? { String(localized: "The download is damaged or was tampered with (its checksum doesn't match).") }
        var failureReason: String? { "expected \(expected), got \(actual)" }
    }

    struct WineNotFoundInArchiveError: LocalizedError {
        var errorDescription: String? { String(localized: "The downloaded archive doesn't contain a Wine build Mythic recognises.") }
    }

    /// Installs `release` of `entry` and returns the registered engine.
    static func install(_ entry: EngineCatalog.Entry,
                        release: EngineCatalog.Release,
                        in defaults: UserDefaults = .standard,
                        onStage: (@Sendable (Stage) -> Void)? = nil) async throws -> WineEngine {
        let fileManager: FileManager = .default
        try fileManager.createDirectory(at: enginesDirectory, withIntermediateDirectories: true)

        onStage?(.downloading(fraction: 0))
        let archive = try await download(release.downloadURL) { onStage?(.downloading(fraction: $0)) }
        defer { try? fileManager.removeItem(at: archive) }

        if let expected = release.sha256 {
            onStage?(.verifying)
            let actual = try sha256(of: archive)
            guard actual == expected else { throw ChecksumMismatchError(expected: expected, actual: actual) }
        } else {
            log.notice("No published checksum for \(entry.id, privacy: .public) \(release.version, privacy: .public); not verified.")
        }

        onStage?(.unpacking)
        let safeVersion = release.version.map { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" ? $0 : "_" }
        let destination = enginesDirectory.appending(path: "\(entry.id)-\(String(safeVersion))", directoryHint: .isDirectory)
        // unpack beside the destination, then move into place, so a failed unpack never leaves a half engine
        let staging = enginesDirectory.appending(path: ".unpacking-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: staging) }
        try await unpack(archive, into: staging)

        let stagedRoot = staging.appending(path: entry.wineRootInArchive)
        guard let relativeRoot = locateWineRoot(preferred: stagedRoot, in: staging)?.path(percentEncoded: false)
            .replacingOccurrences(of: staging.path(percentEncoded: false), with: "") else {
            throw WineNotFoundInArchiveError()
        }

        if fileManager.fileExists(atPath: destination.path(percentEncoded: false)) {
            // reinstalling the same version: drop the old copy (and its registration) first
            if let existing = WineEngine.added(in: defaults).first(where: { $0.managedDirectory.map { WineEngine.isSameFolder($0, destination) } ?? false }) {
                try WineEngine.remove(id: existing.id, in: defaults)
            }
            try? fileManager.removeItem(at: destination)
        }
        try fileManager.moveItem(at: staging, to: destination)

        onStage?(.registering)
        let root = destination.appending(path: relativeRoot.trimmingCharacters(in: ["/"]), directoryHint: .isDirectory)
        return try WineEngine.add(from: root, name: "\(entry.name) (\(release.version))",
                                  managedDirectory: destination, in: defaults)
    }

    // MARK: - Steps

    private static func locateWineRoot(preferred: URL, in staging: URL) -> URL? {
        if let root = WineEngine.locateWineRoot(in: preferred) { return root }
        // layouts change between releases; look one level down for anything Wine-shaped
        let items = (try? FileManager.default.contentsOfDirectory(at: staging, includingPropertiesForKeys: nil)) ?? []
        return items.lazy.compactMap { WineEngine.locateWineRoot(in: $0) }.first
    }

    /// Downloads to a temporary file Mythic owns (URLSession deletes its own copy when the call returns).
    static func download(_ url: URL, onProgress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let observer = DownloadProgressObserver(onProgress: onProgress)
        let (temporary, response) = try await URLSession.shared.download(from: url, delegate: observer)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            try? FileManager.default.removeItem(at: temporary)
            throw URLError(.badServerResponse)
        }
        let kept = FileManager.default.temporaryDirectory.appending(path: "MythicEngine-\(UUID().uuidString)-\(url.lastPathComponent)")
        try FileManager.default.moveItem(at: temporary, to: kept)
        onProgress(1)
        return kept
    }

    /// Lowercase hex SHA-256, read in chunks so a 400 MB archive isn't loaded at once.
    static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// bsdtar detects gzip/xz itself and refuses absolute paths and `..` by default.
    static func unpack(_ archive: URL, into directory: URL) async throws {
        let process: Process = .init()
        process.executableURL = URL(filePath: "/usr/bin/tar")
        process.arguments = ["-xf", archive.path(percentEncoded: false), "-C", directory.path(percentEncoded: false)]
        let result = try await process.runWrappedAsync()
        guard process.terminationStatus == 0 else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: result.standardError ?? "tar failed"])
        }
    }

    private final class DownloadProgressObserver: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        let onProgress: @Sendable (Double) -> Void
        private var observation: NSKeyValueObservation?

        init(onProgress: @escaping @Sendable (Double) -> Void) { self.onProgress = onProgress }

        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
            observation = task.progress.observe(\.fractionCompleted) { [onProgress] progress, _ in
                onProgress(progress.fractionCompleted)
            }
        }
    }
}
