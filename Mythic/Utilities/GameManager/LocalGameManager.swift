//
//  LocalGameManager.swift
//  Mythic
//
//  Created by zenfty on 16/11/2025.
//

// Copyright © 2023-2026 zenfty

import Foundation
import AppKit
import OSLog

extension LocalGameManager: GameManager {
    @MainActor static func launch(game: Game) async throws -> GameOperation {
        guard case .local = game.storefront,
              let castGame = game as? LocalGame else { throw CocoaError(.coderInvalidValue) }

        return try await launch(game: castGame)
    }

    @MainActor static func move(game: Game,
                                to newLocation: URL) async throws -> GameOperation {
        guard case .local = game.storefront,
              let castGame = game as? LocalGame else { throw CocoaError(.coderInvalidValue) }

        return try await move(game: castGame, to: newLocation)
    }

    @MainActor static func uninstall(game: Game,
                                     persistFiles: Bool) async throws -> GameOperation {
        guard case .local = game.storefront,
              let castGame = game as? LocalGame else { throw CocoaError(.coderInvalidValue) }

        return try await uninstall(game: castGame, persistFiles: persistFiles)
    }
}

class LocalGameManager {
    static var log: Logger { .custom(category: "LocalGameManager") }

    @discardableResult
    @MainActor static func launch(game: LocalGame) async throws -> GameOperation {
        guard case .installed(let location, let platform) = game.installationState else {
            throw CocoaError(.fileNoSuchFile)
        }

        defer {
            if UserDefaults.standard.bool(forKey: "minimiseOnGameLaunch") {
                NSApp.windows.first?.makeKeyAndOrderFront(nil)
            }
        }

        let operation: GameOperation = .init(game: game, type: .launch) { _ in
            switch platform {
            case .macOS:
                let configuration: NSWorkspace.OpenConfiguration = .init()
                configuration.arguments = game.launchArguments
                configuration.environment = game.environmentVariables
                
                if (try? location.resourceValues(forKeys: [.contentTypeKey]).contentType)?.conforms(to: .bundle) == true {
                    let application = try await NSWorkspace.shared.openApplication(at: location, configuration: configuration)
                    
                    // await application closure
                    await withTaskCancellationHandler {
                        await withCheckedContinuation { continuation in
                            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification,
                                                                              object: nil,
                                                                              queue: .main) { notification in
                                if let observedApplication = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                                   observedApplication == application {
                                    continuation.resume()
                                }
                            }
                        }
                    } onCancel: {
                        application.terminate()
                    }
                } else {
                    throw CocoaError(.serviceApplicationLaunchFailed)
                }
            case .windows:
                guard let containerURL = game.containerURL else { throw Wine.Container.DoesNotExistError() }
                let container = try Wine.getContainerObject(at: containerURL)

                let environment = GameLaunchLog.quietWineDebug(
                    game.launchEnvironment(base: try Wine.assembleEnvironmentVariables(forContainerAtURL: container.url))
                )

                if UserDefaults.standard.bool(forKey: "minimiseOnGameLaunch") {
                    NSApp.windows.first?.miniaturize(nil)
                }
                
                try runWindowsExecutable(location, arguments: game.launchArguments, gameID: game.id, title: game.title,
                                         containerURL: containerURL, environment: environment)
            }
        }

        Game.operationManager.queueOperation(operation)
        return operation
    }

    /// Runs a Windows program in a container the way a game launch does, writing its output to a
    /// ``GameLaunchLog`` and throwing ``LaunchFailedError`` when it closes straight away or crashes.
    static func runWindowsExecutable(_ executable: URL, arguments: [String], gameID: String, title: String,
                                     containerURL: URL, environment: [String: String]) throws {
        let process: Process = .init()
        process.arguments = [executable.path] + arguments
        process.environment = environment
        Wine.transformProcess(process, containerURL: containerURL)

        // Wine's output goes to the launch log, so a failed start can be explained (and shown)
        let launchLog = try? GameLaunchLog.begin(gameID: gameID, title: title, executable: executable,
                                                 arguments: arguments, containerURL: containerURL,
                                                 environment: environment)
        if let launchLog {
            process.standardOutput = launchLog.handle
            process.standardError = launchLog.handle
        }

        let startedAt: Date = .now
        try process.run()
        process.waitUntilExit()
        let duration = Date.now.timeIntervalSince(startedAt)
        launchLog?.finish(exitCode: process.terminationStatus, duration: duration)

        if let failure = LaunchFailedError.evaluate(title: title, exitCode: process.terminationStatus,
                                                    duration: duration, log: launchLog?.contents ?? "",
                                                    logURL: launchLog?.url) {
            throw failure
        }
    }

    @discardableResult
    @MainActor static func move(game: LocalGame,
                                to newLocation: URL) async throws -> GameOperation {
        guard case .installed(let currentLocation, let platform) = game.installationState else {
            throw CocoaError(.fileNoSuchFile)
        }

        let operation: GameOperation = .init(game: game, type: .move) {  _ in
            try FileManager.default.moveItem(at: currentLocation, to: newLocation)
            game.installationState = .installed(location: newLocation, platform: platform)
        }

        Game.operationManager.queueOperation(operation)
        return operation
    }

    @discardableResult
    @MainActor static func uninstall(game: LocalGame,
                                     persistFiles: Bool) async throws -> GameOperation {
        guard case .installed(let location, _) = game.installationState else {
            throw CocoaError(.fileNoSuchFile)
        }

        let operation: GameOperation = .init(game: game, type: .uninstall) {  _ in
            if !persistFiles {
                try FileManager.default.removeItem(at: location)
            }
            
            game.installationState = .uninstalled
            
            // remove the game from the library if present.
            // this is only necessary for non-storefront games.
            if GameDataStore.shared.library.contains(game) {
                GameDataStore.shared.library.remove(game)
            }
        }

        Game.operationManager.queueOperation(operation)
        return operation
    }
}
