//
//  WineDiagnosisTests.swift
//  MythicTests
//

import Foundation
import Testing
@testable import Mythic

struct WineDiagnosisTests {
    @Test(arguments: [
        ("MSVCP140.dll", "vcrun2022"), ("VCRUNTIME140_1.dll", "vcrun2022"), ("msvcr120.dll", "vcrun2013"),
        ("d3dx9_43.dll", "d3dx9"), ("d3dcompiler_47.dll", "d3dcompiler_47"), ("XAudio2_7.dll", "xact"),
        ("PhysXLoader.dll", "physx")
    ])
    func missingLibraryMapsToWinetricks(dll: String, verb: String) {
        let log = #"0024:err:module:import_dll Library \#(dll) (which is needed by L"C:\\Games\\Game.exe") not found"#
        let diagnosis = WineDiagnosis.diagnose(log).first
        #expect(diagnosis?.kind == .missingLibrary(dll: dll, neededBy: #"C:\Games\Game.exe"#))
        #expect(diagnosis?.winetricksVerb == verb)
    }

    @Test func unknownLibraryHasNoVerb() {
        let log = #"err:module:import_dll Library steam_api64.dll (which is needed by L"C:\\G\\g.exe") not found"#
        #expect(WineDiagnosis.diagnose(log).first?.winetricksVerb == nil)
    }

    @Test func causeComesBeforeTheCrash() {
        let log = """
            wine: Unhandled page fault on read access to 0000000000000000 at address 0000000140001234
            0024:err:module:import_dll Library MSVCP140.dll (which is needed by L"C:\\\\G\\\\g.exe") not found
            """
        #expect(WineDiagnosis.diagnose(log).map(\.kind.isMissingLibrary) == [true, false])
    }

    @Test(arguments: [
        "wine: Call from 00006FFFFFC0A5F4 to unimplemented function api-ms-win-core-path-l1-1-0.dll.PathAllocCombine, aborting",
        "LogOnline: Warning: ConnectLoginNoEAS() failed due to the platform OSS giving an empty auth token",
        "[S_API FAIL] SteamAPI_Init() failed; SteamAPI_IsSteamRunning() failed.",
        "err:mscoree:CLRRuntimeInfo_GetRuntimeHost Wine Mono is not installed",
        #"wine: cannot find L"C:\\Games\\Missing.exe""#
    ])
    func recognisesOtherCauses(line: String) {
        #expect(!WineDiagnosis.diagnose(line).isEmpty, "\(line)")
    }

    @Test func noiseIsNotDiagnosed() {
        let log = """
            0024:fixme:ntdll:NtQuerySystemInformation info_class SYSTEM_PERFORMANCE_INFORMATION
            0024:err:ole:CoGetClassObject class {xxx} not registered
            msync: up and running.
            """
        #expect(WineDiagnosis.diagnose(log).isEmpty)
    }

    // MARK: launch evaluation

    @Test func quickCleanExitIsNotAFailure() {
        // a launcher handing off to the game exits 0 at once
        #expect(LaunchFailedError.evaluate(title: "G", exitCode: 0, duration: 2, log: "", logURL: nil) == nil)
    }

    @Test func quickErrorExitIsAFailure() {
        let failure = LaunchFailedError.evaluate(title: "G", exitCode: 3, duration: 1, log: "", logURL: nil)
        #expect(failure?.closedImmediately == true)
        #expect(failure?.errorDescription?.contains("exit code 3") == true)
    }

    @Test func longSessionThatEndsNormallyIsNotAFailure() {
        #expect(LaunchFailedError.evaluate(title: "G", exitCode: 1, duration: 3600, log: "", logURL: nil) == nil)
    }

    @Test func crashAfterPlayingIsAFailure() {
        let failure = LaunchFailedError.evaluate(title: "G", exitCode: 5, duration: 600,
                                                 log: "wine: Unhandled page fault on write access to 0000000000000010",
                                                 logURL: nil)
        #expect(failure?.closedImmediately == false)
    }
}

extension WineDiagnosis.Kind {
    var isMissingLibrary: Bool { if case .missingLibrary = self { true } else { false } }
}

extension LaunchFailedError: Equatable {
    public static func == (lhs: LaunchFailedError, rhs: LaunchFailedError) -> Bool {
        lhs.title == rhs.title && lhs.exitCode == rhs.exitCode && lhs.diagnoses == rhs.diagnoses
    }
}

/// The same rules against real Wine 7.7 output from Tools/broken-programs (captured 2026-11-29 on Mythic
/// Engine 2.6.1; machine paths replaced).
struct RealWineLogTests {
    static func log(_ name: String) throws -> String {
        let url = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/Wine/\(name).log")
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test func missingLibrary() throws {
        let diagnosis = try #require(WineDiagnosis.diagnose(try Self.log("missing-dll")).first)
        guard case .missingLibrary(let dll, _) = diagnosis.kind else { Issue.record("\(diagnosis)"); return }
        #expect(dll.lowercased() == "physxloader.dll")
        #expect(diagnosis.winetricksVerb == "physx")
    }

    @Test func unimplementedFunctionInWinesOwnRuntime() throws {
        let diagnosis = try #require(WineDiagnosis.diagnose(try Self.log("unimplemented-function")).first)
        #expect(diagnosis.kind == .unimplementedFunction(dll: "msvcp140.dll", function: "MythicTestOnly_Missing"))
        #expect(diagnosis.winetricksVerb == "vcrun2022")
    }

    @Test func nullPointerCrash() throws {
        #expect(WineDiagnosis.diagnose(try Self.log("null-crash")).map(\.kind) == [.crash(nullPointer: true)])
    }

    @Test func silentExitHasNothingToSay() throws {
        #expect(WineDiagnosis.diagnose(try Self.log("quits-silently")).isEmpty)
    }
}
