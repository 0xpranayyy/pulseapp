import MetricKit
import PulseCore
import SwiftUI

/// Finds out from iOS when Pulse crashed, froze or was closed for using too
/// much memory, and asks before sending anything.
///
/// Nothing leaves the phone until someone taps "Send report", or turns on
/// "Send crash reports" in Settings. What goes is `CrashReport`: where the
/// app stopped, its version and the kind of phone.
@MainActor
@Observable
final class CrashReports {
    /// Waiting for a decision, newest last. Kept on the phone.
    private(set) var waiting: [CrashReport] = []
    /// Send without asking.
    var sendsAlways: Bool {
        didSet {
            defaults.set(sendsAlways, forKey: "pulse.crashReports")
            if sendsAlways { send() }
        }
    }

    /// The question is worth asking for a crash, not for a short freeze.
    var shouldAsk: Bool { !sendsAlways && waiting.contains { $0.kind == .crash } }

    @ObservationIgnored private let relay: URL?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var listener: CrashListener?
    @ObservationIgnored private var isSending = false
    /// Agreed to, and not through yet: offline, say. Tried again next launch.
    @ObservationIgnored private var outbox: [CrashReport] = []

    init(relay: URL?, defaults: UserDefaults = .standard) {
        self.relay = relay
        self.defaults = defaults
        sendsAlways = defaults.bool(forKey: "pulse.crashReports")
        waiting = Self.stored(Self.key, in: defaults)
        outbox = Self.stored(Self.outboxKey, in: defaults)
        #if DEBUG
        if ScreenshotRoute.is("crash-note") {
            waiting = [CrashReport(kind: .crash, version: "1.0", build: "48", os: "iOS", device: "iPhone", reason: "SIGTRAP")]
            sendsAlways = false
        }
        if ScreenshotRoute.current != nil { return }
        #endif
        // Without a relay there is nowhere to send one, so nothing is kept.
        guard relay != nil else { return }
        let listener = CrashListener { [weak self] reports in
            Task { @MainActor in self?.add(reports) }
        }
        self.listener = listener
        MXMetricManager.shared.add(listener)
        if sendsAlways { send() } else { deliver() }
    }

    private static func stored(_ key: String, in defaults: UserDefaults) -> [CrashReport] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([CrashReport].self, from: $0) } ?? []
    }

    private static let outboxKey = "pulse.crashReports.outbox"
    private static let key = "pulse.crashReports.waiting"
    private static let most = 10

    private func add(_ reports: [CrashReport]) {
        waiting = Array((waiting + reports).suffix(Self.most))
        save()
        if sendsAlways { send() }
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(waiting), forKey: Self.key)
        defaults.set(try? JSONEncoder().encode(outbox), forKey: Self.outboxKey)
    }

    func discard() {
        waiting = []
        save()
    }

    /// Sends everything that's waiting.
    func send() {
        outbox = Array((outbox + waiting).suffix(Self.most))
        waiting = []
        save()
        deliver()
    }

    private func deliver() {
        guard let relay, !isSending, !outbox.isEmpty else { return }
        let batch = outbox
        isSending = true
        Task {
            var done = 0
            for report in batch {
                guard let request = report.request(relay: relay) else { done += 1; continue }
                let answer = try? await NetworkCache.privateSession.data(for: request)
                let status = (answer?.1 as? HTTPURLResponse)?.statusCode ?? 0
                // Taken, or refused for good. Anything else waits its turn.
                guard (200..<300).contains(status) || status == 400 || status == 413 else { break }
                done += 1
            }
            isSending = false
            // By value: reports agreed to meanwhile may have moved the rest.
            for report in batch.prefix(done) {
                if let place = outbox.firstIndex(of: report) { outbox.remove(at: place) }
            }
            save()
            // Everything went, so go on with whatever arrived meanwhile.
            if done == batch.count { deliver() }
        }
    }
}

/// iOS calls this on a thread of its own, so it belongs to no actor.
private final class CrashListener: NSObject, MXMetricManagerSubscriber {
    private let found: @Sendable ([CrashReport]) -> Void

    init(found: @escaping @Sendable ([CrashReport]) -> Void) {
        self.found = found
        super.init()
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let reports = payloads.flatMap { payload in
            (payload.crashDiagnostics ?? []).compactMap { CrashReport(kind: .crash, metricKit: $0.jsonRepresentation()) }
                + (payload.hangDiagnostics ?? []).compactMap { CrashReport(kind: .hang, metricKit: $0.jsonRepresentation()) }
        }
        if !reports.isEmpty { found(reports) }
    }

    /// Once a day. iOS leaves no crash log when it closes an app for using
    /// too much memory; this count is the only trace.
    func didReceive(_ payloads: [MXMetricPayload]) {
        let reports = payloads.compactMap { payload -> CrashReport? in
            guard let exits = payload.applicationExitMetrics?.foregroundExitData,
                  exits.cumulativeMemoryResourceLimitExitCount > 0, let meta = payload.metaData else { return nil }
            return CrashReport(kind: .memory, version: payload.latestApplicationVersion,
                               build: meta.applicationBuildVersion, os: meta.osVersion, device: meta.deviceType,
                               reason: "\(exits.cumulativeMemoryResourceLimitExitCount) in a day")
        }
        if !reports.isEmpty { found(reports) }
    }
}

/// "Pulse stopped last time": a small card with the choice, once.
struct CrashNote: View {
    let send: () -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.Space.m) {
            VStack(alignment: .leading, spacing: Layout.Space.xs) {
                Text("Pulse stopped last time")
                    .font(Typography.subheadlineMedium)
                    .foregroundStyle(Brand.ink)
                Text("Send a report so we can fix it? It has no name, account or wallet in it.")
                    .font(Typography.footnote)
                    .foregroundStyle(Brand.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Layout.Space.s) { buttons }
                VStack(alignment: .leading, spacing: Layout.Space.s) { buttons }
            }
        }
        .padding(Layout.Space.l)
        .frame(maxWidth: 460, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: Layout.Radius.medium))
        .padding(.horizontal, Layout.Space.m)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, dismiss)
    }

    @ViewBuilder private var buttons: some View {
        Button("Send report", action: send)
            .buttonStyle(.pill(.primary))
        Button("Not now", action: dismiss)
            .buttonStyle(.text)
    }
}
