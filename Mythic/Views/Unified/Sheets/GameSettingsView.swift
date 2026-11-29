// where the hell is the comment

import SwiftUI
import SwordRPC
import OSLog
import Darwin
import Glur

// FIXME: refactor: warning ‼️ below code may need a cleanup
struct GameSettingsView: View {
    @Binding var game: Game
    @Binding var isPresented: Bool

    @Bindable private var operationManager: GameOperationManager = .shared

    @State private var movingError: Error?
    @State private var isMovingErrorAlertPresented: Bool = false
    @State private var isMovingFileImporterPresented: Bool = false

    @State private var typingArgument: String = .init()
    
    @State private var isImageEmpty: Bool = true
    
    @State private var isFileSectionExpanded: Bool = true
    @State private var isContainerSectionExpanded: Bool = true
    @State private var isGameSectionExpanded: Bool = true
    @State private var isDiagnosticsSectionExpanded: Bool = true
    @State private var isThumbnailURLChangeSheetPresented: Bool = false
    
    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack {
                    ZStack(alignment: .bottomLeading) {
                        GameImageCard(url: game.horizontalImageURL, isImageEmpty: $isImageEmpty)
                            .aspectRatio(16/9, contentMode: .fill)
                            // 75% of the sheet height left almost no room for the settings themselves
                            .frame(width: geometry.size.width,
                                   height: min(geometry.size.height * 0.45, 320))
                            .glur(radius: 18,
                                  offset: 0.6,
                                  interpolation: 0.6)
                        
                        HStack {
                            if isImageEmpty && game.isFallbackImageAvailable {
                                GameImageCard.FallbackGameImageCard(game: .constant(game))
                                    .frame(width: 65, height: 65)
                                    .aspectRatio(contentMode: .fit)
                                    .padding(.trailing)
                            }

                            VStack(alignment: .leading) {
                                HStack {
                                    GameCard.TitleAndInformationView(game: $game, withSubscriptedInfo: false)
                                }
                                
                                HStack {
                                    GameCard.ButtonsView(game: $game, withLabel: true)
                                        .clipShape(.capsule)
                                }
                            }
                        }
                        .padding([.leading, .bottom])
                        .conditionalTransform(if: !isImageEmpty) { view in
                            view
                                .foregroundStyle(.white)
                        }
                    }

                    Form {
                        // MARK: - Options Section
                        Section("Options", isExpanded: $isGameSectionExpanded) {
                            HStack {
                                // MARK: Thumbnail URL Modifier
                                VStack(alignment: .leading) {
                                    Text("Thumbnail URL")
                                    Text(game.verticalImageURL?.host ?? "Unknown")
                                        .foregroundStyle(.secondary)
                                        .truncationMode(.middle)
                                        .lineLimit(1)
                                }

                                Spacer()

                                Button("Change...") {
                                    isThumbnailURLChangeSheetPresented = true
                                }
                                .sheet(isPresented: $isThumbnailURLChangeSheetPresented) {
                                    ThumbnailURLChangeView(game: $game, isPresented: $isThumbnailURLChangeSheetPresented)
                                        .padding()
                                        .frame(minWidth: 750, idealHeight: 350)
                                }
                                .disabled(game.storefront != .local)
                            }

                            // MARK: Launch Argument Modifier
                            HStack {
                                VStack(alignment: .leading) {
                                    Text("Launch Arguments")

                                    if !game.launchArguments.isEmpty {
                                        ScrollView(.horizontal) {
                                            HStack {
                                                ForEach(game.launchArguments, id: \.self) { argument in
                                                    ArgumentItem(game: $game, launchArguments: $game.launchArguments, argument: argument)
                                                }

                                                Spacer()
                                            }
                                        }
                                        .scrollIndicators(.never)
                                    }
                                }

                                Spacer()
                                
                                TextField("", text: Binding(
                                    get: { typingArgument },
                                    set: { newValue in
                                        // reduce performance overhead by only allowing animations for the first two characters
                                        if (0...1).contains(typingArgument.count) {
                                            withAnimation {
                                                typingArgument = newValue
                                            }
                                        } else {
                                            typingArgument = newValue
                                        }
                                    }
                                ))
                                .onSubmit(submitLaunchArgument)

                                if !typingArgument.isEmpty {
                                    Button("", systemImage: "return") {
                                        submitLaunchArgument()
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            // MARK: Environment variables (upstream #275)
                            EnvironmentVariablesEditor(game: $game)

                            // MARK: File Integrity verification button
                            HStack {
                                VStack(alignment: .leading) {
                                    Text("Verify File Integrity")

                                    if let currentOperation = operationManager.queue.first,
                                       case .repair = currentOperation.type,
                                       currentOperation.game == game {
                                        HStack {
                                            ProgressView()
                                                .progressViewStyle(.linear)
                                        }

                                        Spacer()
                                    }
                                }

                                Spacer()

                                GameCard.Buttons.VerificationButton(game: $game, withLabel: true)
                            }
                        }

                        // MARK: - Performance and diagnostics (per game, on top of the container)
                        Section("Performance & Diagnostics", isExpanded: $isDiagnosticsSectionExpanded) {
                            GameOverridePicker(title: "Performance HUD", game: $game, setting: .performanceHUD)
                            GameOverridePicker(title: "Advanced Vector Extensions (AVX2)", game: $game, setting: .avx2)
                            LaunchLogsView(gameID: game.id)
                        }

                        // MARK: - File section
                        Section("File", isExpanded: $isFileSectionExpanded) {
                            // MARK: Game location modifier
                            HStack {
                                Text("Move \"\(game.title)\"")

                                Spacer()

                                if operationManager.queue.contains(where: { $0.game == game && $0.type == .move }) {
                                    ProgressView()
                                        .controlSize(.small)
                                } else {
                                    Button("Move...") {
                                        isMovingFileImporterPresented = true
                                    }
                                    .disabled(operationManager.queue.first?.game == game)
                                    // FIXME: xcode's code formatter does NOT like using stacked parameters,
                                    // FIXME: it messes up the indent for the .alert below this
                                    .fileImporter(
                                        isPresented: $isMovingFileImporterPresented,
                                        allowedContentTypes: [.folder],
                                        allowsMultipleSelection: false
                                    ) { result in
                                        switch result {
                                        case .success(let success):
                                            guard let newLocation = success.first else { return }

                                            Task { @MainActor in
                                                do {
                                                    try await game.move(to: newLocation)
                                                } catch {
                                                    movingError = error
                                                    isMovingErrorAlertPresented = true
                                                }
                                            }
                                        case .failure(let failure):
                                            movingError = failure
                                            isMovingErrorAlertPresented = true
                                        }
                                    }
                                    .alert("Unable to move \"\(game.title)\".",
                                           isPresented: $isMovingErrorAlertPresented,
                                           presenting: movingError) { _ in
                                        if #available(macOS 26.0, *) {
                                            Button("OK", role: .close) {
                                                isPresented = false
                                            }
                                        } else {
                                            Button("OK", role: .cancel) {
                                                isPresented = false
                                            }
                                        }
                                    } message: { error in
                                        Text(error?.localizedDescription ?? "Unknown error.")
                                    }
                                }
                            }

                            // MARK: View location in Finder
                            if case .installed(let location, _) = game.installationState {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text("Location", comment: "Game Location")
                                        Text(location.prettyPath)
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer()

                                    Button("Show in Finder") {
                                        NSWorkspace.shared.activateFileViewerSelecting([location])
                                    }
                                }
                            }
                        }

                        // MARK: - Container Settings Section
                        if case .installed(_, let platform) = game.installationState, case .windows = platform {
                            Section("Container Settings", isExpanded: $isContainerSectionExpanded) {
                                ContainerSettingsView(selectedContainerURL: $game.containerURL,
                                                      withPicker: true)
                            }
                        }
                    }
                    .formStyle(.grouped)
                }
            }
        }
        .ignoresSafeArea(edges: .top)
        // keep an argument that was typed but not submitted with Return (upstream #270)
        .onDisappear(perform: submitLaunchArgument)

        bottomBar
    }
}

extension GameSettingsView {
    /// Most of the main window, but never smaller than the old fixed 700x380.
    @MainActor static var preferredSheetSize: CGSize {
        let window = NSApp.keyWindow ?? NSApp.mainWindow
        let available = window?.contentLayoutRect.size ?? CGSize(width: 850, height: 600)
        return CGSize(width: max(700, (available.width * 0.85).rounded()),
                      height: max(380, (available.height * 0.85).rounded()))
    }
}

private extension GameSettingsView {
    func submitLaunchArgument() {
        let cleanedArgument = typingArgument
            .trimmingCharacters(in: .illegalCharacters)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // split parsed tokens from cleanedArgument
        var w = wordexp_t() // swiftlint:disable:this identifier_name
        defer { wordfree(&w) }

        // verify success through exit code
        guard Darwin.wordexp(cleanedArgument, &w, 0) == 0 else { return }

        let splitArguments: [String] = (0..<Int(w.we_wordc))
            .compactMap({ String(cString: w.we_wordv[$0]!) })

        if !cleanedArgument.isEmpty,
           !game.launchArguments.contains(typingArgument) {
            game.launchArguments += splitArguments
            typingArgument = .init()
        }
    }
}

private extension GameSettingsView {
    var bottomBar: some View {
        HStack {
            if case .installed(_, let platform) = game.installationState {
                SubscriptedTextView(platform.description)
            }
            GameCard.SubscriptedInfoView(game: $game)
            
            Spacer()

            Button("Close") { isPresented = false }
                .buttonStyle(.borderedProminent)
        }
        .padding()
    }
    
    func setDiscordPresence() {
        discordRPC.setPresence({
            var presence: RichPresence = .init()
            presence.details = "Configuring \"\(game.title)\""
            presence.state = "Configuring \(game.title)"
            presence.timestamps.start = .now
            presence.assets.largeImage = "macos_512x512_2x"
            return presence
        }())
    }
}

extension GameSettingsView {
    struct ArgumentItem: View {
        @Binding var game: Game
        @Binding var launchArguments: [String]
        var argument: String
        
        @State var isHoveringOverArgument: Bool = false
        
        var body: some View {
            HStack {
                Text(argument)
                    .monospaced()
                    .foregroundStyle(isHoveringOverArgument ? .red : .secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
            }
            .background(in: .capsule)
            .backgroundStyle(.quinary)
            .onHover { hovering in
                withAnimation { isHoveringOverArgument = hovering }
            }
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.3)) {
                    launchArguments.removeAll(where: { $0 == argument })
                    if launchArguments.isEmpty { // FIXME: for `.onChange` not firing when args become empty
                        game.launchArguments = .init()
                    }
                }
            }
        }
    }
    
    struct ThumbnailURLChangeView: View {
        @Binding var game: Game
        @Binding var isPresented: Bool

        @State private var isImageEmpty: Bool = true
        @State private var imageRefreshFlag: Bool = false
        
        func modifyThumbnailURL() {
            Task {
                await MainActor.run {
                    isPresented = false
                }
            }
        }
        
        var body: some View {
            HStack {
                GameImageCard(game: game, url: game.verticalImageURL, isImageEmpty: $isImageEmpty)
                    .aspectRatio(3/4, contentMode: .fill)
                
                VStack {
                    Form {
                        VStack(alignment: .leading) {
                            GameCard.ImageURLModifierView(game: $game, imageURL: $game._verticalImageURL)
                        }
                    }
                    .formStyle(.grouped)
                    
                    HStack {
                        Button("Close", action: { isPresented = false })
                        
                        Spacer()
                        
                        Button("Done", action: { modifyThumbnailURL() })
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
    }
}

/// A container setting this game can override. Stored as the game's own environment variables, which
/// `Game.launchEnvironment` already puts on top of the container's.
enum GameSettingOverride {
    case performanceHUD
    case avx2

    enum Choice: Hashable { case containerDefault, on, off }

    /// Each variable and its on/off values.
    nonisolated var variables: [(key: String, on: String, off: String)] {
        switch self {
        // Metal HUD for D3DMetal and native games, DXVK's own HUD when the container uses DXVK
        case .performanceHUD: [("MTL_HUD_ENABLED", "1", "0"), ("DXVK_HUD", "full", "0")]
        case .avx2:           [("ROSETTA_ADVERTISE_AVX", "1", "0")]
        }
    }

    nonisolated func choice(in environment: [String: String]) -> Choice {
        guard let first = variables.first, let value = environment[first.key] else { return .containerDefault }
        return value == first.on ? .on : .off
    }

    nonisolated func apply(_ choice: Choice, to environment: inout [String: String]) {
        for variable in variables {
            switch choice {
            case .containerDefault: environment.removeValue(forKey: variable.key)
            case .on:               environment[variable.key] = variable.on
            case .off:              environment[variable.key] = variable.off
            }
        }
    }
}

struct GameOverridePicker: View {
    let title: LocalizedStringKey
    @Binding var game: Game
    let setting: GameSettingOverride

    var body: some View {
        Picker(title, selection: Binding(
            get: { setting.choice(in: game.environmentVariables) },
            set: { setting.apply($0, to: &game.environmentVariables) }
        )) {
            Text("Container Default").tag(GameSettingOverride.Choice.containerDefault)
            Text("On").tag(GameSettingOverride.Choice.on)
            Text("Off").tag(GameSettingOverride.Choice.off)
        }
    }
}

/// This game's recent launch logs (see `GameLaunchLog`).
struct LaunchLogsView: View {
    let gameID: String
    @State private var logs: [URL] = []

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text("Launch Logs")
                Text(logs.first.map { "Last: \($0.deletingPathExtension().lastPathComponent) · \(logs.count) kept" }
                     ?? String(localized: "None yet. A log is written each time the game is launched."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let latest = logs.first {
                Button("Open Latest") { NSWorkspace.shared.open(latest) }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([latest]) }
            }
        }
        .task { logs = GameLaunchLog.logs(forGameID: gameID) }
    }
}

/// Per-game environment variables, entered as `KEY=VALUE`. `WINEDLLOVERRIDES=...` is how DLL overrides
/// are set; it's combined with the container's own overrides at launch.
struct EnvironmentVariablesEditor: View {
    @Binding var game: Game
    @State private var entry: String = .init()

    /// `KEY=VALUE`, with optional `export ` and quotes, as people paste them from guides.
    nonisolated static func parse(_ text: String) -> (key: String, value: String)? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("export ") { text = String(text.dropFirst("export ".count)).trimmingCharacters(in: .whitespaces) }
        guard let equals = text.firstIndex(of: "=") else { return nil }
        let key = text[..<equals].trimmingCharacters(in: .whitespaces)
        var value = text[text.index(after: equals)...].trimmingCharacters(in: .whitespaces)
        if value.count >= 2, let first = value.first, first == value.last, first == "\"" || first == "'" {
            value = String(value.dropFirst().dropLast())
        }
        // POSIX names: letters, digits, underscore, not starting with a digit
        guard let head = key.first, head.isLetter || head == "_",
              key.allSatisfy({ ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "_" }) else { return nil }
        return (key, value)
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text("Environment Variables")
                if game.environmentVariables.isEmpty {
                    Text("For example SteamDeck=1, or WINEDLLOVERRIDES=dinput8=n,b")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView(.horizontal) {
                        HStack {
                            ForEach(game.environmentVariables.sorted(by: { $0.key < $1.key }), id: \.key) { key, value in
                                Text("\(key)=\(value)")
                                    .monospaced()
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(in: .capsule)
                                    .backgroundStyle(.quinary)
                                    .help("Click to remove")
                                    .onTapGesture {
                                        withAnimation { _ = game.environmentVariables.removeValue(forKey: key) }
                                    }
                            }
                        }
                    }
                    .scrollIndicators(.never)
                }
            }

            Spacer()

            TextField("", text: $entry, prompt: Text("KEY=VALUE"))
                .onSubmit(submit)
                .onDisappear(perform: submit)
            if Self.parse(entry) != nil {
                Button("", systemImage: "return", action: submit)
                    .buttonStyle(.plain)
            }
        }
    }

    private func submit() {
        guard let (key, value) = Self.parse(entry) else { return }
        withAnimation { game.environmentVariables[key] = value }
        entry = .init()
    }
}

#Preview {
    GameSettingsView(game: .constant(placeholderGame(type: Game.self)), isPresented: .constant(true))
        .environmentObject(NetworkMonitor.shared)
}
