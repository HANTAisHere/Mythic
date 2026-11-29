//
//  EngineCatalog.swift
//  Mythic
//

// Copyright © 2023-2026 zenfty

import Foundation

/// Wine builds Mythic can download and install, newest release first.
///
/// Every entry is an existing, maintained build published elsewhere (GitHub releases or upstream Mythic's
/// catalog); nothing here is a Wine fork of our own yet. Downloads are checked against the SHA-256 the
/// publisher gives.
enum EngineCatalog {
    struct Entry: Identifiable, Hashable, Sendable {
        let id: String
        let name: String
        let summary: String
        let source: Source
        /// Where Wine's `bin/` and `lib/` sit inside the unpacked archive.
        let wineRootInArchive: String
        let isRecommended: Bool
    }

    enum Source: Hashable, Sendable {
        /// The newest release in a GitHub repository with an asset named `<prefix>…<suffix>`.
        case gitHubRelease(repository: String, assetPrefix: String, assetSuffix: String)
        /// A channel of upstream Mythic's EngineUpdateStream.plist.
        case mythicCatalog(Engine.ReleaseChannel)
    }

    struct Release: Equatable, Sendable {
        let version: String
        let downloadURL: URL
        let size: Int64?
        /// Lowercase hex, when the publisher gives one.
        let sha256: String?
        let published: Date?
    }

    static let entries: [Entry] = [
        .init(id: "winecx-gptk",
              name: String(localized: "CrossOver-based Wine 11"),
              summary: String(localized: "Wine built from CodeWeavers' CrossOver sources, with DXMT and DXVK. Works with D3DMetal 4 from Apple's Game Porting Toolkit."),
              source: .gitHubRelease(repository: "dappermint/winecx-gptk", assetPrefix: "Libraries", assetSuffix: ".tar.gz"),
              wineRootInArchive: "Libraries/Wine",
              isRecommended: true),
        .init(id: "winehq-devel",
              name: String(localized: "WineHQ Development"),
              summary: String(localized: "The official WineHQ development build for macOS (Gcenx). Newest Wine, no D3DMetal or DXMT."),
              source: .gitHubRelease(repository: "Gcenx/macOS_Wine_builds", assetPrefix: "wine-devel-", assetSuffix: "-osx64.tar.xz"),
              wineRootInArchive: "Wine Devel.app/Contents/Resources/wine",
              isRecommended: false),
        .init(id: "winehq-staging",
              name: String(localized: "WineHQ Staging"),
              summary: String(localized: "WineHQ development plus the Wine Staging patch set (Gcenx)."),
              source: .gitHubRelease(repository: "Gcenx/macOS_Wine_builds", assetPrefix: "wine-staging-", assetSuffix: "-osx64.tar.xz"),
              wineRootInArchive: "Wine Staging.app/Contents/Resources/wine",
              isRecommended: false),
        .init(id: "mythic-preview",
              name: String(localized: "Mythic Engine Preview"),
              summary: String(localized: "Upstream Mythic's preview engine (Wine 9, CrossOver-derived), with D3DMetal 3."),
              source: .mythicCatalog(.preview),
              wineRootInArchive: "wine",
              isRecommended: false)
    ]

    struct NoReleaseError: LocalizedError {
        let entryName: String
        var errorDescription: String? { String(localized: "No downloadable release was found for \(entryName).") }
    }

    // MARK: - Finding the latest release

    static func latestRelease(for entry: Entry, session: URLSession = .shared) async throws -> Release {
        switch entry.source {
        case .gitHubRelease(let repository, let prefix, let suffix):
            var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases?per_page=10")!)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
            guard let release = try latestGitHubRelease(in: data, assetPrefix: prefix, assetSuffix: suffix) else {
                throw NoReleaseError(entryName: entry.name)
            }
            return release

        case .mythicCatalog(let channel):
            let catalog = try await Engine.retrieveUpdateCatalog()
            guard let release = catalog.channels[channel]?.latestCompatibleRelease,
                  let url = URL(string: release.downloadURL) else { throw NoReleaseError(entryName: entry.name) }
            return .init(version: release.version.description, downloadURL: url,
                         size: release.size.map(Int64.init), sha256: nil, published: release.releaseDate)
        }
    }

    /// The newest published (non-draft, non-prerelease) release carrying a matching asset, from the
    /// GitHub API's `/releases` response.
    static func latestGitHubRelease(in data: Data, assetPrefix: String, assetSuffix: String) throws -> Release? {
        struct APIRelease: Decodable {
            let tagName: String
            let draft: Bool
            let prerelease: Bool
            let publishedAt: Date?
            let assets: [APIAsset]
        }
        struct APIAsset: Decodable {
            let name: String
            let size: Int64
            let browserDownloadUrl: URL
            let digest: String?
        }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        let releases = try decoder.decode([APIRelease].self, from: data)

        for release in releases.sorted(by: { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) })
        where !release.draft && !release.prerelease {
            guard let asset = release.assets.first(where: { $0.name.hasPrefix(assetPrefix) && $0.name.hasSuffix(assetSuffix) })
            else { continue }
            // "sha256:<hex>"
            let sha256 = asset.digest.flatMap { digest -> String? in
                guard digest.lowercased().hasPrefix("sha256:") else { return nil }
                return String(digest.dropFirst("sha256:".count)).lowercased()
            }
            let version = asset.name.dropFirst(assetPrefix.count).dropLast(assetSuffix.count)
            return .init(version: version.isEmpty ? release.tagName : String(version),
                         downloadURL: asset.browserDownloadUrl, size: asset.size,
                         sha256: sha256, published: release.publishedAt)
        }
        return nil
    }
}
