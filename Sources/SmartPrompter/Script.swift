import Foundation

/// One word of the script: its normalized form plus where it sits in the original text.
struct ScriptWord {
    let norm: String
    let range: NSRange
}

enum Words {
    private static let regex = try! NSRegularExpression(pattern: "[\\p{L}\\p{N}'’]+")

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

/// Finds where in the script the speaker is, given the most recent words heard.
struct Aligner {
    let words: [String]

    /// Returns the index of the script word that was just spoken, or nil if the
    /// recent speech doesn't line up with the script (tangent, noise, silence).
    func locate(tail: [String], current: Int) -> Int? {
        guard let last = tail.last, !words.isEmpty else { return nil }
        let n = tail.count
        let prefix = Array(tail.dropLast())
        func score(_ e: Int) -> Int { lcs(prefix, max(0, e - 12), e) + 1 }

        // Very little context (e.g. right after the recognizer restarts): only creep forward.
        if n < 3 {
            let lo = max(0, current + 1), hi = min(words.count - 1, current + 4)
            guard lo <= hi else { return nil }
            for e in lo...hi where Words.similar(words[e], last) {
                if n == 1 || score(e) == n { return e }
            }
            return nil
        }

        // Local search around the current position (handles normal reading, small skips, re-reads).
        let lo = max(0, current - 15), hi = min(words.count - 1, current + 60)
        var best: (e: Int, s: Double)?
        if lo <= hi {
            for e in lo...hi where Words.similar(words[e], last) {
                let raw = score(e)
                guard raw >= 3 else { continue }
                let d = e - current
                let s = Double(raw) - (d >= 0 ? 0.03 * Double(d) : 0.08 * Double(-d))
                if best == nil || s > best!.s { best = (e, s) }
            }
        }
        if let best { return best.e }

        // Global search (big jumps): needs strong, unambiguous evidence.
        guard n >= 5 else { return nil }
        var top: (e: Int, s: Int)?
        var second = 0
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
        guard let t = top, t.s >= 5, t.s > second else { return nil }
        return t.e
    }

    private func lcs(_ a: [String], _ lo: Int, _ hi: Int) -> Int {
        guard !a.isEmpty, lo < hi else { return 0 }
        let b = words[lo..<hi]
        var prev = [Int](repeating: 0, count: b.count + 1), cur = prev
        for x in a {
            for (j, y) in b.enumerated() {
                cur[j + 1] = Words.similar(x, y) ? prev[j] + 1 : max(prev[j + 1], cur[j])
            }
            swap(&prev, &cur)
        }
        return prev[b.count]
    }
}
