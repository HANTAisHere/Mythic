//
//  LocalGameInstallerView.swift
//  Mythic
//

// Copyright © 2023-2026 zenfty

import SwiftUI
import UniformTypeIdentifiers

/// Install a Windows game from its installer: run the installer in a container, then pick what it
/// installed and add that to the library as a local game.
struct LocalGameInstallerView: View {
    @Binding var isPresented: Bool
    /// Set when an installer was dropped onto the library.
    var initialInstallerURL: URL?

    @Bindable private var gameDataStore: GameDataStore = .shared

    enum Stage: Equatable { case setup, installing, choosing }
    @State private var stage: Stage = .setup

    @State private var installerURL: URL?
    @State private var containerURL: URL? = Wine.containerURLs.first
    @State private var isInstallerImporterPresented = false

    @State private var installTask: Task<Void, Never>?
    @State private var output: [String] = []
    @State private var installError: Error?

    @State private var executablesBefore: Set<URL> = []
    @State private var candidates: [URL] = []
    @State private var chosenExecutable: URL?
    @State private var title: String = .init()
    @State private var isExecutableImporterPresented = false

    static let installerTypes: [UTType] = [.exe] + [UTType(filenameExtension: "msi")].compactMap { $0 }

    var body: some View {
        VStack(alignment: .leading) {
            switch stage {
            case .setup:     setupForm
            case .installing: installingView
            case .choosing:  choosingForm
            }
        }
        .padding()
        .onAppear { if installerURL == nil { installerURL = initialInstallerURL } }
        .onDisappear { installTask?.cancel() }
        .alert("The installer didn't finish.", isPresented: .constant(installError != nil), presenting: installError) { _ in
            Button("OK") { installError = nil; stage = .setup }
        } message: { error in
            Text(error.localizedDescription)
        }
    }

    // MARK: - Setup

    private var setupForm: some View {
        VStack(alignment: .leading) {
            Form {
                HStack {
                    VStack(alignment: .leading) {
                        Label("Installer", systemImage: "shippingbox")
                        Text(installerURL?.prettyPath ?? String(localized: "Choose the game's setup .exe or .msi"))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button("Browse…") { isInstallerImporterPresented = true }
                        .fileImporter(isPresented: $isInstallerImporterPresented,
                                      allowedContentTypes: Self.installerTypes) { result in
                            if case .success(let url) = result { installerURL = url }
                        }
                }

                Picker("Container", selection: $containerURL) {
                    ForEach(Wine.containerObjects) { container in
                        Text(container.name).tag(Optional(container.url))
                    }
                }
            }
            .formStyle(.grouped)

            Text("The installer opens in its own window. Install the game as you would on Windows, then come back here.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            HStack {
                Button("Cancel", role: .cancel) { isPresented = false }
                Spacer()
                Button("Run Installer", action: startInstall)
                    .buttonStyle(.borderedProminent)
                    .disabled(installerURL == nil || containerURL == nil)
            }
        }
    }

    private func startInstall() {
        guard let installerURL, let containerURL else { return }
        output = []
        stage = .installing

        installTask = Task {
            executablesBefore = await Task.detached { InstallerScan.executables(inContainerAt: containerURL) }.value
            do {
                try await Wine.runInstaller(at: installerURL, containerURL: containerURL) { line in
                    Task { @MainActor in appendOutput(line) }
                }
            } catch is CancellationError {
                // "Installer Finished" pressed: carry on to choosing
            } catch {
                if !Task.isCancelled { installError = error; return }
            }
            await finishInstall(containerURL: containerURL)
        }
    }

    @MainActor private func appendOutput(_ chunk: String) {
        output.append(contentsOf: chunk.split(whereSeparator: \.isNewline).map(String.init))
        if output.count > 300 { output.removeFirst(output.count - 300) }
    }

    // MARK: - Installing

    private var installingView: some View {
        VStack(alignment: .leading) {
            HStack {
                ProgressView().controlSize(.small)
                Text("Installing \(installerURL?.lastPathComponent ?? "")…").font(.headline)
            }
            Text("Finish the installer's own window. Mythic carries on once every program it started has closed.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            ScrollView {
                Text(output.suffix(120).joined(separator: "\n"))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .defaultScrollAnchor(.bottom)
            .frame(minHeight: 120)
            .padding(6)
            .background(.quinary, in: .rect(cornerRadius: 6))

            HStack {
                Button("Cancel", role: .cancel) {
                    installTask?.cancel()
                    isPresented = false
                }
                Spacer()
                // for installers that leave something running (a launcher, a readme viewer...)
                Button("Installer Finished") { installTask?.cancel() }
                    .help("Use this if the installer has closed but Mythic is still waiting.")
            }
        }
    }

    @MainActor private func finishInstall(containerURL: URL) async {
        let before = executablesBefore
        let found = await Task.detached {
            InstallerScan.newGameExecutables(before: before, after: InstallerScan.executables(inContainerAt: containerURL))
        }.value
        candidates = found
        select(found.first, containerURL: containerURL)
        stage = .choosing
    }

    private func select(_ executable: URL?, containerURL: URL) {
        chosenExecutable = executable
        if let executable {
            title = InstallerScan.suggestedTitle(for: executable, inContainerAt: containerURL)
        }
    }

    // MARK: - Choosing

    private var choosingForm: some View {
        VStack(alignment: .leading) {
            Form {
                TextField("Title", text: $title)

                Section(candidates.isEmpty ? "No new programs were found" : "Which program is the game?") {
                    ForEach(candidates.prefix(8), id: \.self) { url in
                        Button {
                            if let containerURL { select(url, containerURL: containerURL) }
                        } label: {
                            HStack {
                                Image(systemName: chosenExecutable == url ? "largecircle.fill.circle" : "circle")
                                VStack(alignment: .leading) {
                                    Text(url.lastPathComponent)
                                    Text(url.deletingLastPathComponent().prettyPath)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.head)
                                }
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }

                    HStack {
                        Text(chosenExecutable.map { candidates.contains($0) ? "" : $0.prettyPath } ?? "")
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button("Browse…") { isExecutableImporterPresented = true }
                            .fileImporter(isPresented: $isExecutableImporterPresented,
                                          allowedContentTypes: [.exe]) { result in
                                if case .success(let url) = result, let containerURL { select(url, containerURL: containerURL) }
                            }
                            .fileDialogDefaultDirectory(containerURL?.appending(path: "drive_c"))
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Button("Cancel", role: .cancel) { isPresented = false }
                Spacer()
                Button("Add to Library", action: addGame)
                    .buttonStyle(.borderedProminent)
                    .disabled(chosenExecutable == nil || title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func addGame() {
        guard let chosenExecutable, let containerURL else { return }
        let game = LocalGame(title: title.trimmingCharacters(in: .whitespaces),
                             installationState: .installed(location: chosenExecutable, platform: .windows),
                             containerURL: containerURL)
        gameDataStore.library.insert(game)
        isPresented = false
    }
}
