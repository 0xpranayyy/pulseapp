import Foundation

/// Turns a market's own question into a newspaper headline.
///
/// Papers write "Trump to veto the bill": "to" plus the plain verb. That
/// needs no guess about tense or whether a name is singular, so the words
/// stay the market's own. "Will Trump veto the bill?" only loses "Will" and
/// gains "to". A question that doesn't have that shape is printed as it is.
public enum PaperHeadline {
    /// "Trump to veto the chip export bill", or nil when the question can't
    /// be turned safely.
    ///
    /// - Parameter dated: keep "by December 31, 2026" at the end. Leave it
    ///   out only where the page itself carries the date.
    public static func statement(_ question: String, dated: Bool = true, year: Int = thisYear) -> String? {
        var text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("Will "), text.hasSuffix("?") else { return nil }
        text = String(text.dropFirst(5).dropLast()).trimmingCharacters(in: .whitespaces)
        // Two sentences, or a question with a gap to fill in.
        guard !text.contains("?"), !text.contains("..."), !text.contains("…"), !text.contains("___") else { return nil }

        var words = text.split(separator: " ").map(String.init)
        guard words.count >= 3, !awkwardStarts.contains(words[0].lowercased()) else { return nil }
        guard let verb = words.indices.dropFirst().first(where: { index in
            verbs.contains(words[index]) && !leadsToNoun.contains(words[index - 1].lowercased())
        }) else { return nil }
        // "Will Trump and Xi meet or call" is two claims in one.
        guard verb < words.count - 1 || standalone.contains(words[verb]) else { return nil }
        words.insert("to", at: verb)
        var line = words.joined(separator: " ")

        // "The price of Bitcoin to be above" is "Bitcoin to be above".
        for lead in ["the price of ", "the "] where line.lowercased().hasPrefix(lead) {
            line = String(line.dropFirst(lead.count))
            break
        }
        line = dated ? shortDates(line, year: year) : undated(line)
        guard let first = line.first else { return nil }
        return first.uppercased() + line.dropFirst()
    }

    /// The statement, or the question itself.
    public static func line(_ question: String, dated: Bool = true) -> String {
        statement(question, dated: dated) ?? question.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Who or what the headline is about, so one page doesn't print five
    /// lines about Bitcoin.
    public static func subject(_ question: String) -> String {
        let line = line(question).lowercased()
        if let cut = line.range(of: " to ") { return String(line[..<cut.lowerBound]) }
        return line
    }

    /// Placeholders Polymarket lists before a name is known: "Person CP",
    /// "Another Team".
    public static func isPlaceholder(_ question: String) -> Bool {
        question.range(of: #"\b(Person|Player|Candidate|Company|Team|Option|Movie|Country) [A-Z]{1,2}\b"#,
                       options: .regularExpression) != nil
            || question.range(of: #"^Will (another|any other|someone else|other)\b"#,
                              options: [.regularExpression, .caseInsensitive]) != nil
    }

    // MARK: Dates

    public static var thisYear: Int { Calendar.current.component(.year, from: Date()) }

    private static let month = "(January|February|March|April|May|June|July|August|September|October|November|December)"

    /// "by December 31, 2026" becomes "by December 31".
    /// Only for this year: "by December 31, 2027" has to say so.
    static func shortDates(_ line: String, year: Int) -> String {
        // "from December 18 to December 25" reads best left alone.
        guard line.range(of: " from \(month) ", options: .regularExpression) == nil else { return line }
        return line.replacingOccurrences(of: "\\b\(month) (\\d{1,2}), \(year)$", with: "$1 $2", options: .regularExpression)
    }

    static func undated(_ line: String) -> String {
        let when = "(\(month)( \\d{1,2})?(,? \\d{4})?|\\d{4})"
        return line
            .replacingOccurrences(of: " after the \(month) \\d{4} meeting$", with: "", options: .regularExpression)
            .replacingOccurrences(
            of: " (by|before|on|in|through|at the end of|by the end of|by end of|end of) (the end of |end of )?\(when)$",
            with: "", options: .regularExpression)
    }

    // MARK: Words

    /// Plain verbs that open what a market asks about. Matched exactly as
    /// written, so "March" the month and "Hit" in a title don't count.
    private static let verbs: Set<String> = [
        "acquire", "agree", "announce", "approve", "attack", "attend", "ban", "be", "beat", "become", "begin",
        "buy", "call", "capture", "change", "close", "confirm", "cut", "declare", "decrease", "default", "deliver",
        "deploy", "die", "dip",
        "drop", "end", "endorse", "enter", "fall", "file", "finish", "fire", "gain", "get", "go", "gross", "have",
        "hit", "hold", "impose", "increase", "introduce", "invade", "join", "launch", "lead", "leave", "lose", "make",
        "meet", "merge", "move", "nominate", "open", "pardon", "pass", "pause", "play", "post", "qualify", "raise",
        "reach", "recognize", "release", "remain", "remove", "repeal", "replace", "resign", "return", "rise", "run",
        "say", "score", "sell", "send", "ship", "shut", "sign", "start", "stay", "step", "strike", "sue", "suspend",
        "take", "testify", "top", "trade", "unban", "veto", "visit", "vote", "win", "withdraw",
    ]
    /// Verbs that finish a sentence by themselves.
    private static let standalone: Set<String> = ["resign", "die", "default", "qualify", "testify", "merge", "meet"]
    /// After these, the next word is a thing, not an action: "the launch".
    private static let leadsToNoun: Set<String> = [
        "the", "a", "an", "of", "and", "or", "to", "for", "first", "next", "rate", "tax", "no", "any", "new",
    ]
    /// "There", "it" and "no" don't survive losing "Will".
    private static let awkwardStarts: Set<String> = ["there", "it", "no", "any", "anyone", "nobody", "either", "neither", "both"]
}
