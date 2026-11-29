//
//  EpicSignInPageTests.swift
//  MythicTests
//

import Foundation
import Testing
@testable import Mythic

struct EpicSignInPageTests {
    /// What https://legendary.gl/epiclogin redirected to when this was written (checked with curl).
    static let legendaryRedirect = URL(string: "https://www.epicgames.com/id/login?redirectUrl=https%3A//www.epicgames.com/id/api/redirect%3FclientId%3D34a02cf8f4414e29b15921876da36f9a%26responseType%3Dcode")!

    static func redirectURL(of url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "redirectUrl" })?.value
    }

    @Test func signInURLMatchesLegendary() {
        let ours = EpicInterceptorWebView.signInURL
        #expect(ours.host() == Self.legendaryRedirect.host())
        #expect(ours.path() == Self.legendaryRedirect.path())
        #expect(Self.redirectURL(of: ours) == Self.redirectURL(of: Self.legendaryRedirect))
    }

    @Test(arguments: [
        ("https://www.epicgames.com/id/api/redirect?clientId=34a02cf8f4414e29b15921876da36f9a&responseType=code", true),
        ("https://www.epicgames.com/id/login?redirectUrl=x", false),
        ("https://www.epicgames.com/id/login/mfa", false),
        ("https://accounts.google.com/id/api/redirect", false),
        ("https://evil-epicgames.com.example/id/api/redirect", false),
        ("https://evilepicgames.com/id/api/redirect", false)
    ])
    func onlyTheRedirectPageIsParsed(url: String, expected: Bool) {
        #expect(EpicInterceptorWebView.isRedirectEndpoint(URL(string: url)) == expected)
    }
}
