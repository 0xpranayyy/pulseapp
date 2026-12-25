import XCTest
@testable import PulseCore

final class CrashReportTests: XCTestCase {
    private let json = Data(#"""
    {"version":"1.0.0","diagnosticMetaData":{"appVersion":"1.0","appBuildVersion":"48","osVersion":"iPhone OS 27.1 (24B74)",
     "deviceType":"iPhone17,1","regionFormat":"AE","signal":5,"exceptionType":6,"exceptionCode":1,
     "terminationReason":"Namespace SIGNAL, Code 5 Trace/BPT trap: 5","objectiveCexceptionReason":{"composedMessage":"secret 0xabc"}},
     "callStackTree":{"callStackPerThread":true,"callStacks":[
      {"threadAttributed":false,"callStackRootFrames":[{"binaryName":"libsystem_kernel.dylib","offsetIntoBinaryTextSegment":1}]},
      {"threadAttributed":true,"callStackRootFrames":[{"binaryUUID":"X","binaryName":"libswiftCore.dylib","offsetIntoBinaryTextSegment":7978,"sampleCount":1,
        "subFrames":[{"binaryName":"Pulse","offsetIntoBinaryTextSegment":662060,"address":4370000000}]}]}]}}
    """#.utf8)

    func testReadsTheThreadThatCrashed() throws {
        let report = try XCTUnwrap(CrashReport(kind: .crash, metricKit: json))
        XCTAssertEqual(report.frames, ["libswiftCore.dylib+1f2a", "Pulse+a1a2c"])
        XCTAssertEqual(report.build, "48")
        XCTAssertEqual(report.device, "iPhone17,1")
        XCTAssertTrue(report.reason.hasPrefix("SIGTRAP, Namespace SIGNAL"))
    }

    func testLeavesEverythingPersonalBehind() throws {
        let report = try XCTUnwrap(CrashReport(kind: .crash, metricKit: json))
        let request = try XCTUnwrap(report.request(relay: URL(string: "https://relay.test")!))
        let sent = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
        XCTAssertFalse(sent.contains("secret"))
        XCTAssertFalse(sent.contains("AE\""))
        XCTAssertEqual(request.url?.absoluteString, "https://relay.test/reports")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        let keys = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(sent.utf8)) as? [String: Any]).keys
        XCTAssertEqual(Set(keys), ["kind", "version", "build", "os", "device", "reason", "frames"])
    }

    func testRefusesWhatItCannotRead() {
        XCTAssertNil(CrashReport(kind: .crash, metricKit: Data("{}".utf8)))
        XCTAssertNil(CrashReport(kind: .hang, metricKit: Data(#"{"diagnosticMetaData":{}}"#.utf8)))
    }
}
