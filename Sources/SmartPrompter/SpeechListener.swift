import AVFoundation
import Foundation
import Speech

struct ListenerError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Streams microphone audio into Apple's on-device speech recognizer and reports
/// the most recent words heard. All callbacks arrive on the main queue.
final class SpeechListener: @unchecked Sendable {
    var onWords: (([String]) -> Void)?
    var onError: ((String) -> Void)?
    var contextual: [String] = []

    private let engine = AVAudioEngine()
    private var recognizer: SFSpeechRecognizer?
    private var task: SFSpeechRecognitionTask?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private let lock = NSLock()
    private var generation = 0
    private var running = false
    private var carry: [String] = []
    private var current: [String] = []
    private var consecutiveErrors = 0

    static func requestPermissions(_ done: @escaping (String?) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else {
                DispatchQueue.main.async {
                    done("Speech Recognition access is off. Turn it on in System Settings › Privacy & Security › Speech Recognition.")
                }
                return
            }
            AVCaptureDevice.requestAccess(for: .audio) { ok in
                DispatchQueue.main.async {
                    done(ok ? nil : "Microphone access is off. Turn it on in System Settings › Privacy & Security › Microphone.")
                }
            }
        }
    }

    func start() throws {
        guard !running else { return }
        let r = SFSpeechRecognizer(locale: .current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        guard let r, r.isAvailable else { throw ListenerError(message: "Speech recognition isn't available right now.") }
        recognizer = r

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw ListenerError(message: "No microphone input found.")
        }
        input.removeTap(onBus: 0)
        Self.installTap(on: input, format: format, sink: self)
        engine.prepare()
        try engine.start()

        running = true
        carry = []
        current = []
        consecutiveErrors = 0
        beginTask()
    }

    func stop() {
        guard running else { return }
        running = false
        generation += 1
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        request?.endAudio()
        task?.cancel()
        task = nil
        lock.lock(); request = nil; lock.unlock()
    }

    // Kept static so the audio-thread closure isn't tied to any actor.
    private static func installTap(on node: AVAudioInputNode, format: AVAudioFormat, sink: SpeechListener) {
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak sink] buffer, _ in
            sink?.append(buffer)
        }
    }

    private func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); let r = request; lock.unlock()
        r?.append(buffer)
    }

    private func beginTask() {
        guard running, let recognizer else { return }
        if !current.isEmpty {
            carry = Array((carry + current).suffix(10))
            current = []
        }
        request?.endAudio()
        task?.cancel()

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        req.addsPunctuation = false
        req.contextualStrings = contextual
        if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        lock.lock(); request = req; lock.unlock()

        generation += 1
        let gen = generation
        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let errorText = error?.localizedDescription
            DispatchQueue.main.async {
                guard let self, self.running, gen == self.generation else { return }
                if let text {
                    self.consecutiveErrors = 0
                    self.current = Words.split(text)
                    self.onWords?(Array((self.carry + self.current).suffix(10)))
                    // Keep each recognition task short so latency stays low.
                    if self.current.count > 120 { self.beginTask(); return }
                }
                if isFinal || errorText != nil {
                    if errorText != nil && text == nil {
                        self.consecutiveErrors += 1
                        if self.consecutiveErrors >= 6 {
                            self.onError?(errorText ?? "Speech recognition stopped.")
                            return
                        }
                    }
                    let delay = text == nil ? 0.25 : 0
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                        if gen == self.generation { self.beginTask() }
                    }
                }
            }
        }
    }
}
