//
//  GameLaunchLog.swift
//  Mythic
//

// Copyright © 2023-2026 zenfty

import Foundation
import OSLog

/// The output of one game launch, written to `<app home>/Logs/Games/<game>/<date>.log`.
/// The last ``keep`` launches per game are kept.
final class GameLaunchLog: Sendable {
    static let keep = 10
    private static let log: Logger = .custom(category: "GameLaunchLog")

    let url: URL
    let handle: FileHandle

    static var rootDirectory: URL { Bundle.appHome!.appending(path: "Logs/Games", directoryHint: .isDirectory) }

    static func directory(forGameID id: String) -> URL {
        // game ids are app names, Steam app ids or UUIDs; keep them filesystem-safe anyway
        let safe = id.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "_" }
        return rootDirectory.appending(path: String(safe), directoryHint: .isDirectory)
    }

    /// Logs for a game, newest first.
    static func logs(forGameID id: String) -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory(forGameID: id),
                                                                  includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "log" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    private init(url: URL, handle: FileHandle) {
        self.url = url
        self.handle = handle
    }

    /// Starts a log, writing a header that says what was launched and how.
    static func begin(gameID: String, title: String, executable: URL, arguments: [String],
                      containerURL: URL?, environment: [String: String], now: Date = .now) throws -> GameLaunchLog {
        let directory = directory(forGameID: gameID)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let stamp = now.formatted(.iso8601.year().month().day().dateSeparator(.dash).time(includingFractionalSeconds: false)
            .timeSeparator(.omitted)).replacingOccurrences(of: "T", with: "_")
        var url = directory.appending(path: "\(stamp).log")
        var suffix = 2
        while FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
            url = directory.appending(path: "\(stamp)-\(suffix).log"); suffix += 1
        }
        FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        let launchLog = GameLaunchLog(url: url, handle: handle)

        let engine = containerURL.map { Wine.engine(forContainerAt: $0) }
        launchLog.append("""
            Mythic launch log
            Game:        \(title) (\(gameID))
            Started:     \(now.formatted(.iso8601))
            Program:     \(executable.path(percentEncoded: false))
            Arguments:   \(arguments.joined(separator: " "))
            Container:   \(containerURL?.path(percentEncoded: false) ?? "none")
            Engine:      \(engine.map { "\($0.name) (\($0.versionString() ?? "unknown version"))" } ?? "none")
            Environment: \(environment.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " "))
            ----

            """)

        prune(directory: directory)
        return launchLog
    }

    func append(_ text: String) {
        guard let data = text.data(using: .utf8) else { return }
        try? handle.write(contentsOf: data)
    }

    func finish(exitCode: Int32, duration: TimeInterval) {
        append("\n----\nExited with code \(exitCode) after \(duration.formatted(.number.precision(.fractionLength(1)))) s\n")
        try? handle.close()
    }

    var contents: String {
        (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    private static func prune(directory: URL) {
        let logs = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for old in logs.filter({ $0.pathExtension == "log" }).sorted(by: { $0.lastPathComponent > $1.lastPathComponent })
            .dropFirst(keep) {
            try? FileManager.default.removeItem(at: old)
        }
    }

    /// Wine's `fixme:` lines are mostly noise and can run to megabytes; keep them out unless the user set WINEDEBUG.
    static func quietWineDebug(_ environment: [String: String]) -> [String: String] {
        var environment = environment
        if environment["WINEDEBUG"] == nil { environment["WINEDEBUG"] = "fixme-all" }
        return environment
    }
}

/// A Windows game that closed straight away or crashed, explained instead of silently ending.
/// (Upstream #296, #260: "Games won't open when I click Play" -- nothing happened, and nothing said why.)
struct LaunchFailedError: LocalizedError {
    let title: String
    let exitCode: Int32
    let closedImmediately: Bool
    let diagnoses: [WineDiagnosis]
    let logURL: URL?

    /// A launch shorter than this is a failure to start rather than a short session.
    static let immediateExitThreshold: TimeInterval = 15

    /// `nil` when the launch looks fine: a quick clean exit is often a launcher handing off to the game.
    static func evaluate(title: String, exitCode: Int32, duration: TimeInterval, log: String, logURL: URL?) -> LaunchFailedError? {
        let diagnoses = WineDiagnosis.diagnose(log)
        let closedImmediately = duration < immediateExitThreshold
        let crashed = diagnoses.contains { if case .crash = $0.kind { true } else { false } }

        guard (closedImmediately && (exitCode != 0 || !diagnoses.isEmpty)) || (crashed && exitCode != 0) else { return nil }
        return .init(title: title, exitCode: exitCode, closedImmediately: closedImmediately, diagnoses: diagnoses, logURL: logURL)
    }

    var errorDescription: String? {
        let headline = closedImmediately
            ? String(localized: "\"\(title)\" closed right after starting.")
            : String(localized: "\"\(title)\" stopped unexpectedly.")
        guard let first = diagnoses.first else {
            return headline + " " + String(localized: "Wine reported no known cause (exit code \(exitCode)).")
        }
        return headline + " " + first.title
    }

    var recoverySuggestion: String? {
        guard !diagnoses.isEmpty else {
            return String(localized: "The launch log may say more.")
        }
        return diagnoses.prefix(3).map(\.suggestion).joined(separator: "\n")
    }
}
