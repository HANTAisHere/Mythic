//
//  WineDiagnosis.swift
//  Mythic
//

// Copyright © 2023-2026 zenfty

import Foundation

/// Turns the Wine errors behind most "the game won't start" reports into something a person can act on.
struct WineDiagnosis: Equatable, Hashable, Sendable {
    enum Kind: Equatable, Hashable, Sendable {
        case missingLibrary(dll: String, neededBy: String?)
        case unimplementedFunction(dll: String, function: String)
        case crash(nullPointer: Bool)
        case needsSignedInSteamClient
        case missingDotNet
        case vulkanUnavailable
        case executableNotFound(String)
    }

    let kind: Kind
    /// The log line that matched.
    let evidence: String

    var title: String {
        switch kind {
        case .missingLibrary(let dll, _):
            String(localized: "A library the game needs is missing: \(dll).")
        case .unimplementedFunction(let dll, let function):
            String(localized: "The game uses \(dll) \(function), which this engine's Wine doesn't provide.")
        case .crash(let nullPointer):
            nullPointer
                ? String(localized: "The game crashed (it read from an empty memory address).")
                : String(localized: "The game crashed.")
        case .needsSignedInSteamClient:
            String(localized: "The game needs a signed-in Steam client to get an online ticket.")
        case .missingDotNet:
            String(localized: "The game needs the .NET runtime.")
        case .vulkanUnavailable:
            String(localized: "Vulkan couldn't start, so DXVK has nothing to draw with.")
        case .executableNotFound(let path):
            String(localized: "Wine couldn't find the program to run: \(path).")
        }
    }

    var suggestion: String {
        switch kind {
        case .missingLibrary(let dll, _):
            if let verb = winetricksVerb {
                String(localized: "Install \"\(verb)\" in the container's winetricks, then try again.")
            } else {
                String(localized: "Check the game's folder is complete (verify its files), or find which package provides \(dll).")
            }
        case .unimplementedFunction:
            // Wine's own copy of a Microsoft runtime lacks the function; Microsoft's real one has it
            if let verb = winetricksVerb {
                String(localized: "Install \"\(verb)\" in the container's winetricks (Microsoft's version has it), or try a newer engine.")
            } else {
                String(localized: "Try a newer engine for this container (container settings > Engine).")
            }
        case .crash(let nullPointer):
            nullPointer
                ? String(localized: "Often a missing dependency or an unsupported graphics path. Try toggling DXVK, or another Windows version, in the container's settings.")
                : String(localized: "Try toggling DXVK or changing the Windows version in the container's settings. The log has the details.")
        case .needsSignedInSteamClient:
            String(localized: "The Steam client can't run on these engines yet, so online features won't work. Offline or single-player modes may.")
        case .missingDotNet:
            String(localized: "Install \"dotnet48\" (or the version the game asks for) in the container's winetricks.")
        case .vulkanUnavailable:
            String(localized: "Turn DXVK off in the container's settings to use D3DMetal instead.")
        case .executableNotFound:
            String(localized: "The game may have moved, or its drive isn't connected. Check its location in the game's settings.")
        }
    }

    /// The winetricks verb that provides a missing library, when there's a well-known one.
    var winetricksVerb: String? {
        let dll: String
        switch kind {
        case .missingLibrary(let name, _), .unimplementedFunction(let name, _): dll = name
        default: return nil
        }
        let name = dll.lowercased()
        let table: [(prefixes: [String], verb: String)] = [
            (["msvcp140", "vcruntime140", "mfc140", "concrt140", "vcomp140", "vccorlib140"], "vcrun2022"),
            (["msvcp120", "msvcr120", "mfc120", "vcomp120"], "vcrun2013"),
            (["msvcp110", "msvcr110", "mfc110"], "vcrun2012"),
            (["msvcp100", "msvcr100", "mfc100"], "vcrun2010"),
            (["msvcp90", "msvcr90"], "vcrun2008"),
            (["d3dx9_"], "d3dx9"),
            (["d3dx10_"], "d3dx10"),
            (["d3dx11_"], "d3dx11_43"),
            (["d3dcompiler_47"], "d3dcompiler_47"),
            (["d3dcompiler_43"], "d3dcompiler_43"),
            (["xinput1_"], "xinput"),
            (["xaudio2_", "x3daudio1_", "xapofx1_"], "xact"),
            (["physxloader", "physxcore", "physx3"], "physx"),
            (["mscoree"], "dotnet48"),
            (["openal32"], "openal"),
            (["vulkan-1"], "vulkan")
        ]
        return table.first { entry in entry.prefixes.contains { name.hasPrefix($0) } }?.verb
    }

    // MARK: - Reading a log

    /// Everything recognised in `log`, most useful first, without duplicates.
    static func diagnose(_ log: String) -> [WineDiagnosis] {
        var found: [WineDiagnosis] = []
        func add(_ kind: Kind, _ line: Substring) {
            guard !found.contains(where: { $0.kind == kind }) else { return }
            found.append(.init(kind: kind, evidence: String(line.prefix(300))))
        }

        for line in log.split(whereSeparator: \.isNewline) {
            // err:module:import_dll Library MSVCP140.dll (which is needed by L"C:\\...\\Game.exe") not found
            if let match = line.firstMatch(of: /import_dll Library (\S+?\.dll) \(which is needed by L"(.*?)"\) not found/.ignoresCase()) {
                add(.missingLibrary(dll: String(match.1), neededBy: String(match.2).replacingOccurrences(of: "\\\\", with: "\\")), line)
            } else if let match = line.firstMatch(of: /import_dll Library (\S+?\.dll) not found/.ignoresCase()) {
                add(.missingLibrary(dll: String(match.1), neededBy: nil), line)
            }
            // wine: Call from 0x7b012345 to unimplemented function api-ms-win-core.dll.Something, aborting
            if let match = line.firstMatch(of: /unimplemented function ([\w.\-]+?\.dll)\.(\w+)/.ignoresCase()) {
                add(.unimplementedFunction(dll: String(match.1), function: String(match.2)), line)
            }
            if line.contains("page fault on") {
                // Wine prints the address without 0x: "write access to 0000000000000000 at address ..."
                let nullPointer = line.firstMatch(of: /access to (0x)?0+(\s|$)/) != nil
                add(.crash(nullPointer: nullPointer), line)
            } else if line.contains("Unhandled exception") || line.contains("Unhandled page fault") {
                add(.crash(nullPointer: false), line)
            }
            if line.contains("ConnectLoginNoEAS") || line.contains("platform OSS giving an empty auth token")
                || line.contains("SteamAPI_Init() failed") || line.contains("[S_API FAIL] SteamAPI_Init") {
                add(.needsSignedInSteamClient, line)
            }
            if line.contains("Wine Mono is not installed") || line.contains("mscoree:") && line.contains("not installed") {
                add(.missingDotNet, line)
            }
            if line.contains("vkCreateInstance failed") || line.contains("Failed to create Vulkan instance")
                || line.contains("err:vulkan") && line.contains("No") && line.contains("ICD") {
                add(.vulkanUnavailable, line)
            }
            // wine: cannot find L"C:\\Games\\Missing.exe"
            if let match = line.firstMatch(of: /wine: cannot find L?"(.+?)"/) {
                add(.executableNotFound(String(match.1).replacingOccurrences(of: "\\\\", with: "\\")), line)
            }
        }

        // the cause before the consequence: a missing library is why it crashed, not the other way round
        func rank(_ kind: Kind) -> Int {
            switch kind {
            case .executableNotFound: 0
            case .missingLibrary: 1
            case .missingDotNet: 2
            case .unimplementedFunction: 3
            case .needsSignedInSteamClient: 4
            case .vulkanUnavailable: 5
            case .crash: 6
            }
        }
        return found.enumerated()
            .sorted { (rank($0.element.kind), $0.offset) < (rank($1.element.kind), $1.offset) }
            .map(\.element)
    }
}
