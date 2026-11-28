//
//  EpicUserDecodingTests.swift
//  MythicTests
//

import Foundation
import Testing
@testable import Mythic

/// `Legendary.isSignedIn` is true only if `user.json` decodes as `Legendary.User`.
/// Upstream issues #189/#256/#294 report being signed out right after signing in; PR #295 says newer
/// Epic tokens omit `device_id`. All values below are fake.
struct EpicUserDecodingTests {
    static func userJSON(includingDeviceID: Bool) -> Data {
        var fields: [String: Any] = [
            "access_token": "fake-access",
            "account_id": "0123456789abcdef",
            "acr": "urn:epic:loa:aal1",
            "app": "launcher",
            "auth_time": "2026-11-28T10:00:00.000Z",
            "client_id": "fake-client",
            "client_service": "launcher",
            "displayName": "TestUser",
            "expires_at": "2026-11-28T18:00:00.000Z",
            "expires_in": 28800,
            "in_app_id": "fake-in-app",
            "internal_client": true,
            "refresh_expires": 1_987_200,
            "refresh_expires_at": "2026-12-21T10:00:00.000Z",
            "refresh_token": "fake-refresh",
            "scope": [String](),
            "token_type": "bearer"
        ]
        if includingDeviceID { fields["device_id"] = "fake-device" }
        return try! JSONSerialization.data(withJSONObject: fields) // swiftlint:disable:this force_try
    }

    @Test func decodesWithDeviceID() throws {
        let user = try JSONDecoder().decode(Legendary.User.self, from: Self.userJSON(includingDeviceID: true))
        #expect(user.displayName == "TestUser")
        #expect(user.deviceID == "fake-device")
    }

    @Test func decodesWithoutDeviceID() throws {
        let user = try JSONDecoder().decode(Legendary.User.self, from: Self.userJSON(includingDeviceID: false))
        #expect(user.displayName == "TestUser")
        #expect(user.deviceID == nil)
    }

    @Test func reencodingOmitsMissingDeviceID() throws {
        let user = try JSONDecoder().decode(Legendary.User.self, from: Self.userJSON(includingDeviceID: false))
        let object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(user)) as? [String: Any]
        )
        #expect(object["device_id"] == nil, "device_id was written as null")
    }
}
