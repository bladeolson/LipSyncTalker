import Foundation
import AVFoundation

struct SpeechToWav {
    
    static func availableVoices() async -> [String] {
        let voices = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("en") }
        
        var bestByName: [String: AVSpeechSynthesisVoice] = [:]
        for v in voices {
            if let existing = bestByName[v.name] {
                if v.quality.rawValue > existing.quality.rawValue {
                    bestByName[v.name] = v
                }
            } else {
                bestByName[v.name] = v
            }
        }
        
        // Only show premium (★) and enhanced (✦) voices
        let premium = bestByName.values
            .filter { $0.quality == .premium || $0.quality == .enhanced }
            .sorted {
                if $0.quality.rawValue != $1.quality.rawValue {
                    return $0.quality.rawValue > $1.quality.rawValue
                }
                return $0.name < $1.name
            }
            .map { v -> String in
                let badge = v.quality == .premium ? " ★" : " ✦"
                return v.name + badge
            }
        
        return premium.isEmpty ? ["Samantha", "Daniel", "Fred", "Karen"] : premium
    }
    
    static func cleanVoiceName(_ displayName: String) -> String {
        displayName
            .replacingOccurrences(of: " ★", with: "")
            .replacingOccurrences(of: " ✦", with: "")
    }
    
    static func synthesizeSpeech(
        text: String,
        voice: String? = nil,
        rate: Float = AVSpeechUtteranceDefaultSpeechRate,
        pitchMultiplier: Float = 1.0
    ) async throws -> URL {
        let cleanName = voice.map { cleanVoiceName($0) }
        
        // Try AVSpeechSynthesizer first (better quality + pitch/rate control)
        if let url = try? await synthesizeWithAVSpeech(text: text, voiceName: cleanName, rate: rate, pitchMultiplier: pitchMultiplier) {
            return url
        }
        
        // Fallback to `say` command (always works, supports rate but not pitch)
        print("⚠️ AVSpeechSynthesizer failed, falling back to say command")
        return try await synthesizeWithSayCommand(text: text, voiceName: cleanName, rate: rate)
    }
    
    // MARK: - AVSpeechSynthesizer path
    
    private static func synthesizeWithAVSpeech(
        text: String,
        voiceName: String?,
        rate: Float,
        pitchMultiplier: Float
    ) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let utterance = AVSpeechUtterance(string: text)
                
                if let name = voiceName {
                    let matching = AVSpeechSynthesisVoice.speechVoices()
                        .filter { $0.language.hasPrefix("en") && $0.name == name }
                        .sorted { $0.quality.rawValue > $1.quality.rawValue }
                    if let best = matching.first {
                        utterance.voice = best
                    }
                }
                
                utterance.rate = rate
                utterance.pitchMultiplier = max(0.5, min(2.0, pitchMultiplier))
                
                let outputURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString + ".wav")
                
                let synthesizer = AVSpeechSynthesizer()
                let semaphore = DispatchSemaphore(value: 0)
                var audioBuffers: [AVAudioPCMBuffer] = []
                var outputFormat: AVAudioFormat?
                var synthesisError: Error?
                var resultURL: URL?
                
                synthesizer.write(utterance) { buffer in
                    guard let pcmBuffer = buffer as? AVAudioPCMBuffer else { return }
                    
                    if pcmBuffer.frameLength == 0 {
                        if let fmt = outputFormat, !audioBuffers.isEmpty {
                            do {
                                let audioFile = try AVAudioFile(forWriting: outputURL, settings: fmt.settings)
                                for buf in audioBuffers {
                                    try audioFile.write(from: buf)
                                }
                                resultURL = outputURL
                            } catch {
                                synthesisError = error
                            }
                        } else {
                            synthesisError = NSError(
                                domain: "SpeechToWav", code: -1,
                                userInfo: [NSLocalizedDescriptionKey: "No audio buffers received"]
                            )
                        }
                        semaphore.signal()
                    } else {
                        outputFormat = pcmBuffer.format
                        audioBuffers.append(pcmBuffer)
                    }
                }
                
                // Keep thread alive until synthesis completes (timeout 30s)
                let result = semaphore.wait(timeout: .now() + 30)
                
                // Extra retain to prevent premature deallocation
                _ = synthesizer
                
                if result == .timedOut {
                    continuation.resume(throwing: NSError(
                        domain: "SpeechToWav", code: -2,
                        userInfo: [NSLocalizedDescriptionKey: "Speech synthesis timed out"]
                    ))
                } else if let error = synthesisError {
                    continuation.resume(throwing: error)
                } else if let url = resultURL {
                    print("✅ AVSpeechSynthesizer → \(url.lastPathComponent)")
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(throwing: NSError(
                        domain: "SpeechToWav", code: -3,
                        userInfo: [NSLocalizedDescriptionKey: "Unknown synthesis error"]
                    ))
                }
            }
        }
    }
    
    // MARK: - say command fallback
    
    private static func synthesizeWithSayCommand(
        text: String,
        voiceName: String?,
        rate: Float
    ) async throws -> URL {
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".wav")
        
        let process = Process()
        process.launchPath = "/usr/bin/say"
        
        // Map AVSpeechSynthesizer rate (0.0-1.0, default 0.5) to say WPM (default ~175)
        let wpm = Int(90 + rate * 260)
        
        var args = ["-o", outputURL.path, "--data-format=LEF32@22050", "-r", "\(wpm)"]
        if let name = voiceName, !name.isEmpty {
            args.insert(contentsOf: ["-v", name], at: 0)
        }
        args.append(text)
        process.arguments = args
        
        let pipe = Pipe()
        process.standardError = pipe
        
        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { p in
                if p.terminationStatus == 0 {
                    print("✅ say command → \(outputURL.lastPathComponent)")
                    continuation.resume(returning: outputURL)
                } else {
                    let errorData = pipe.fileHandleForReading.readDataToEndOfFile()
                    let errorString = String(data: errorData, encoding: .utf8) ?? "Unknown error"
                    continuation.resume(throwing: NSError(
                        domain: "SpeechToWav",
                        code: Int(p.terminationStatus),
                        userInfo: [NSLocalizedDescriptionKey: errorString]
                    ))
                }
            }
            
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}
