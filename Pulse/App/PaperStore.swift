import Foundation
import Observation
import PulseCore

/// Today's paper: printed once each morning on the phone, then kept, so it
/// reads the same at breakfast and at night, and works offline.
@MainActor
@Observable
final class PaperStore {
    private(set) var paper: DailyPaper?
    private(set) var problem: ScreenProblem?
    private(set) var isPrinting = false

    private let press: PaperPress
    private let file: URL
    private var lastTry = Date.distantPast

    init(gamma: GammaService, data: DataService, directory: URL? = nil) {
        press = PaperPress(gamma: gamma, data: data)
        let folder = directory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        file = folder.appendingPathComponent("pulse-paper.json")
        if let saved = try? Data(contentsOf: file),
           let edition = try? JSONDecoder().decode(DailyPaper.self, from: saved),
           edition.format == DailyPaper.currentFormat {
            paper = edition
        }
    }

    /// Today's edition, or nil while it is still to print.
    var today: DailyPaper? {
        guard let paper, paper.day == DailyPaper.day(for: Date()), paper.isWorthReading else { return nil }
        return paper
    }

    /// Still on its way, so Home holds its place. False once it failed, or
    /// printed too thin to be worth reading.
    var isExpected: Bool {
        today == nil && problem == nil && paper?.day != DailyPaper.day(for: Date())
    }

    /// Prints today's edition if it hasn't been. After a failure it waits a
    /// few minutes before trying by itself; `force` is the person asking.
    func printIfNeeded(force: Bool = false) async {
        guard today == nil, !isPrinting else { return }
        guard force || Date().timeIntervalSince(lastTry) > 300 else { return }
        lastTry = Date()
        isPrinting = true
        defer { isPrinting = false }
        do {
            let edition = try await press.print()
            paper = edition
            problem = nil
            if edition.isWorthReading, let data = try? JSONEncoder().encode(edition) {
                try? data.write(to: file, options: .atomic)
            }
        } catch is CancellationError {
            lastTry = .distantPast
        } catch {
            problem = ScreenProblem(error, fallback: "Today’s paper didn’t print. Try again in a moment.")
        }
    }
}
