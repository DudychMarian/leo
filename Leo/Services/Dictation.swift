import Foundation
import Speech
import AVFoundation
import Observation

/// Speech-to-text for the journal line. Prefers on-device recognition, so audio stays on the phone.
@Observable
final class Dictation {
    private(set) var isListening = false
    /// Everything heard since `start()`.
    private(set) var transcript = ""
    /// Recent loudness samples, 0...1, newest last. Drives the waveform.
    private(set) var levels: [Float] = []
    static let levelCount = 60
    /// How often a new sample joins the waveform. A steady clock, so it scrolls even when no audio arrives.
    private static let sampleInterval: Duration = .milliseconds(200)
    private var pendingPeak: Float = 0
    private var pendingSeen = false
    /// Auto-gain: the room's quiet level and the recent loudest level, so any mic shows clear bars for speech.
    private var noiseFloor: Float = -1
    private var ceiling: Float = 0
    private var ticker: Task<Void, Never>?
    var errorMessage: String?

    /// Made fresh for each start: a reused engine keeps the old microphone's format after a switch
    /// (e.g. to Bluetooth headphones), and installing a tap with that format crashes.
    @ObservationIgnored private var engine = AVAudioEngine()
    /// True while `start()` waits for permission, so a second tap on the mic can't start it twice.
    private(set) var isStarting = false
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    /// Follows the Dictation Language setting; empty means the iPhone's language.
    private var recognizer: SFSpeechRecognizer? {
        let id = UserDefaults.standard.string(forKey: PreferenceKeys.dictationLanguage) ?? ""
        return id.isEmpty ? SFSpeechRecognizer() : SFSpeechRecognizer(locale: Locale(identifier: id))
    }
    /// Earlier speech, kept when iOS starts a new segment after a pause (its results then start over).
    private var committed = ""
    /// The words of the segment being heard now.
    private var segment = ""
    /// Set by `cancel()`, so a late result can't bring the words back.
    private var isCancelled = false

    func toggle() async {
        if isListening { stop() } else { await start() }
    }

    func start() async {
        guard !isStarting, !isListening else { return }
        isStarting = true
        defer { isStarting = false }
        transcript = ""
        committed = ""
        segment = ""
        levels = Array(repeating: 0, count: Self.levelCount)
        pendingPeak = 0
        noiseFloor = -1
        ceiling = 0
        isCancelled = false
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-fakeDictation") {
            isListening = true
            startTicker()
            startFakeLevels()
            return
        }
        #endif
        guard await Self.authorize() else {
            errorMessage = String(localized: "Allow microphone and speech recognition for Leo in Settings to dictate meals.")
            return
        }
        // Cancelled, or stopped by opening another screen, while waiting for permission.
        guard isStarting, !isCancelled else { return }
        guard let recognizer, recognizer.isAvailable else {
            errorMessage = String(localized: "Dictation isn't available right now.")
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
            self.request = request

            engine = AVAudioEngine()
            try Self.installTap(on: engine.inputNode, feeding: request, owner: self)
            engine.prepare()
            try engine.start()
            task = Self.recognize(request, with: recognizer, owner: self)
            isListening = true
            startTicker()
        } catch {
            stop()
            errorMessage = String(localized: "Couldn't start the microphone.")
        }
    }

    func stop() {
        ticker?.cancel()
        ticker = nil
        isStarting = false
        guard isListening || request != nil else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.finish()
        request = nil
        task = nil
        isListening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Stop and throw away what was heard.
    func cancel() {
        isCancelled = true
        task?.cancel()
        transcript = ""
        stop()
    }

    fileprivate func receive(_ text: String?, segmentEnded: Bool, isFinal: Bool) {
        guard !isCancelled else { return }
        if let text, !text.isEmpty {
            if Self.startsOver(text, after: segment) { commitSegment() }
            segment = text
            if segmentEnded { commitSegment() }
            transcript = [committed, segment].filter { !$0.isEmpty }.joined(separator: " ")
        }
        if isFinal { stop() }
    }

    private func commitSegment() {
        guard !segment.isEmpty else { return }
        committed = [committed, segment].filter { !$0.isEmpty }.joined(separator: " ")
        segment = ""
    }

    /// True when a result is a new segment rather than a revision of the current one:
    /// it is shorter and begins with a different word.
    nonisolated static func startsOver(_ text: String, after previous: String) -> Bool {
        guard !previous.isEmpty else { return false }
        func firstWord(_ s: String) -> String {
            s.split(separator: " ").first.map { $0.lowercased().trimmingCharacters(in: .punctuationCharacters) } ?? ""
        }
        return text.count < previous.count && firstWord(text) != firstWord(previous)
    }

    #if DEBUG
    /// Simulator stand-in for a microphone: bursts of "speech" with quiet gaps.
    private func startFakeLevels() {
        Task { @MainActor [weak self] in
            var tick = 0.0
            let words = ["Two", "eggs", "on", "toast", "and", "a", "flat", "white"]
            while let self, self.isListening {
                tick += 1
                if Int(tick) % 12 == 0, Int(tick) / 12 <= words.count {
                    // Like iOS after a pause: the second half arrives as a fresh segment.
                    let n = Int(tick) / 12
                    let heard = n <= 4 ? words.prefix(n) : words[4..<n]
                    self.receive(heard.joined(separator: " "), segmentEnded: false, isFinal: false)
                }
                let burst = sin(tick / 25) > 0.3 ? Float(0.55 + 0.4 * abs(sin(tick * 1.7))) : 0.05
                self.receiveLevel(burst)
                try? await Task.sleep(for: .milliseconds(40))
            }
        }
    }
    #endif

    fileprivate func receiveLevel(_ level: Float) {
        guard isListening else { return }
        pendingPeak = max(pendingPeak, level)
        pendingSeen = true
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.sampleInterval)
                guard let self, self.isListening else { return }
                self.addSample()
            }
        }
    }

    /// Turns the loudest sound since the last tick into one bar, scaled between the room's quiet and recent speech.
    private func addSample() {
        let raw = pendingPeak
        pendingPeak = 0
        // No audio since the last tick (e.g. the mic is still starting): a dot.
        guard pendingSeen else { return appendLevel(0) }
        pendingSeen = false
        // The first sample is the room's quiet. After that the floor drops at once to a quieter room
        // and creeps up slowly, so speech never becomes the floor.
        if noiseFloor < 0 { noiseFloor = raw }
        noiseFloor = raw < noiseFloor ? raw : noiseFloor + (raw - noiseFloor) * 0.02
        // The ceiling jumps to loud speech and relaxes within a few seconds; it stays at least
        // about 6 dB over the quiet, so normal speech fills most of the bar from the first word.
        ceiling = max(raw, ceiling - 0.008, noiseFloor + 0.08)
        let margin: Float = 0.03
        let scaled = min(max((raw - noiseFloor - margin) / (ceiling - noiseFloor - margin), 0), 1)
        // A curve lifts soft speech so it reads as a bar, not a dot.
        appendLevel(pow(scaled, 0.6))
    }

    private func appendLevel(_ level: Float) {
        levels.append(level)
        if levels.count > Self.levelCount { levels.removeFirst(levels.count - Self.levelCount) }
    }

    // Audio and recognition callbacks arrive off the main thread, so they live outside the main actor.

    nonisolated private static func installTap(
        on input: AVAudioInputNode,
        feeding request: SFSpeechAudioBufferRecognitionRequest,
        owner: Dictation
    ) throws {
        let format = input.outputFormat(forBus: 0)
        // The microphone has no usable format while something else holds it, such as a phone call.
        // `installTap` would then raise an Objective-C exception, which Swift can't catch.
        guard format.sampleRate > 0, format.channelCount > 0 else { throw MicrophoneUnavailable() }
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in
            request.append(buffer)
            let level = loudness(of: buffer)
            Task { @MainActor in owner.receiveLevel(level) }
        }
    }

    private struct MicrophoneUnavailable: Error {}

    /// Loudness of one buffer, mapped from -80...0 dB onto 0...1, wide enough that a quiet room still registers.
    nonisolated private static func loudness(of buffer: AVAudioPCMBuffer) -> Float {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        let count = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<count { sum += samples[i] * samples[i] }
        let rms = (sum / Float(count)).squareRoot()
        let db = 20 * log10(max(rms, 0.000_01))
        return min(max((db + 80) / 80, 0), 1)
    }

    nonisolated private static func recognize(
        _ request: SFSpeechAudioBufferRecognitionRequest,
        with recognizer: SFSpeechRecognizer,
        owner: Dictation
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            let text = result?.bestTranscription.formattedString
            // Metadata comes with the last result of each segment, after a pause.
            let segmentEnded = result?.speechRecognitionMetadata != nil
            let isFinal = (result?.isFinal ?? false) || error != nil
            Task { @MainActor in owner.receive(text, segmentEnded: segmentEnded, isFinal: isFinal) }
        }
    }

    nonisolated private static func authorize() async -> Bool {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard speech == .authorized else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }
}
