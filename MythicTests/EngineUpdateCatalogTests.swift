//
//  EngineUpdateCatalogTests.swift
//  MythicTests
//

import Foundation
import SemanticVersion
import Testing
@testable import Mythic

/// Decodes the same shape as `https://dl.getmythic.app/engine/EngineUpdateStream.plist` (catalog 0.2.0).
struct EngineUpdateCatalogTests {
    static let fixture = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
        <key>version</key><string>0.2.0</string>
        <key>lastUpdated</key><date>2026-02-05T12:17:27Z</date>
        <key>channels</key>
        <array>
            <dict>
                <key>name</key><string>stable</string>
                <key>releases</key>
                <array>
                    <dict>
                        <key>version</key><string>2.6.1</string>
                        <key>releaseDate</key><date>2025-10-28T03:21:58Z</date>
                        <key>downloadURL</key><string>http://example.invalid/2.6.1/Engine.tar.xz</string>
                        <key>checksumURL</key><string>http://example.invalid/2.6.1/Engine.tar.xz.sha256</string>
                        <key>targetGPTKVersion</key><string>2.1.0</string>
                        <key>critical</key><true/>
                        <key>commitSHA</key><string>56f8b6bcdb31b0e2478ad265ae17fe9aca946e45</string>
                    </dict>
                    <dict>
                        <key>version</key><string>2.6.0</string>
                        <key>releaseDate</key><date>2025-04-24T11:38:00Z</date>
                        <key>downloadURL</key><string>http://example.invalid/2.6.0/Engine.tar.xz</string>
                        <key>targetGPTKVersion</key><string>2.0.0</string>
                        <key>critical</key><false/>
                        <key>commitSHA</key><string>56f8b6bcdb31b0e2478ad265ae17fe9aca946e45</string>
                    </dict>
                </array>
            </dict>
            <dict>
                <key>name</key><string>preview</string>
                <key>releases</key>
                <array>
                    <dict>
                        <key>version</key><string>3.0.0</string>
                        <key>releaseDate</key><date>2025-12-27T10:30:52Z</date>
                        <key>downloadURL</key><string>http://example.invalid/3.0.0/Engine.tar.xz</string>
                        <key>targetGPTKVersion</key><string>3.0.0</string>
                        <key>critical</key><true/>
                        <key>commitSHA</key><string>0e82717bba69bf8f5488cb74815eafabcd5b04e1</string>
                    </dict>
                </array>
            </dict>
        </array>
    </dict>
    </plist>
    """

    static func decode() throws -> Engine.UpdateCatalog {
        let decoder = PropertyListDecoder()
        decoder.semanticVersionDecodingStrategy = .semverString
        return try decoder.decode(Engine.UpdateCatalog.self, from: Data(fixture.utf8))
    }

    @Test func decodesCatalogVersionAndChannels() throws {
        let catalog = try Self.decode()

        #expect(catalog.version == Engine.UpdateCatalog.nativeVersion)
        #expect(catalog.channels.count == 2)
        #expect(catalog.channels[.stable]?.releases.count == 2)
        #expect(catalog.channels[.preview]?.releases.count == 1)
    }

    @Test func picksNewestRelease() throws {
        let catalog = try Self.decode()

        #expect(catalog.channels[.stable]?.latestCompatibleRelease?.version == SemanticVersion(2, 6, 1))
        #expect(catalog.channels[.preview]?.latestCompatibleRelease?.version == SemanticVersion(3, 0, 0))
    }
}
