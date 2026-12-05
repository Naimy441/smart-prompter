import Combine
import Foundation

private func now() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

/// Critically damped spring: eases in and out, never snaps or overshoots.
func smoothDamp(_ current: Double, _ target: Double, _ velocity: inout Double, smoothTime: Double, dt: Double) -> Double {
    let omega = 2 / max(0.0001, smoothTime)
    let x = omega * dt
    let decay = 1 / (1 + x + 0.48 * x * x + 0.235 * x * x * x)
    let change = current - target
    let temp = (velocity + omega * change) * dt
    velocity = (velocity - omega * temp) * decay
    return target + (change + temp) * decay
}

/// Ties speech recognition to the script: tracks position, speaking rate and
/// whether the speaker is on script, and produces a smooth display position.
@MainActor
final class PrompterController: ObservableObject {
    enum Status: Equatable {
        case idle, starting, listening, following, paused, offScript, finished
        case error(String)
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var wpm = 0
    @Published private(set) var matchedIndex = -1
    /// The script as shown in the prompter (cue markers removed).
    @Published private(set) var text = ""
    private(set) var cueRanges: [NSRange] = []
    /// How long this script should take, if the user set a target.
    @Published var targetSeconds: Int?
    private var elapsedAccum: TimeInterval = 0
    private var runStart: TimeInterval?
    private var source = ""

    private(set) var words: [ScriptWord] = []
    /// Continuous word position of the reading point (index of the word being read).
    private(set) var displayPos: Double = 0

    private var tracker = Tracker(words: [])
    private let listener = SpeechListener()
    private var lastTail: [String] = []
    private var lastHeard: TimeInterval = 0
    private var lastMatch: TimeInterval = 0
    private var lastProgress: TimeInterval = 0
    private var history: [(t: TimeInterval, i: Int)] = []
    private var rate: Double = 2.5 // words per second

    var isRunning: Bool {
        switch status {
        case .idle, .error: false
        default: true
        }
    }

    private var isListening: Bool {
        [.listening, .following, .paused, .offScript, .finished].contains(status)
    }

    private var atEnd: Bool { !words.isEmpty && matchedIndex >= words.count - 1 }
    private var posVelocity: Double = 0

    init() {
        listener.onWords = { [weak self] words in
            MainActor.assumeIsolated { self?.handle(words) }
        }
        listener.onError = { [weak self] message in
            MainActor.assumeIsolated {
                self?.listener.stop()
                self?.status = .error(message)
            }
        }
    }

    func load(_ newText: String) {
        if newText != source {
            source = newText
            let parsed = Cues.parse(newText)
            cueRanges = parsed.cues
            text = parsed.display
            words = Cues.spokenWords(display: parsed.display, cues: parsed.cues)
            resetTimer()
            tracker = Tracker(words: words.map(\.norm))
            matchedIndex = -1
            displayPos = 0
            var seen = Set<String>()
            listener.contextual = Array(words.map(\.norm).filter { $0.count >= 5 && seen.insert($0).inserted }.prefix(100))
        }
    }

    func start() {
        guard !isRunning, !words.isEmpty else { return }
        status = .starting
        SpeechListener.requestPermissions { [weak self] err in
            MainActor.assumeIsolated {
                guard let self, self.status == .starting else { return }
                if let err { self.status = .error(err); return }
                do {
                    try self.listener.start()
                    let t = now()
                    self.lastHeard = t; self.lastMatch = t; self.lastProgress = t
                    self.lastTail = []
                    self.history = []
                    self.status = self.atEnd ? .finished : (self.matchedIndex >= 0 ? .following : .listening)
                } catch {
                    self.status = .error(error.localizedDescription)
                }
            }
        }
    }

    func stop() {
        pauseTimer()
        listener.stop()
        status = .idle
    }

    func toggle() { isRunning ? stop() : start() }

    /// Moves the reading position. `snap` places it there at once (used after a manual scroll,
    /// when the text is already where the reader wants it).
    func jump(to index: Int, snap: Bool = false) {
        guard !words.isEmpty else { return }
        let i = min(max(index, 0), words.count - 1)
        matchedIndex = i - 1
        tracker.jump(to: i - 1)
        if snap {
            displayPos = Double(i)
            posVelocity = 0
        }
        history = []
        lastTail = []
        let t = now()
        lastProgress = t; lastMatch = t
        if isListening { status = atEnd ? .finished : .following }
    }

    // MARK: Timer

    /// Reading time so far. Runs while you're reading (not before the first words, not after the end).
    var elapsed: TimeInterval { elapsedAccum + (runStart.map { now() - $0 } ?? 0) }
    var remainingWords: Int { max(0, words.count - (matchedIndex + 1)) }

    func resetTimer() {
        elapsedAccum = 0
        runStart = runStart == nil ? nil : now()
    }

    private func pauseTimer() {
        if let s = runStart { elapsedAccum += now() - s }
        runStart = nil
    }

    private func updateTimer() {
        let counting = [.following, .paused, .offScript].contains(status)
        if counting && runStart == nil { runStart = now() }
        if !counting && runStart != nil { pauseTimer() }
    }

    /// Word range currently on screen, reported by the prompter view.
    func setVisible(_ range: ClosedRange<Int>?) { tracker.visible = range }

    func nudge(_ delta: Int) { jump(to: matchedIndex + 1 + delta) }

    private func handle(_ heard: [String]) {
        let tail = Array(heard.suffix(8))
        guard tail != lastTail else { return }
        lastTail = tail
        let t = now()
        lastHeard = t
        let before = matchedIndex
        switch tracker.update(tail: tail) {
        case .none: return
        case .held: break
        case .moved:
            let e = tracker.matched
            if abs(e - before) > 12 || e < before { history = [] }
            history.append((t, e))
            history.removeAll { t - $0.t > 8 }
            if let first = history.first, t - first.t >= 2, e > first.i {
                rate = min(max(Double(e - first.i) / (t - first.t), 1), 4.5)
                let newWpm = Int((rate * 60).rounded())
                if abs(newWpm - wpm) >= 2 { wpm = newWpm }
            }
            matchedIndex = e
            lastProgress = t
        }
        lastMatch = t
        let s: Status = atEnd ? .finished : .following
        if status != s { status = s }
    }

    /// Called every frame by the prompter view.
    func tick(dt: Double) {
        updateTimer()
        let t = now()
        if isListening && atEnd {
            if status != .finished { status = .finished }
        } else if isListening && matchedIndex >= 0 {
            var s = Status.following
            if t - lastMatch > 2.0 && lastHeard - lastMatch > 0.6 {
                s = .offScript // talking, but not the script: hold still
            } else if t - lastHeard > 2.0 {
                s = .paused
            }
            if s != status { status = s }
        }

        var target = Double(matchedIndex + 1)
        if status == .following {
            // Glide ahead at the measured pace to hide recognition latency.
            let since = t - lastProgress
            if since < 1.2 { target += min(rate * since, 1.5) }
        }
        if target < displayPos && displayPos - target < 3 { target = displayPos }
        let far = abs(target - displayPos) > 20
        displayPos = smoothDamp(displayPos, target, &posVelocity, smoothTime: far ? 0.3 : 0.45, dt: dt)
    }
}
