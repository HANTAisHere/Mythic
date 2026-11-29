//
//  WineInterface+Installer.swift
//  Mythic
//

// Copyright © 2023-2026 zenfty

import Foundation

extension Wine {
    /// Runs a Windows installer (`.exe` or `.msi`) in a container. Returns once the installer *and everything
    /// it started* have exited: many installers hand off to a child process and exit immediately (Inno Setup's
    /// `setup.exe` -> `setup.tmp`), so the installer's own process ending says nothing about being done.
    static func runInstaller(at installer: URL,
                             containerURL: URL,
                             onOutput: (@Sendable (String) -> Void)? = nil) async throws {
        guard containerExists(at: containerURL) else { throw Container.DoesNotExistError() }
        try requireAvailable(engine(forContainerAt: containerURL))

        let process: Process = .init()
        process.arguments = installer.pathExtension.lowercased() == "msi"
            ? ["msiexec", "/i", installer.path(percentEncoded: false)]
            : [installer.path(percentEncoded: false)]
        // some installers look for their data files next to themselves via the working directory
        process.currentDirectoryURL = installer.deletingLastPathComponent()
        process.environment = try assembleEnvironmentVariables(forContainerAtURL: containerURL)
        transformProcess(process, containerURL: containerURL)

        try Task.checkCancellation()
        log.notice("\(formatLog(containerURL: containerURL, description: "Running installer \(installer.lastPathComponent)"))")
        try await withTaskCancellationHandler {
            try await process.runStreamed(throwsOnChunkError: false) { chunk in
                onOutput?(chunk.output)
                return nil
            }
        } onCancel: {
            // terminate() on a process that hasn't launched raises an exception
            if process.isRunning { process.terminate() }
        }

        try await waitUntilIdle(containerURL: containerURL)
    }

    /// Waits until no Windows program is running in the container (`wineserver -w`).
    /// Cancelling the task stops waiting; it doesn't stop the programs.
    static func waitUntilIdle(containerURL: URL) async throws {
        let process: Process = .init()
        process.executableURL = engine(forContainerAt: containerURL).wineserverURL
        process.arguments = ["-w"]
        process.environment = ["WINEPREFIX": containerURL.path(percentEncoded: false)]

        try Task.checkCancellation()
        try await withTaskCancellationHandler {
            _ = try await process.runWrappedAsync()
        } onCancel: {
            // terminate() on a process that hasn't launched raises an exception
            if process.isRunning { process.terminate() }
        }
    }
}
