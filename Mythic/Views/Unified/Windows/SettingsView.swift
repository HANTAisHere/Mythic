//
//  SettingsView.swift
//  Mythic
//
//  Created by zenfty on 25/10/2025.
//

// Copyright © 2023-2026 zenfty

import Foundation
import SwiftUI
import OSLog
import SwordRPC
import SemanticVersion

struct SettingsView: View {
    var body: some View {
        Group {
            if #available(macOS 15.0, *) {
                TabView {
                    Tab("General", systemImage: "gear") {
                        Form {
                            GeneralView()
                        }
                        .formStyle(.grouped)
                    }

                    Tab("Views", systemImage: "document.viewfinder") {
                        Form {
                            ViewSettingsView()
                        }
                        .formStyle(.grouped)
                    }

                    Tab("Launching", systemImage: "play") {
                        Form {
                            LaunchingView()
                        }
                        .formStyle(.grouped)
                    }

                    Tab("Downloads", systemImage: "arrow.down.to.line") {
                        Form {
                            OperationsView()
                        }
                        .formStyle(.grouped)
                    }

                    Tab("Updates", systemImage: "arrow.down.app") {
                        Form {
                            UpdatesView()
                        }
                        .formStyle(.grouped)
                    }

                    Tab("Services", systemImage: "app.connected.to.app.below.fill") {
                        Form {
                            ServicesView()
                        }
                        .formStyle(.grouped)
                    }

                    Tab("Engine", systemImage: "gamecontroller.circle") {
                        Form {
                            EngineView()
                        }
                        .formStyle(.grouped)
                    }
                }
                .tabViewStyle(.automatic)
            } else { // macOS 15 unavailable ↓
                Form {
                    Section("General", content: { GeneralView() })
                    Section("Views", content: { ViewSettingsView() })
                    Section("Launching", content: { LaunchingView() })
                    Section("Operations", content: { OperationsView() })
                    Section("Updates", content: { UpdatesView() })
                    Section("Services", content: { ServicesView() })
                    Section("Engine", content: { EngineView() })
                }
                .formStyle(.grouped)
            }
        }
        .task(priority: .background) {
            discordRPC.setPresence({
                var presence: RichPresence = .init()
                presence.details = "Tweaking some settings"
                presence.state = "Configuring Mythic"
                presence.timestamps.start = .now
                presence.assets.largeImage = "macos_512x512_2x"

                return presence
            }())
        }
    }
}

extension SettingsView {
    struct GeneralView: View {
        @State private var isResetAlertPresented = false
        @State private var isResetSettingsAlertPresented = false

        var body: some View {
            Button("Reset Mythic", systemImage: "power.dotted") {
                isResetAlertPresented = true
            }
            .alert(
                "Reset Mythic?",
                isPresented: $isResetAlertPresented,
                actions: {
                    Button("OK", role: .destructive) {
                        if let bundleIdentifier = Bundle.main.bundleIdentifier {
                            UserDefaults.standard.removePersistentDomain(forName: bundleIdentifier)
                        }

                        if let appHome = Bundle.appHome {
                            try? FileManager.default.removeItem(at: appHome)
                        }

                        if let containersDirectory = Wine.containersDirectory {
                            try? FileManager.default.removeItem(at: containersDirectory)
                        }
                    }

                    Button("Cancel", role: .cancel) {  }
                },
                message: {
                    Text("This will erase every persistent setting and container, and cannot be undone.")
                }
            )

            Button("Reset settings to default", systemImage: "clock.arrow.circlepath") {
                isResetSettingsAlertPresented = true
            }
            .alert(
                "Reset Mythic Settings?",
                isPresented: $isResetSettingsAlertPresented,
                actions: {
                    Button("OK", role: .destructive) {
                        if let bundleIdentifier = Bundle.main.bundleIdentifier {
                            UserDefaults.standard.removePersistentDomain(forName: bundleIdentifier)
                        }
                    }

                    Button("Cancel", role: .cancel) {  }
                },
                message: {
                    Text("This will erase every persistent setting.")
                }
            )
        }
    }

    struct ViewSettingsView: View {
        @AppStorage("gameCardSize") private var gameCardSize: Double = 200.0
        @AppStorage("gameImageCardBlur") private var imageCardBlur: Double = 0.0
        @CodableAppStorage("gameListLayout") var gameListLayout: GameListViewModel.Layout = .grid

        var body: some View {
            Slider(value: $gameCardSize, in: 200...400, step: 25) {
                Label("Gamecard Size", systemImage: "square.resize")
                Text("Default is 1 tick.")
                    .foregroundStyle(.secondary)
            }

            Slider(value: $imageCardBlur, in: 0...20, step: 5) {
                Label("Gamecard Glow", systemImage: imageCardBlur <= 10 ? "sun.min" : "sun.max")
            }
            
            Picker("Game List Layout", systemImage: "macwindow", selection: $gameListLayout) {
                Label("List", systemImage: "rectangle.grid.1x3")
                    .tag(GameListViewModel.Layout.list)
                
                Label("Grid", systemImage: "square.grid.3x3")
                    .tag(GameListViewModel.Layout.grid)
            }
            .animation(.easeInOut, value: $gameListLayout.wrappedValue)
        }
    }

    struct LaunchingView: View {
        @AppStorage("minimiseOnGameLaunch") private var minimiseOnLaunch: Bool = false
        @AppStorage("quitOnAppClose") private var quitOnClose: Bool = false

        var body: some View {
            Toggle("Minimise to dock on game launch", systemImage: "dock.arrow.down.rectangle", isOn: $minimiseOnLaunch)
            Toggle("Force quit all games when Mythic closes", systemImage: "xmark.app", isOn: $quitOnClose)
        }
    }

    struct OperationsView: View {
        @AppStorage("installBaseURL") private var installBaseURL: URL = Bundle.appGames!
        @State private var isImporterPresented: Bool = false

        var body: some View {
            HStack {
                VStack(alignment: .leading) {
                    Label("Default Install Location", systemImage: "externaldrive.fill.badge.checkmark")
                    HStack {
                        Text(installBaseURL.prettyPath)
                            .foregroundStyle(.secondary)

                        if !FileLocations.isWritableFolder(url: installBaseURL) {
                            Image(systemName: "exclamationmark.triangle")
                                .symbolVariant(.fill)
                                .help("Folder is not writable.")
                        }
                    }
                }

                Spacer()

                VStack(alignment: .trailing) {
                    Button("Browse...") {
                        isImporterPresented = true
                    }
                    .fileImporter(
                        isPresented: $isImporterPresented,
                        allowedContentTypes: [.folder]
                    ) { result in
                        if case .success(let url) = result {
                            installBaseURL = url
                        }
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Reset to Default") {
                        installBaseURL = Bundle.appGames!
                    }
                }
            }
        }
    }

    struct UpdatesView: View {
        @State private var isMythicUpdatesSectionExpanded: Bool = true
        @State private var isEngineUpdatesSectionExpanded: Bool = true

        @AppStorage("engineChannel") private var engineChannel: String = Engine.ReleaseChannel.stable.rawValue
        @State private var isEngineChannelChangeAlertPresented: Bool = false

        @State private var isEngineInstallationViewPresented: Bool = false
        @State private var engineInstallationError: Error?
        @State private var engineInstallationSuccessful: Bool = false

        @AppStorage("engineAutomaticallyChecksForUpdates") private var engineAutomaticallyChecksForUpdates: Bool = true

        var body: some View {
            Section("Mythic", isExpanded: $isMythicUpdatesSectionExpanded) {
//                Toggle(
//                    "Automatically check for Mythic updates",
//                    systemImage: "arrow.down.app.dashed",
//                    isOn: Binding(
//                        get: { sparkleController.updater.automaticallyChecksForUpdates },
//                        set: { sparkleController.updater.automaticallyChecksForUpdates = $0 }
//                    )
//                )
//
//                Toggle(
//                    "Automatically download Mythic updates",
//                    systemImage: "arrow.down.app",
//                    isOn: Binding(
//                        get: { sparkleController.updater.automaticallyDownloadsUpdates },
//                        set: { sparkleController.updater.automaticallyDownloadsUpdates = $0 }
//                    )
//                )
            }

            Section("Mythic Engine", isExpanded: $isEngineUpdatesSectionExpanded) {
                Picker("Release Channel", systemImage: "app.badge.clock", selection: $engineChannel) {
                    Text("Stable")
                        .tag(Engine.ReleaseChannel.stable.rawValue)
                        .help("""
                            Existing stable features will be available in this channel.
                            This is the recommended stream for all users.
                            """)

                    Text("Preview")
                        .tag(Engine.ReleaseChannel.preview.rawValue)
                        .help("""
                            Experimental new features may be available in this channel, at the cost of stability.
                            Use at your own risk.
                            """)
                }
                .onChange(of: engineChannel) {
                    isEngineChannelChangeAlertPresented = true
                }
                .alert(
                    "Would you like to reinstall Mythic Engine?",
                    isPresented: $isEngineChannelChangeAlertPresented,
                    actions: {
                        Button("OK", role: .destructive) {
                            Task { @MainActor in
                                try? await Engine.remove()
                                isEngineInstallationViewPresented = true
                            }
                        }

                        Button("Cancel", role: .cancel) {  }
                    },
                    message: {
                        Text("""
                        To change Mythic Engine's release channel, it must be reinstalled.
                        If you choose not to, Mythic Engine will attempt to update to a 
                        newer version if it exists the next time it launches.
                        """)
                    }
                )
                .sheet(isPresented: $isEngineInstallationViewPresented) {
                    EngineInstallationView(
                        isPresented: $isEngineInstallationViewPresented,
                        installationError: $engineInstallationError,
                        installationComplete: $engineInstallationSuccessful
                    )
                    .padding()
                }

                Toggle("Automatically check for Mythic Engine updates", systemImage: "arrow.down.app.dashed", isOn: $engineAutomaticallyChecksForUpdates)
            }
        }
    }

    struct ServicesView: View {
        @AppStorage("discordRPC") private var discordRPCEnabled: Bool = true
        @State private var isServicesDiscordSectionExpanded: Bool = true
        @State private var isServicesEpicSectionExpanded: Bool = true

        @State private var isCleaning: Bool = false
        @State private var isCleanupSuccessful: Bool?

        @State private var isEpicCloudSynchronising: Bool = false
        @State private var isEpicCloudSyncSuccessful: Bool?

        @State private var isServicesSteamSectionExpanded: Bool = true
        @AppStorage("steamForcedPlatform") private var steamForcedPlatform: String = SteamCMD.ForcedPlatform.windows.rawValue

        @State private var isSteamCMDInstalled: Bool = false
        @State private var isRosettaInstalled: Bool = true

        @State private var isSteamCMDInstalling: Bool = false
        @State private var isSteamCMDInstallSuccessful: Bool?

        @State private var isSteamCMDRemoving: Bool = false
        @State private var isSteamCMDRemovalSuccessful: Bool?
        @State private var isSteamCMDRemovalAlertPresented: Bool = false

        @State private var steamInstallBaseURL: URL = Steam.installBaseURL
        @State private var isSteamInstallDirectoryImporterPresented: Bool = false

        var body: some View {
            Section("Discord", isExpanded: $isServicesDiscordSectionExpanded) {
                Toggle("Display Mythic activity status on Discord", isOn: $discordRPCEnabled)
                    .onChange(of: discordRPCEnabled) { _, newValue in
                        if newValue {
                            _ = discordRPC.connect()
                        } else {
                            discordRPC.disconnect()
                        }
                    }
            }
            .disabled(!discordRPC.isDiscordInstalled)
            .help(discordRPC.isDiscordInstalled ? .init() : "Discord is not installed.")

            Section("Epic Games", isExpanded: $isServicesEpicSectionExpanded) {
                OperationButton(
                    "Clean Up Miscellaneous Caches",
                    systemImage: "bubbles.and.sparkles",
                    operating: $isCleaning,
                    successful: $isCleanupSuccessful
                ) {
                    // TODO: make function in LegendaryInterface
                    let process: Process = .init()
                    process.arguments = ["cleanup"]
                    await Legendary.transformProcess(process)
                    
                    let result = try? await process.runWrapped()
                    isCleanupSuccessful = result?.standardError?.contains("Cleanup complete")
                }

                OperationButton(
                    "Manually Synchronise Cloud Saves",
                    systemImage: "arrow.trianglehead.2.clockwise.rotate.90",
                    operating: $isEpicCloudSynchronising,
                    successful: $isEpicCloudSyncSuccessful
                ) {
                    // TODO: make function in LegendaryInterface
                    let regex = try! Regex(#"Got [0-9]+ remote save game"#) // swiftlint:disable:this force_try
                    let process: Process = .init()
                    process.arguments = ["-y", "sync-saves"]
                    await Legendary.transformProcess(process)
                    
                    let result = try? await process.runWrapped()
                    
                    isEpicCloudSyncSuccessful = (try? regex.firstMatch(in: result?.standardError ?? "") != nil)
                }

                // TODO: potenially add manual cloud save deletion
            }

            Section("Steam", isExpanded: $isServicesSteamSectionExpanded) {
                if isSteamCMDInstalled {
                    LabeledContent("Install games in") {
                        HStack {
                            Text(steamInstallBaseURL.prettyPath)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)

                            Button("Choose…") { isSteamInstallDirectoryImporterPresented = true }
                        }
                    }
                    .fileImporter(
                        isPresented: $isSteamInstallDirectoryImporterPresented,
                        allowedContentTypes: [.folder]
                    ) { result in
                        guard case .success(let directory) = result else { return }
                        UserDefaults.standard.set(directory, forKey: "steamInstallBaseURL")
                        steamInstallBaseURL = directory
                    }
                    .help("Each title gets its own folder here, named by its Steam app ID.")

                    Picker("Download games built for", selection: $steamForcedPlatform) {
                        Text("Windows®").tag(SteamCMD.ForcedPlatform.windows.rawValue)
                        Text("macOS").tag(SteamCMD.ForcedPlatform.macos.rawValue)
                    }
                    .help("Windows® titles run through Mythic Engine; macOS titles run natively, but far fewer exist.")

                    OperationButton(
                        "Remove SteamCMD",
                        systemImage: "trash",
                        operating: $isSteamCMDRemoving,
                        successful: $isSteamCMDRemovalSuccessful
                    ) {
                        isSteamCMDRemovalAlertPresented = true
                    }
                    .alert(
                        "Are you sure you want to remove SteamCMD?",
                        isPresented: $isSteamCMDRemovalAlertPresented,
                        actions: {
                            Button("Remove", role: .destructive) {
                                do {
                                    try SteamCMD.uninstall()
                                    isSteamCMDRemovalSuccessful = true
                                } catch {
                                    isSteamCMDRemovalSuccessful = false
                                }
                                isSteamCMDInstalled = SteamCMD.isInstalled
                            }

                            Button("Cancel", role: .cancel) {  }
                        },
                        message: {
                            Text("Your Steam sign-in and any games you downloaded through it will be removed too.")
                        }
                    )
                } else {
                    OperationButton(
                        "Install SteamCMD",
                        systemImage: "arrow.down.circle",
                        operating: $isSteamCMDInstalling,
                        successful: $isSteamCMDInstallSuccessful
                    ) {
                        do {
                            try await SteamCMD.install()
                            isSteamCMDInstallSuccessful = true
                        } catch {
                            Logger.app.error("SteamCMD installation failed: \(error.localizedDescription)")
                            isSteamCMDInstallSuccessful = false
                        }
                        isSteamCMDInstalled = SteamCMD.isInstalled
                    }
                    // SteamCMD ships as an x86_64 Mach-O binary only.
                    .disabled(!isRosettaInstalled)
                    .help(isRosettaInstalled ? .init() : "SteamCMD is an Intel binary and needs Rosetta 2.")
                }
            }
            .task {
                // Both of these touch the filesystem (and Rosetta spawns `pgrep`), so they are resolved
                // once here rather than re-evaluated on every render of `body`.
                isSteamCMDInstalled = SteamCMD.isInstalled
                isRosettaInstalled = Rosetta.isInstalled
            }
        }
    }

    struct EngineView: View {
        @State private var isForceQuitting: Bool = false
        @State private var isForceQuitSuccessful: Bool?

        @State private var isEngineRemoving: Bool = false
        @State private var isEngineRemovalSuccessful: Bool?

        @State private var isEngineRemovalAlertPresented: Bool = false
        
        @State private var isD3DMetalSectionExpanded: Bool = true
        
        @State private var isD3DMetalInstallationViewPresented: Bool = false
        @State private var d3dMetalInstallationError: Error?
        @State private var isD3DMetalInstallationComplete: Bool = false
        @State private var engineInstallationProperties: Engine.InstallationProperties?

        @State private var isShaderCachePurging: Bool = false
        @State private var isShaderCachePurgeSuccessful: Bool?

        @State private var isAdvancedSectionExpanded: Bool = false

        @State private var engineVersion: SemanticVersion?
        var body: some View {
            if Engine.isInstalled {
                OperationButton(
                    "Force Quit Running Windows® Applications",
                    systemImage: "xmark.app",
                    operating: $isForceQuitting,
                    successful: $isForceQuitSuccessful
                ) {
                    do {
                        try Wine.killAll()
                        isForceQuitSuccessful = true
                    } catch {
                        isForceQuitSuccessful = false
                    }
                }

                OperationButton(
                    "Remove Mythic Engine",
                    systemImage: "gear.badge.xmark",
                    operating: $isEngineRemoving,
                    successful: $isEngineRemovalSuccessful
                ) {
                    isEngineRemovalAlertPresented = true
                }
                .alert(
                    "Are you sure you want to remove Mythic Engine?",
                    isPresented: $isEngineRemovalAlertPresented,
                    actions: {
                        Button("Remove", role: .destructive) {
                            Task { @MainActor in
                                do {
                                    try await Engine.remove()
                                    isEngineRemovalSuccessful = true
                                } catch {
                                    isEngineRemovalSuccessful = false
                                }
                            }
                        }

                        Button("Cancel", role: .cancel) {  }
                    },
                    message: {
                        Text("It'll have to be reinstalled in order to play Windows® games.")
                    }
                )
                
                Section("D3DMetal", isExpanded: $isD3DMetalSectionExpanded) {
                    if engineInstallationProperties?.isD3DMetalInstalled != true {
                        Button("Install D3DMetal", systemImage: "arrow.down.to.line") {
                            isD3DMetalInstallationViewPresented = true
                        }
                        .sheet(isPresented: $isD3DMetalInstallationViewPresented) {
                            D3DMetalInstallationView(isPresented: $isD3DMetalInstallationViewPresented,
                                                     installationError: $d3dMetalInstallationError,
                                                     installationComplete: $isD3DMetalInstallationComplete)
                            .padding()
                        }
                    }
                }
                .task {
                    engineInstallationProperties = try? Engine.retrieveInstallationProperties()
                }
                
                Section("Advanced", isExpanded: $isAdvancedSectionExpanded) {
                    OperationButton(
                        "Purge D3DMetal Shader Cache",
                        systemImage: "square.stack.3d.up.slash",
                        operating: $isShaderCachePurging,
                        successful: $isShaderCachePurgeSuccessful
                    ) {
                        isShaderCachePurgeSuccessful = (try? Wine.purgeD3DMetalShaderCache()) != nil
                    }
                }

                Text("Mythic Engine \(engineVersion?.prettyString ?? "(Unknown Version)")")
                    .foregroundStyle(.secondary)
                    .font(.footnote)
                    .padding()
                    .task {
                        engineVersion = await Engine.installedVersion
                    }
            } else {
                Engine.NotInstalledView()
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding()
            }

            OtherEnginesSection()
        }
    }

    /// Engines Mythic can download and install (`EngineCatalog`).
    struct EngineCatalogSection: View {
        /// Called after an install, so the engine list above refreshes.
        var onInstalled: () -> Void

        @State private var releases: [String: Result<EngineCatalog.Release, Error>] = [:]
        @State private var stages: [String: EngineInstaller.Stage] = [:]
        @State private var installing: Set<String> = []
        @State private var installError: Error?
        @State private var isExpanded = true

        /// The installed managed engine for an entry, if any.
        private func installed(_ entry: EngineCatalog.Entry) -> WineEngine? {
            WineEngine.added().last { $0.managedDirectory?.lastPathComponent.hasPrefix("\(entry.id)-") == true }
        }

        var body: some View {
            Section("Get Engines", isExpanded: $isExpanded) {
                ForEach(EngineCatalog.entries) { entry in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(entry.name)
                                if entry.isRecommended { SubscriptedTextView("Recommended") }
                            }
                            Text(entry.summary)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(detail(for: entry))
                                .font(.footnote)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                        action(for: entry)
                    }
                }
            }
            .task {
                for entry in EngineCatalog.entries where releases[entry.id] == nil {
                    do { releases[entry.id] = .success(try await EngineCatalog.latestRelease(for: entry)) } catch {
                        releases[entry.id] = .failure(error)
                    }
                }
            }
            .alert("Unable to install engine.", isPresented: .constant(installError != nil), presenting: installError) { _ in
                Button("OK") { installError = nil }
            } message: { error in
                Text([error.localizedDescription, (error as? LocalizedError)?.failureReason]
                    .compactMap { $0 }.joined(separator: "\n"))
            }
        }

        private func detail(for entry: EngineCatalog.Entry) -> String {
            var parts: [String] = []
            if let engine = installed(entry) { parts.append(String(localized: "Installed: \(engine.name)")) }
            switch releases[entry.id] {
            case .success(let release)?:
                let size = release.size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
                parts.append(String(localized: "Latest: \(release.version)") + (size.map { " · \($0)" } ?? ""))
            case .failure?: parts.append(String(localized: "Couldn't check for releases"))
            case nil: parts.append(String(localized: "Checking…"))
            }
            return parts.joined(separator: " · ")
        }

        @ViewBuilder private func action(for entry: EngineCatalog.Entry) -> some View {
            if let stage = stages[entry.id] {
                switch stage {
                case .downloading(let fraction):
                    ProgressView(value: fraction).frame(width: 90)
                case .verifying: Text("Verifying…").foregroundStyle(.secondary)
                case .unpacking: Text("Unpacking…").foregroundStyle(.secondary)
                case .registering: Text("Finishing…").foregroundStyle(.secondary)
                }
            } else if case .success(let release)? = releases[entry.id] {
                let current = installed(entry)
                let isCurrent = current?.managedDirectory?.lastPathComponent.hasSuffix("-\(release.version)") == true
                if !isCurrent {
                    Button(current == nil ? "Install" : "Update") { install(entry, release) }
                }
            }
        }

        private func install(_ entry: EngineCatalog.Entry, _ release: EngineCatalog.Release) {
            stages[entry.id] = .downloading(fraction: 0)
            installing.insert(entry.id)
            Task {
                do {
                    _ = try await EngineInstaller.install(entry, release: release) { stage in
                        // progress can arrive after the install returned; don't resurrect a finished row
                        Task { @MainActor in if installing.contains(entry.id) { stages[entry.id] = stage } }
                    }
                    onInstalled()
                } catch {
                    installError = error
                }
                installing.remove(entry.id)
                stages[entry.id] = nil
            }
        }
    }

    /// Wine builds besides the Mythic Engine that containers can run on.
    struct OtherEnginesSection: View {
        @State private var engines: [WineEngine] = WineEngine.added()
        @State private var versions: [String: String] = [:]
        @State private var isImporterPresented: Bool = false
        @State private var addError: Error?
        @State private var isExpanded: Bool = true
        @State private var gptkTarget: WineEngine?
        @State private var gptkError: Error?
        @State private var isImportingGPTK = false

        var body: some View {
            Section("Other Engines", isExpanded: $isExpanded) {
                ForEach(engines) { engine in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(engine.name)
                            Text(engine.isAvailable
                                 ? "\(versions[engine.id] ?? "…") · \(engine.wineRoot.prettyPath)"
                                 : "Missing · \(engine.wineRoot.prettyPath)")
                                .font(.footnote)
                                .foregroundStyle(engine.isAvailable ? .secondary : Color.red)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }

                        Spacer()

                        if engine.hasD3DMetal {
                            SubscriptedTextView("D3DMetal")
                        } else if engine.isAvailable {
                            Button("Add D3DMetal…") { gptkTarget = engine }
                                .help("Import D3DMetal from Apple's Game Porting Toolkit download.")
                        }

                        Button("Remove", systemImage: "minus.circle") {
                            try? WineEngine.remove(id: engine.id)
                            engines = WineEngine.added()
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Stop using this engine. Its files aren't deleted; containers on it switch to the Mythic Engine.")
                    }
                }

                HStack {
                    Text("Add a Wine build already on this Mac, such as Wine Stable.app or CrossOver.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Add Engine…", systemImage: "plus") { isImporterPresented = true }
                }
            }
            .task(id: engines) {
                for engine in engines where versions[engine.id] == nil {
                    versions[engine.id] = await Task.detached { engine.versionString() }.value ?? "Unknown version"
                }
            }
            .fileImporter(isPresented: $isImporterPresented,
                          allowedContentTypes: [.folder, .application],
                          allowsMultipleSelection: false) { result in
                do {
                    guard let url = try result.get().first else { return }
                    try WineEngine.add(from: url)
                    engines = WineEngine.added()
                } catch {
                    addError = error
                }
            }
            .fileImporter(isPresented: .init(get: { gptkTarget != nil && !isImportingGPTK }, set: { if !$0 && !isImportingGPTK { gptkTarget = nil } }),
                          allowedContentTypes: [.diskImage, .folder],
                          allowsMultipleSelection: false) { result in
                guard let target = gptkTarget, case .success(let urls) = result, let url = urls.first else { gptkTarget = nil; return }
                isImportingGPTK = true
                Task {
                    do { try await GPTKImport.importD3DMetal(from: url, into: target) } catch { gptkError = error }
                    isImportingGPTK = false
                    gptkTarget = nil
                    engines = WineEngine.added()
                }
            }
            .overlay {
                if isImportingGPTK {
                    ProgressView("Importing D3DMetal…").padding().background(.regularMaterial, in: .rect(cornerRadius: 10))
                }
            }
            .alert("Unable to import D3DMetal.", isPresented: .constant(gptkError != nil), presenting: gptkError) { _ in
                Button("OK") { gptkError = nil }
            } message: { error in
                Text([error.localizedDescription, (error as? LocalizedError)?.recoverySuggestion]
                    .compactMap { $0 }.joined(separator: "\n"))
            }

            EngineCatalogSection { engines = WineEngine.added() }

            .alert("Unable to add engine.", isPresented: .constant(addError != nil), presenting: addError) { _ in
                Button("OK") { addError = nil }
            } message: { error in
                Text([error.localizedDescription, (error as? LocalizedError)?.recoverySuggestion]
                    .compactMap { $0 }.joined(separator: "\n"))
            }
        }
    }
}

#Preview {
    SettingsView()
}
