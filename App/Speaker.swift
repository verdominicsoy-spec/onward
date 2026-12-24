import AVFoundation

/// Speaks over your music by turning it down for a moment. The voice is on the phone, so it needs no signal.
@MainActor
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    private let synth = AVSpeechSynthesizer()

    /// The ones that sound like a person. iOS comes with none, so they have to be downloaded.
    static var natural: [AVSpeechSynthesisVoice] { voices.filter { $0.quality != .default } }

    /// Every usable English voice, best first, so there's always something to speak with. Apple keeps the newer Siri voices to itself.
    private static var voices: [AVSpeechSynthesisVoice] {
        func rank(_ v: AVSpeechSynthesisVoice) -> Int { v.quality.rawValue * 4 + (v.language == "en-GB" ? 2 : 0) + (v.isSiri ? 1 : 0) }
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("en") && !$0.voiceTraits.contains(.isNoveltyVoice) && !["eloquence", "speech.synthesis"].contains(where: $0.identifier.contains) }
            .sorted { (rank($0), $1.name) > (rank($1), $0.name) }
    }

    override init() {
        super.init()
        synth.delegate = self
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
    }

    func say(_ text: String, as id: String?) {
        try? AVAudioSession.sharedInstance().setActive(true)
        let u = AVSpeechUtterance(string: text)
        // A voice you picked can be deleted in iOS Settings, so fall back to the best one left.
        let all = Self.voices
        u.voice = all.first { $0.identifier == id && $0.quality != .default } ?? all.first ?? AVSpeechSynthesisVoice(language: "en-GB")
        u.preUtteranceDelay = 0.15
        synth.speak(u)
    }

    func hush() { synth.stopSpeaking(at: .immediate) }

    private func release() {
        guard !synth.isSpeaking else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { Task { @MainActor in release() } }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { Task { @MainActor in release() } }
}

extension AVSpeechSynthesisVoice {
    var isSiri: Bool { identifier.contains("siri") }
    /// Such as "Serena, UK, Premium".
    var label: String {
        let place = Locale.Language(identifier: language).region.map { $0.identifier == "GB" ? "UK" : $0.identifier }
        let kind = quality == .premium ? "Premium" : quality == .enhanced ? "Enhanced" : nil
        // iOS already puts the quality in some names.
        return [String(name.prefix { $0 != "(" }).trimmingCharacters(in: .whitespaces), place, kind].compactMap { $0 }.joined(separator: ", ")
    }
}
