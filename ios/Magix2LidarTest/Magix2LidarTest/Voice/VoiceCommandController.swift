import AVFoundation
import Foundation
#if canImport(Magix2World)
import Magix2World
#endif
import Speech

@MainActor
final class VoiceCommandController: NSObject, ObservableObject {
    @Published var isListening = false
    @Published var lastTranscript = ""
    @Published var status = "Micro coupé"

    var onCommand: ((VoiceCommand) -> Void)?

    private let parser = VoiceCommandParser()
    private let synthesizer = AVSpeechSynthesizer()
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let engine = AVAudioEngine()

    override init() {
        super.init()
        recognizer = SFSpeechRecognizer(locale: Locale(identifier: "fr-FR"))
    }

    func speak(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "fr-FR")
        utterance.rate = 0.48
        synthesizer.speak(utterance)
    }

    func start() {
        SFSpeechRecognizer.requestAuthorization { [weak self] auth in
            Task { @MainActor in
                guard let self else { return }
                guard auth == .authorized else {
                    self.status = "Reconnaissance vocale refusée"
                    return
                }
                AVAudioApplication.requestRecordPermission { granted in
                    Task { @MainActor in
                        if granted {
                            self.beginListening()
                        } else {
                            self.status = "Micro refusé"
                        }
                    }
                }
            }
        }
    }

    func stop() {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        isListening = false
        status = "Micro coupé"
    }

    private func beginListening() {
        guard let recognizer, recognizer.isAvailable else {
            status = "Reconnaissance française indisponible"
            return
        }
        stop()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        self.request = request

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
        try? session.setActive(true, options: .notifyOthersOnDeactivation)

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            status = "Micro indisponible"
            return
        }
        isListening = true
        status = recognizer.supportsOnDeviceRecognition ? "Écoute locale" : "Écoute (réseau système si besoin)"
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                guard let self else { return }
                if let result {
                    let text = result.bestTranscription.formattedString
                    self.lastTranscript = text
                    if result.isFinal {
                        let command = self.parser.parse(text)
                        self.onCommand?(command)
                    }
                }
                if error != nil {
                    self.stop()
                }
            }
        }
    }
}
