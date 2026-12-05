import Foundation

/// One word of the script: its normalized form plus where it sits in the original text.
struct ScriptWord {
    let norm: String
    let range: NSRange
}

enum Words {
    private static let regex = try! NSRegularExpression(pattern: "[\\p{L}\\p{N}'’]+")

    /// Very common words carry little evidence about *where* in a script someone is.
    static let stopwords: Set<String> = [
        "a", "an", "and", "or", "but", "so", "the", "of", "to", "in", "on", "at", "by", "for", "with", "from",
        "as", "is", "are", "was", "were", "be", "been", "it", "its", "this", "that", "these", "those", "there",
        "here", "i", "im", "me", "my", "we", "our", "you", "your", "they", "them", "their", "he", "she", "his",
        "her", "not", "no", "do", "does", "did", "have", "has", "had", "if", "then", "than", "can", "will",
        "just", "all", "what", "which", "who", "how", "one", "only", "also", "up", "out", "about", "into",
        "over", "more", "most", "very", "now", "like", "each", "every", "same", "s", "thats", "its",
    ]

    static func normalize(_ s: String) -> String {
        s.lowercased().filter { $0 != "'" && $0 != "’" }
    }

    static func tokenize(_ text: String) -> [ScriptWord] {
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap {
            let n = normalize(ns.substring(with: $0.range))
            return n.isEmpty ? nil : ScriptWord(norm: n, range: $0.range)
        }
    }

    static func split(_ text: String) -> [String] { tokenize(text).map(\.norm) }

    static func weight(_ w: String) -> Double { stopwords.contains(w) ? 0.25 : 1.0 }

    /// Loose equality that tolerates small recognition errors and plural/tense endings.
    static func similar(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let la = a.count, lb = b.count, m = min(la, lb)
        if m < 4 { return false }
        if a.hasPrefix(b) || b.hasPrefix(a) { return abs(la - lb) <= 3 }
        if abs(la - lb) > 2 { return false }
        let d = levenshtein(Array(a.utf8), Array(b.utf8))
        return m >= 7 ? d <= 2 : d <= 1
    }

    private static func levenshtein(_ a: [UInt8], _ b: [UInt8]) -> Int {
        var prev = Array(0...b.count), cur = prev
        for i in 1...a.count {
            cur[0] = i
            for j in 1...b.count {
                cur[j] = a[i - 1] == b[j - 1] ? prev[j - 1] : 1 + min(prev[j - 1], prev[j], cur[j - 1])
            }
            swap(&prev, &cur)
        }
        return prev[b.count]
    }
}

/// Cues are notes for the presenter, written as `$[Slide 3 - Results]`. They're shown
/// in the prompter but never read aloud, so they're left out of voice tracking.
enum Cues {
    static let marker = try! NSRegularExpression(pattern: "\\$\\[([^\\]]*)\\]")

    /// Removes the `$[` `]` markers. Returns the text to display and where the cues sit in it.
    static func parse(_ text: String) -> (display: String, cues: [NSRange]) {
        let ns = text as NSString
        var out = "", outLen = 0, last = 0
        var cues: [NSRange] = []
        for m in marker.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let before = ns.substring(with: NSRange(location: last, length: m.range.location - last))
            out += before
            outLen += (before as NSString).length
            let inner = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            cues.append(NSRange(location: outLen, length: (inner as NSString).length))
            out += inner
            outLen += (inner as NSString).length
            last = NSMaxRange(m.range)
        }
        out += ns.substring(from: last)
        return (out, cues)
    }

    /// The words that are meant to be spoken (positions are in the display text).
    static func spokenWords(display: String, cues: [NSRange]) -> [ScriptWord] {
        Words.tokenize(display).filter { w in !cues.contains { NSLocationInRange(w.range.location, $0) } }
    }

    static func spokenWordCount(_ text: String) -> Int {
        let (display, cues) = parse(text)
        return spokenWords(display: display, cues: cues).count
    }
}

/// Finds where in the script the speaker is, given the most recent words heard.
struct Aligner {
    let words: [String]
    private let weights: [Double]

    init(words: [String]) {
        self.words = words
        weights = words.map(Words.weight)
    }

    /// Returns the index of the script word that was just spoken, or nil if the
    /// recent speech doesn't line up with the script (tangent, noise, silence).
    func locate(tail: [String], current: Int) -> Int? {
        guard let last = tail.last, !words.isEmpty else { return nil }
        let n = tail.count
        let prefix = Array(tail.dropLast())
        func score(_ e: Int) -> Double { weightedLCS(prefix, max(0, e - 12), e) + weights[e] }

        // Very little context (e.g. right after the recognizer restarts): only creep forward.
        if n < 3 {
            let lo = max(0, current + 1), hi = min(words.count - 1, current + 4)
            guard lo <= hi else { return nil }
            for e in lo...hi where Words.similar(words[e], last) && weights[e] == 1 {
                return e
            }
            return nil
        }

        // Local search around the current position (normal reading, small skips, re-reads).
        let lo = max(0, current - 10), hi = min(words.count - 1, current + 60)
        var best: (e: Int, s: Double)?
        if lo <= hi {
            for e in lo...hi where Words.similar(words[e], last) {
                let raw = score(e)
                guard raw >= 2.0 else { continue }
                let d = e - current
                let s = raw - (d >= 0 ? 0.02 * Double(d) : 0.3 * Double(-d))
                if best == nil || s > best!.s { best = (e, s) }
            }
        }
        if let best { return best.e }

        // Global search (big jumps): needs strong, unambiguous evidence.
        guard n >= 5 else { return nil }
        var top: (e: Int, s: Double)?
        var second = 0.0
        for e in words.indices where (e < lo || e > hi) && Words.similar(words[e], last) {
            let s = score(e)
            if let t = top {
                if s > t.s {
                    if abs(t.e - e) > 3 { second = t.s }
                    top = (e, s)
                } else if s > second && abs(e - t.e) > 3 {
                    second = s
                }
            } else {
                top = (e, s)
            }
        }
        guard let t = top, t.s >= 4.0, t.s - second >= 1.5 else { return nil }
        return t.e
    }

    private func weightedLCS(_ a: [String], _ lo: Int, _ hi: Int) -> Double {
        guard !a.isEmpty, lo < hi else { return 0 }
        let m = hi - lo
        var prev = [Double](repeating: 0, count: m + 1), cur = prev
        for x in a {
            for j in 0..<m {
                let y = lo + j
                cur[j + 1] = Words.similar(x, words[y]) ? prev[j] + weights[y] : max(prev[j + 1], cur[j])
            }
            swap(&prev, &cur)
        }
        return prev[m]
    }
}

/// Turns raw alignments into a stable reading position: small moves are taken
/// at once, big jumps only after they're confirmed by continued reading.
struct Tracker {
    enum Update { case none, held, moved }

    let aligner: Aligner
    private(set) var matched = -1
    private var pending: Int?
    private var pendingCount = 0
    /// Word indices currently visible on screen. Jumps to text you can't see need far more evidence.
    var visible: ClosedRange<Int>?

    /// Consecutive confirming detections needed before a big move.
    static let confirmOnScreen = 5
    static let confirmOffScreen = 8

    init(words: [String]) { aligner = Aligner(words: words) }

    mutating func jump(to index: Int) {
        matched = index
        pending = nil
        pendingCount = 0
    }

    mutating func update(tail: [String]) -> Update {
        guard let e = aligner.locate(tail: tail, current: matched) else { return .none }
        let d = e - matched
        // Recognizers revise their last word or two; ignore tiny backward wobbles.
        if d <= 0 && d >= -5 {
            pending = nil
            pendingCount = 0
            return .held
        }
        // Normal reading (a few words at a time, allowing for dropped words).
        if d > 0 && d <= 6 {
            matched = e
            pending = nil
            pendingCount = 0
            return .moved
        }
        // Any bigger move (back, or skipping ahead) must be confirmed by continued reading
        // from the new spot: briefly if you can see it, for several words if you can't.
        if let p = pending, e > p, e - p <= 8 {
            pendingCount += 1
        } else {
            pendingCount = 1
        }
        pending = e
        let onScreen = visible?.contains(e) ?? true
        if pendingCount >= (onScreen ? Self.confirmOnScreen : Self.confirmOffScreen) {
            matched = e
            pending = nil
            pendingCount = 0
            return .moved
        }
        return .none
    }
}
