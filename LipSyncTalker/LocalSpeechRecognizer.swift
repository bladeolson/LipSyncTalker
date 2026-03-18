import Foundation
@preconcurrency import AVFoundation
@preconcurrency import Speech

enum LocalSpeechError: LocalizedError {
    case recognizerUnavailable
    case speechPermissionDenied
    case microphonePermissionDenied
    case engineStartFailed(String)
    case timeout
    case noSpeech
    
    var errorDescription: String? {
        switch self {
        case .recognizerUnavailable:
            return "Speech recognizer is unavailable on this device."
        case .speechPermissionDenied:
            return "Speech recognition permission was denied."
        case .microphonePermissionDenied:
            return "Microphone permission was denied."
        case .engineStartFailed(let message):
            return "Failed to start local microphone capture: \(message)"
        case .timeout:
            return "Local speech recognition timed out."
        case .noSpeech:
            return "No speech was detected."
        }
    }
}

final class LocalSpeechRecognizer {
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) ?? SFSpeechRecognizer()
    
    func transcribe(seconds: TimeInterval) async throws -> String {
        guard let recognizer else {
            throw LocalSpeechError.recognizerUnavailable
        }
        
        let speechStatus = await requestSpeechAuthorization()
        guard speechStatus == .authorized else {
            throw LocalSpeechError.speechPermissionDenied
        }
        
        let micGranted = await requestMicrophoneAccess()
        guard micGranted else {
            throw LocalSpeechError.microphonePermissionDenied
        }
        
        let duration = max(1.0, min(20.0, seconds))
        let engine = AVAudioEngine()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = false
        
        let inputNode = engine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        
        return try await withCheckedThrowingContinuation { continuation in
            var hasResumed = false
            var recognitionTask: SFSpeechRecognitionTask?
            
            func finish(_ result: Result<String, Error>) {
                guard !hasResumed else { return }
                hasResumed = true
                
                recognitionTask?.cancel()
                request.endAudio()
                engine.stop()
                inputNode.removeTap(onBus: 0)
                
                continuation.resume(with: result)
            }
            
            recognitionTask = recognizer.recognitionTask(with: request) { result, error in
                if let error {
                    finish(.failure(error))
                    return
                }
                
                guard let result, result.isFinal else { return }
                let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty {
                    finish(.failure(LocalSpeechError.noSpeech))
                } else {
                    finish(.success(text))
                }
            }
            
            do {
                engine.prepare()
                try engine.start()
            } catch {
                finish(.failure(LocalSpeechError.engineStartFailed(error.localizedDescription)))
                return
            }
            
            DispatchQueue.global().asyncAfter(deadline: .now() + duration) {
                engine.stop()
                inputNode.removeTap(onBus: 0)
                request.endAudio()
            }
            
            DispatchQueue.global().asyncAfter(deadline: .now() + duration + 4.0) {
                finish(.failure(LocalSpeechError.timeout))
            }
        }
    }
    
    private func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }
    
    private func requestMicrophoneAccess() async -> Bool {
        await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                continuation.resume(returning: granted)
            }
        }
    }
}
