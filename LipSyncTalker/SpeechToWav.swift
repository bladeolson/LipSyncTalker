import Foundation
import AVFoundation

struct SpeechToWav {
    
    static func isKokoroVoice(_ voice: String) -> Bool {
        voice.hasPrefix("af_") || voice.hasPrefix("am_") || voice.hasPrefix("bf_") || voice.hasPrefix("bm_")
    }
    
    static func availableAppleVoices() async -> [String] {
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
    
    static func fetchKokoroVoices(host: String) async -> [(id: String, label: String)] {
        guard let url = URL(string: "http://\(host):7861/tts/voices") else { return [] }
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 3
            let (data, _) = try await URLSession.shared.data(for: request)
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let voices = json["voices"] as? [String: String] else { return [] }
            return voices.map { (id: $0.key, label: $0.value) }
                .sorted { $0.label < $1.label }
        } catch {
            print("⚠️ Could not fetch Kokoro voices: \(error.localizedDescription)")
            return []
        }
    }
    
    static func availableVoices(host: String? = nil) async -> [String] {
        var all: [String] = []
        
        if let host = host {
            let kokoro = await fetchKokoroVoices(host: host)
            all += kokoro.map { "\($0.id) 🔊 \($0.label)" }
        }
        
        let apple = await availableAppleVoices()
        all += apple
        
        return all.isEmpty ? ["Samantha", "Daniel", "Fred", "Karen"] : all
    }
    
    static func cleanVoiceName(_ displayName: String) -> String {
        if let spaceRange = displayName.range(of: " 🔊") {
            return String(displayName[..<spaceRange.lowerBound])
        }
        return displayName
            .replacingOccurrences(of: " ★", with: "")
            .replacingOccurrences(of: " ✦", with: "")
    }
    
    static func synthesizeSpeech(
        text: String,
        voice: String? = nil,
        rate: Float = AVSpeechUtteranceDefaultSpeechRate,
        pitchMultiplier: Float = 1.0,
        ttsHost: String? = nil
    ) async throws -> URL {
        let cleanName = voice.map { cleanVoiceName($0) }
        
        if let host = ttsHost, let voiceID = cleanName, isKokoroVoice(voiceID) {
            if let url = try? await synthesizeWithKokoroServer(text: text, voice: voiceID, speed: rateToSpeed(rate), host: host) {
                return url
            }
            print("⚠️ Kokoro TTS failed, falling back to Apple speech")
        }
        
        if let url = try? await synthesizeWithAVSpeech(text: text, voiceName: cleanName, rate: rate, pitchMultiplier: pitchMultiplier) {
            return url
        }
        
        print("⚠️ AVSpeechSynthesizer failed, falling back to say command")
        return try await synthesizeWithSayCommand(text: text, voiceName: cleanName, rate: rate)
    }
    
    private static func rateToSpeed(_ rate: Float) -> Float {
        let normalized = (rate - 0.3) / (0.65 - 0.3)
        return 0.8 + normalized * 0.6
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
    
    // MARK: - Kokoro TTS server
    
    private static func synthesizeWithKokoroServer(
        text: String,
        voice: String,
        speed: Float,
        host: String
    ) async throws -> URL {
        guard let url = URL(string: "http://\(host):7861/tts") else {
            throw NSError(domain: "SpeechToWav", code: -10, userInfo: [NSLocalizedDescriptionKey: "Invalid TTS URL"])
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30
        
        let body: [String: Any] = ["text": text, "voice": voice, "speed": speed]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            let errorMsg = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw NSError(domain: "SpeechToWav", code: -11, userInfo: [NSLocalizedDescriptionKey: "Kokoro TTS error: \(errorMsg)"])
        }
        
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".wav")
        try data.write(to: outputURL)
        
        print("✅ Kokoro TTS → \(outputURL.lastPathComponent) (\(data.count / 1024)KB, voice=\(voice))")
        return outputURL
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
