import Foundation

struct SpeechToWav {
    
    /// Fetches available English voices from the `say` command
    static func availableVoices() async -> [String] {
        let process = Process()
        process.launchPath = "/usr/bin/say"
        process.arguments = ["-v", "?"]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return ["Samantha", "Daniel", "Fred", "Karen"]
        }
        
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let output = String(data: data, encoding: .utf8) else {
            return ["Samantha", "Daniel", "Fred", "Karen"]
        }
        
        var voices: [String] = []
        for line in output.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            
            // Only include English voices, skip novelty ones
            guard trimmed.contains("en_US") || trimmed.contains("en_GB")
                    || trimmed.contains("en_AU") || trimmed.contains("en_IN") else { continue }
            
            // Extract voice name (everything before the locale column)
            let parts = trimmed.split(separator: " ", maxSplits: 1)
            guard let name = parts.first else { continue }
            let voiceName = String(name)
            
            let novelty = ["Bad News", "Bahh", "Bells", "Boing", "Bubbles",
                           "Cellos", "Jester", "Organ", "Superstar", "Trinoids",
                           "Whisper", "Wobble", "Zarvox", "Good News"]
            if novelty.contains(voiceName) { continue }
            
            voices.append(voiceName)
        }
        
        // Remove duplicates (some voices appear for multiple locales)
        var seen = Set<String>()
        let unique = voices.filter { seen.insert($0).inserted }
        return unique.isEmpty ? ["Samantha", "Daniel", "Fred", "Karen"] : unique
    }
    
    static func synthesizeSpeech(text: String, voice: String? = nil) async throws -> URL {
        let tempDirectory = FileManager.default.temporaryDirectory
        let outputFileName = UUID().uuidString + ".wav"
        let outputURL = tempDirectory.appendingPathComponent(outputFileName)
        
        let process = Process()
        process.launchPath = "/usr/bin/say"
        
        var args = ["-o", outputURL.path, "--data-format=LEF32@22050"]
        if let voice = voice, !voice.isEmpty {
            args.insert(contentsOf: ["-v", voice], at: 0)
        }
        args.append(text)
        process.arguments = args
        
        let pipe = Pipe()
        process.standardError = pipe
        
        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { p in
                if p.terminationStatus == 0 {
                    print("✅ Speech synthesized to: \(outputURL.path)")
                    continuation.resume(returning: outputURL)
                } else {
                    let errorData = pipe.fileHandleForReading.readDataToEndOfFile()
                    let errorString = String(data: errorData, encoding: .utf8) ?? "Unknown error"
                    print("❌ Speech synthesis failed: \(errorString)")
                    continuation.resume(throwing: NSError(domain: "SpeechToWav", code: Int(p.terminationStatus), userInfo: [NSLocalizedDescriptionKey: errorString]))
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
