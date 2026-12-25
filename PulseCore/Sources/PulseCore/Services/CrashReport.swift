import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Where the app stopped, and on which kind of phone. Nothing about who was
/// using it: no name, account, wallet, market or amount.
public struct CrashReport: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case crash, hang, memory }

    public let kind: Kind
    public let version: String
    public let build: String
    public let os: String
    public let device: String
    public let reason: String
    /// "Pulse+1a2b": a binary, and how far into it the code was.
    public let frames: [String]

    /// Most lines of the stack worth sending.
    static let maxFrames = 40

    public init(kind: Kind, version: String, build: String, os: String, device: String, reason: String, frames: [String] = []) {
        self.kind = kind
        self.version = Self.only("0123456789.", version, 12)
        self.build = Self.only("0123456789.", build, 12)
        self.os = Self.only(Self.letters + " .()", os, 40)
        self.device = Self.only(Self.letters + ",", device, 24)
        self.reason = Self.only(Self.letters + " _.,:()-", reason, 80)
        self.frames = Array(frames.prefix(Self.maxFrames))
    }

    private static let letters = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
    private static func only(_ allowed: String, _ text: String, _ limit: Int) -> String {
        let set = Set(allowed)
        return String(text.filter(set.contains).prefix(limit))
    }

    /// Reads the JSON iOS describes a crash or freeze with (MetricKit's
    /// `jsonRepresentation()`). Only the fields above are taken from it: the
    /// message of an exception, which could quote anything, is left behind.
    public init?(kind: Kind, metricKit json: Data) {
        guard let diagnostic = try? JSONDecoder().decode(Diagnostic.self, from: json) else { return nil }
        let meta = diagnostic.diagnosticMetaData
        let signal = meta.signal?.value.map { Self.signals[$0] ?? "signal \($0)" }
        let reason = [signal, meta.terminationReason].compactMap { $0 }.joined(separator: ", ")
        let stacks = diagnostic.callStackTree?.callStacks ?? []
        let stack = stacks.first { $0.threadAttributed == true } ?? stacks.first
        var frames: [String] = []
        var next = stack?.callStackRootFrames?.first
        while let frame = next, frames.count < Self.maxFrames {
            if let offset = frame.offsetIntoBinaryTextSegment {
                let name = Self.only(Self.letters + " _.+-", frame.binaryName ?? "", 60)
                frames.append((name.isEmpty ? "unknown" : name) + "+" + String(offset, radix: 16))
            }
            next = frame.subFrames?.first
        }
        self.init(kind: kind, version: meta.appVersion ?? "", build: meta.appBuildVersion ?? "",
                  os: meta.osVersion ?? "", device: meta.deviceType ?? "", reason: reason, frames: frames)
        guard !version.isEmpty, !build.isEmpty, !os.isEmpty, !device.isEmpty else { return nil }
    }

    private static let signals = [4: "SIGILL", 5: "SIGTRAP", 6: "SIGABRT", 8: "SIGFPE", 9: "SIGKILL", 10: "SIGBUS", 11: "SIGSEGV"]

    private struct Diagnostic: Decodable {
        let diagnosticMetaData: Meta
        let callStackTree: Tree?
    }
    private struct Meta: Decodable {
        let appVersion, appBuildVersion, osVersion, deviceType, terminationReason: String?
        let signal: LenientInt?
    }
    private struct Tree: Decodable { let callStacks: [Stack]? }
    private struct Stack: Decodable {
        let threadAttributed: Bool?
        let callStackRootFrames: [Frame]?
    }
    private final class Frame: Decodable {
        let binaryName: String?
        let offsetIntoBinaryTextSegment: UInt64?
        let subFrames: [Frame]?
    }

    /// The request that sends it.
    public func request(relay: URL) -> URLRequest? {
        guard let body = try? JSONEncoder().encode(self) else { return nil }
        var request = URLRequest(url: relay.appendingPathComponent("reports"),
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return request
    }
}
