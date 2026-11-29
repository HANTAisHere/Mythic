//
//  EpicWebAuthView.swift
//  Mythic
//
//  Created by zenfty on 11/10/24.
//

import SwiftUI
import WebKit
import SwiftyJSON
import OSLog

struct EpicWebAuthView: View {
    @ObservedObject var viewModel: EpicWebAuthViewModel
    
    @Bindable var gameListViewModel: GameListViewModel = .shared
    @Bindable var gameDataStore: GameDataStore = .shared

    @State private var isBlurred: Bool = false
    @State private var isWorking: Bool = false
    @State private var isSigninErrorPresented: Bool = false
    @State private var signInError: Error?
    @State private var authKey: String = .init()
    @State private var isBrowserSignInPresented: Bool = false

    var body: some View {
        EpicInterceptorWebView(viewModel: viewModel, isWebAuthViewBlurred: $isBlurred, completion: { authKey = $0 })
            .blur(radius: (isBlurred || isWorking) ? 30 : 0)
            .onChange(of: authKey, { handleAuthKeyChange($1) })
            .onAppear {
                viewModel.signInSuccess = false
                Task(priority: .userInitiated, operation: { try? await gameDataStore.refreshFromStorefronts() })
            }
            .onDisappear {
                authKey = .init()
                Task(priority: .userInitiated, operation: { try? await gameDataStore.refreshFromStorefronts() })
            }
            .alert(Legendary.SignInError().localizedDescription,
                   isPresented: $isSigninErrorPresented) {
                if #available(macOS 26.0, *) {
                    Button("OK", role: .close) {
                        isSigninErrorPresented = false
                    }
                } else {
                    Button("OK", role: .cancel) {
                        isSigninErrorPresented = false
                    }
                }
            } message: {
                Text(signInError?.localizedDescription ?? "An unknown error occurred.")
            }
            // the embedded view can't offer Keychain passwords or passkeys for google.com and other providers:
            // macOS only autofills credentials in an app for sites that list that app. A real browser can.
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Text("Want to use your saved passwords or passkeys?")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Sign In with Browser…") { isBrowserSignInPresented = true }
                }
                .font(.callout)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(.bar)
            }
            .sheet(isPresented: $isBrowserSignInPresented) {
                BrowserSignInSheet(isPresented: $isBrowserSignInPresented) { code in
                    authKey = code
                }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    if isWorking {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
            }
    }

    private func handleAuthKeyChange(_ newAuthKey: String) {
        guard !newAuthKey.isEmpty else { return }
        isWorking = true // no animation

        Task {
            do {
                try await Legendary.signIn(authKey: newAuthKey)
                viewModel.signInSuccess = true
                viewModel.closeSignInWindow()
            } catch {
                signInError = error
                isSigninErrorPresented = true
            }

            withAnimation { isWorking = false }
        }
    }
}

/// Sign in through the user's own browser, where Keychain, passkeys and every provider work, then paste
/// the result back. This is how Legendary itself signs in.
struct BrowserSignInSheet: View {
    @Binding var isPresented: Bool
    let completion: (String) -> Void

    @State private var pasted: String = .init()

    private var code: String? { Self.authorizationCode(from: pasted) }

    /// Accepts the whole page Epic shows after sign-in (`{"authorizationCode":"…", …}`) or just the code.
    nonisolated static func authorizationCode(from text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
           let data = String(text[start...end]).data(using: .utf8),
           let json = try? JSON(data: data) {
            return json["authorizationCode"].string.flatMap { $0.isEmpty ? nil : $0 }
        }
        let isBareCode = text.count >= 20 && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return isBareCode ? text : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sign In with Browser")
                .font(.title2.bold())

            Text("""
                1. Open the Epic Games sign-in page in your browser and sign in.
                2. You'll land on a page of text that contains "authorizationCode".
                3. Copy that whole page, or just the code, and paste it below.
                """)

            Button("Open Sign-In Page in Browser", systemImage: "safari") {
                NSWorkspace.shared.open(EpicInterceptorWebView.signInURL)
            }

            TextField("Paste the page or code here", text: $pasted, axis: .vertical)
                .lineLimit(3...6)
                .textFieldStyle(.roundedBorder)
                .monospaced()

            if !pasted.isEmpty && code == nil {
                Text("No authorization code found. If it says \"authorizationCode\":null, sign in again and paste the new page.")
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel") { isPresented = false }
                Button("Sign In") {
                    guard let code else { return }
                    isPresented = false
                    completion(code)
                }
                .buttonStyle(.borderedProminent)
                .disabled(code == nil)
            }
        }
        .padding()
        .frame(width: 520)
    }
}

final class EpicWebAuthViewModel: NSObject, ObservableObject, NSWindowDelegate, @unchecked Sendable {
    public static let shared = EpicWebAuthViewModel()
    @Published var signInSuccess = false

    // FIXME: nonfunctional
    @Published var isEpicSignInWindowVisible: Bool = false

    // Keep a strong reference to the sign-in window
    private var epicSignInWindow: NSWindow?

    private override init() {
        super.init()
    }

    @MainActor
    func showSignInWindow(reloadHostingView: Bool = true) {
        if let window = epicSignInWindow {
            if reloadHostingView {
                window.contentView = NSHostingView(rootView: EpicWebAuthView(viewModel: self))
            }
            window.makeKeyAndOrderFront(nil)
            isEpicSignInWindowVisible = window.isVisible
            return
        }

        guard !Legendary.isSignedIn else {
            Logger.app.warning("User is already signed in, skipping sign-in window")
            return
        }

        epicSignInWindow = NSWindow(
            contentRect: .init(x: 0, y: 0, width: 750, height: 500),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )

        epicSignInWindow?.identifier = .init("epic-signin")
        epicSignInWindow?.contentView = NSHostingView(rootView: EpicWebAuthView(viewModel: self))
        epicSignInWindow?.titlebarAndTextHidden = true
        epicSignInWindow?.center()
        epicSignInWindow?.makeKeyAndOrderFront(nil)
        epicSignInWindow?.isReleasedWhenClosed = false
        epicSignInWindow?.delegate = self
        isEpicSignInWindowVisible = epicSignInWindow?.isVisible ?? false

        NSApp.activate(ignoringOtherApps: true)
    }

    @MainActor
    func invokeSignInError(
        errorMessage: String = Legendary.SignInError().localizedDescription,
        errorDescription: String
    ) {
        guard let window = epicSignInWindow, window.isVisible else {
            Logger.app.warning("Sign-in window isn't visible, skipping error alert")
            return
        }

        let error = NSAlert()
        error.messageText = errorMessage
        error.informativeText = errorDescription
        error.addButton(withTitle: String(localized: "Close"))

        error.beginSheetModal(for: window) { response in
            if case .alertFirstButtonReturn = response {
                self.closeSignInWindow()
            }
        }
    }

    @MainActor
    func closeSignInWindow() {
        epicSignInWindow?.orderOut(nil)
        isEpicSignInWindowVisible = false
        epicSignInWindow = nil
    }

    func windowWillClose(_ notification: Notification) {
        closeSignInWindow()
    }
}

struct EpicInterceptorWebView: NSViewRepresentable {
    @ObservedObject var viewModel: EpicWebAuthViewModel
    @Binding var isWebAuthViewBlurred: Bool
    @CodableAppStorage("epicGamesWebDataStore") var epicGamesWebDataStore: UUID = .init()

    let completion: (String) -> Void

    /// Epic's sign-in page, returning to the redirect endpoint that shows the authorization code as JSON.
    /// This is where https://legendary.gl/epiclogin forwards to; loading it directly drops a hop.
    nonisolated static let signInURL = URL(string: "https://www.epicgames.com/id/login?redirectUrl=https%3A%2F%2Fwww.epicgames.com%2Fid%2Fapi%2Fredirect%3FclientId%3D34a02cf8f4414e29b15921876da36f9a%26responseType%3Dcode")!

    /// The page that carries the authorization code. Only this page is parsed.
    nonisolated static func isRedirectEndpoint(_ url: URL?) -> Bool {
        guard let url, let host = url.host() else { return false }
        return (host == "epicgames.com" || host.hasSuffix(".epicgames.com")) && url.path() == "/id/api/redirect"
    }

    class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let parent: EpicInterceptorWebView
        /// Reloads of the redirect page after it came back without a code (see `didFinish`).
        private var emptyCodeRetries = 0

        init(parent: EpicInterceptorWebView) {
            self.parent = parent
        }

        // "Sign in with Google/Xbox/PlayStation/Steam..." open a new window; with no UI delegate WebKit
        // silently drops it, so those buttons did nothing (upstream #259, #209). Keep it in this view.
        func webView(_ webView: WKWebView,
                     createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            if navigationAction.targetFrame == nil || navigationAction.targetFrame?.isMainFrame == false {
                webView.load(navigationAction.request)
            }
            return nil
        }

        // a failed load used to leave the window blank with no explanation (upstream #297)
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            reportLoadFailure(error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            reportLoadFailure(error)
        }

        private func reportLoadFailure(_ error: Error) {
            let error = error as NSError
            // cancelled loads are routine (redirects, a new navigation replacing this one)
            guard !(error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled),
                  !(error.domain == "WebKitErrorDomain" && error.code == 102) else { return } // frame load interrupted
            Logger.app.error("Epic sign-in page failed to load: \(error.localizedDescription)")
            parent.viewModel.invokeSignInError(
                errorMessage: String(localized: "Error accessing the Epic Games webpage."),
                errorDescription: error.localizedDescription
            )
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard EpicInterceptorWebView.isRedirectEndpoint(webView.url) else { return }

            webView.evaluateJavaScript("document.body.innerText") { result, error in
                guard error == nil else {
                    self.parent.isWebAuthViewBlurred = true // no animation

                    self.parent.viewModel.invokeSignInError(
                        errorMessage: String(localized: "Error accessing the Epic Games webpage."),
                        errorDescription: error?.localizedDescription ?? String(localized: "Unknown Error.")
                    )

                    withAnimation { self.parent.isWebAuthViewBlurred = false }
                    return
                }

                // WebKit may wrap JSON responses in its own viewer, so isolate the JSON object itself
                guard
                    let content = result as? String,
                    let start = content.firstIndex(of: "{"),
                    let end = content.lastIndex(of: "}"),
                    let data = String(content[start...end]).data(using: .utf8),
                    let json = try? JSON(data: data)
                else {
                    if let content = result as? String, content.contains("authorizationCode") {
                        Logger.app.error("Epic sign-in page returned an authorization code, but it couldn't be parsed.")
                    }
                    return
                }
                
                if let errorCode = json["errorCode"].string,
                   var error = json["message"].string {
                    self.parent.isWebAuthViewBlurred = true // no animation
                    
                    if errorCode == "errors.com.epicgames.oauth.corrective_action_required" {
                        error = String(localized: """
                            Please visit \(json["continuationUrl"].string ?? "the Epic Games signin page") on a normal web browser,
                            and then try signing in through Mythic again.
                            """)
                    }
                    
                    self.parent.viewModel.invokeSignInError(
                        errorMessage: Legendary.SignInError().localizedDescription,
                        errorDescription: error
                    )
                    
                    withAnimation { self.parent.isWebAuthViewBlurred = false }
                } else {
                    guard let code = json["authorizationCode"].string else {
                        // after two-factor sign-in Epic can serve this page before the session is ready,
                        // with "authorizationCode": null; asking again a moment later returns the code (upstream #221)
                        if self.emptyCodeRetries < 3 {
                            self.emptyCodeRetries += 1
                            Logger.app.info("Epic returned no authorization code; retrying (\(self.emptyCodeRetries)/3).")
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { webView.reload() }
                            return
                        }

                        self.parent.viewModel.invokeSignInError(
                            errorMessage: Legendary.SignInError().localizedDescription,
                            errorDescription: String(localized: """
                                The signin page did not return an authorization code.
                                Please attempt to sign in using your main web browser (e.g. Safari), Check your network settings, and try again.
                                """)
                        )

                        return
                    }

                    self.parent.completion(code)
                }
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()

        config.websiteDataStore = WKWebsiteDataStore(forIdentifier: epicGamesWebDataStore)

        // identify as Safari: some sign-in providers refuse pages from an unnamed embedded browser
        config.applicationNameForUserAgent = "Version/26.0 Safari/605.1.15"

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.load(URLRequest(url: Self.signInURL))
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        nsView.stopLoading()
        nsView.navigationDelegate = nil
        nsView.uiDelegate = nil
    }
}
