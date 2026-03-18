import Foundation
import Combine
import AppKit
import AVFoundation

class TalkController: ObservableObject {
    private let ollamaClient: OllamaClient
    private let audioTracker: AudioAmplitudeTracker
    private let blendShapeAdapter: BlendShapeAdapter
    
    private var animationTimer: Timer?
    private var animationStartTime: Date?
    
    @Published var isSpeaking: Bool = false
    @Published var lastResponse: String = ""
    @Published var selectedVoice: String = "Samantha"
    @Published var availableVoices: [String] = ["Samantha"]
    var ttsHost: String?
    
    init(ollamaClient: OllamaClient, audioTracker: AudioAmplitudeTracker, blendShapeAdapter: BlendShapeAdapter) {
        self.ollamaClient = ollamaClient
        self.audioTracker = audioTracker
        self.blendShapeAdapter = blendShapeAdapter
        
        Task {
            let voices = await SpeechToWav.availableVoices()
            await MainActor.run {
                self.availableVoices = voices
                if !voices.contains(self.selectedVoice), let first = voices.first {
                    self.selectedVoice = first
                }
                print("🗣️ Available voices: \(voices.joined(separator: ", "))")
            }
        }
    }
    
    func refreshVoices(host: String) {
        ttsHost = host
        Task {
            let voices = await SpeechToWav.availableVoices(host: host)
            await MainActor.run {
                self.availableVoices = voices
                if !voices.contains(self.selectedVoice), let first = voices.first {
                    self.selectedVoice = first
                }
            }
        }
    }
    
    func speakWithOllama(prompt: String, model: String) async {
        await MainActor.run {
            isSpeaking = true
            lastResponse = "Thinking..."
        }
        
        let messages = [OllamaMessage(role: "user", content: prompt)]
        let result = await ollamaClient.chat(model: model, messages: messages)
        
        switch result {
        case .success(let responseContent):
            await MainActor.run {
                lastResponse = responseContent
            }
            await speakText(responseContent)
        case .failure(let error):
            await MainActor.run {
                lastResponse = "Error: \(error.localizedDescription)"
                isSpeaking = false
            }
            print("❌ Ollama chat failed: \(error.localizedDescription)")
        }
    }
    
    func speakLocalText(_ text: String) async {
        await MainActor.run {
            isSpeaking = true
            lastResponse = text
        }
        await speakText(text)
    }
    
    private func speakText(_ text: String) async {
        let voice = await MainActor.run { SpeechToWav.cleanVoiceName(selectedVoice) }
        do {
            let wavURL = try await SpeechToWav.synthesizeSpeech(text: text, voice: voice, rate: AVSpeechUtteranceDefaultSpeechRate, pitchMultiplier: 1.0, ttsHost: ttsHost)
            
            var duration: Float = 0
            if let audioFile = try? AVAudioFile(forReading: wavURL) {
                duration = Float(audioFile.length) / Float(audioFile.processingFormat.sampleRate)
            }
            
            await MainActor.run {
                if duration > 0 {
                    blendShapeAdapter.prepareVisemeTimeline(text: text, duration: duration)
                }
                startAnimation()
            }
            
            await withCheckedContinuation { continuation in
                audioTracker.playAudio(url: wavURL) { [weak self] in
                    Task { @MainActor [weak self] in
                        self?.stopAnimation()
                        self?.isSpeaking = false
                        continuation.resume()
                    }
                }
            }
        } catch {
            await MainActor.run {
                lastResponse = "Speech synthesis or playback failed: \(error.localizedDescription)"
                isSpeaking = false
            }
            print("❌ Speech synthesis or playback error: \(error.localizedDescription)")
        }
    }
    
    @MainActor
    private func startAnimation() {
        stopAnimation()
        animationStartTime = Date()
        
        var frameCount = 0
        animationTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            let raw = self.audioTracker.currentAmplitude
            let amplitude = min(raw * 4.0, 1.0)
            let elapsed = Float(Date().timeIntervalSince(self.animationStartTime ?? Date()))
            self.blendShapeAdapter.setMouthFromTimeline(elapsed: elapsed, amplitude: amplitude)
            frameCount += 1
            if frameCount % 30 == 1 {
                print("🎤 f\(frameCount): raw=\(String(format: "%.3f", raw)) amp=\(String(format: "%.2f", amplitude)) t=\(String(format: "%.1f", elapsed))s")
            }
        }
        print("🎬 Animation timer started")
    }
    
    @MainActor
    private func stopAnimation() {
        animationTimer?.invalidate()
        animationTimer = nil
        blendShapeAdapter.resetAllMouthShapes()
    }
}
