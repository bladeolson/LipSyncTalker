import Foundation
import Combine
import AVFoundation
import AppKit

struct ConversationLine: Identifiable {
    let id = UUID()
    let speaker: String
    let text: String
}

class Persona: ObservableObject, Identifiable {
    let id: Int
    let adapter = BlendShapeAdapter()
    
    @Published var name: String
    @Published var systemPrompt: String
    @Published var voice: String
    @Published var headModel: String
    @Published var headLoaded: Bool = false
    @Published var backgroundImage: NSImage?
    @Published var rate: Float = AVSpeechUtteranceDefaultSpeechRate
    @Published var pitchMultiplier: Float = 1.0
    
    var history: [OllamaMessage] = []
    
    init(id: Int, name: String, systemPrompt: String, voice: String, headModel: String, rate: Float = AVSpeechUtteranceDefaultSpeechRate, pitchMultiplier: Float = 1.0) {
        self.id = id
        self.name = name
        self.systemPrompt = systemPrompt
        self.voice = voice
        self.headModel = headModel
        self.rate = rate
        self.pitchMultiplier = pitchMultiplier
    }
    
    func resetHistory() {
        history = [OllamaMessage(role: "system", content: systemPrompt)]
    }
}

class ConversationController: ObservableObject {
    private let ollamaClient: OllamaClient
    private let audioTracker: AudioAmplitudeTracker
    
    private var animationTimer: Timer?
    private var idleTimer: Timer?
    private var activeAdapter: BlendShapeAdapter?
    private var activeParticipantCount: Int = 0
    private var animationStartTime: Date?
    
    @Published var isConversing: Bool = false
    @Published var conversationLog: [ConversationLine] = []
    @Published var currentSpeaker: String = ""
    @Published var availableVoices: [String] = ["Samantha"]
    
    private var pendingInterjections: [String] = []
    private let interjectionLock = NSLock()
    
    func injectHostMessage(_ text: String, participantCount: Int) {
        let message = "Host: \(text)"
        interjectionLock.lock()
        pendingInterjections.append(message)
        interjectionLock.unlock()
        
        conversationLog.append(ConversationLine(speaker: "Host", text: text))
    }
    
    let personas: [Persona] = [
        Persona(id: 0, name: "Joan", systemPrompt: "You are Joan, a bold and offbeat fashion editor. Keep responses to 1 sentence.", voice: "Samantha", headModel: "Dude", rate: 0.52, pitchMultiplier: 1.15),
        Persona(id: 1, name: "Rosie", systemPrompt: "You are Rosie, a magnetic and compassionate vocalist. Keep responses to 1 sentence.", voice: "Daniel", headModel: "NerdyLady", rate: 0.48, pitchMultiplier: 1.0),
        Persona(id: 2, name: "Head", systemPrompt: "You are Head, a sassy comedian who thrives on sharp, biting humor. Keep responses to 1 sentence.", voice: "Fred", headModel: "head", rate: 0.54, pitchMultiplier: 1.08),
        Persona(id: 3, name: "McGawski", systemPrompt: "You are McGawski, a wise and calm philosopher. Keep responses to 1 sentence.", voice: "Karen", headModel: "Farah", rate: 0.44, pitchMultiplier: 0.88),
    ]
    
    init(ollamaClient: OllamaClient, audioTracker: AudioAmplitudeTracker) {
        self.ollamaClient = ollamaClient
        self.audioTracker = audioTracker
        
        Task {
            let voices = await SpeechToWav.availableVoices()
            await MainActor.run {
                self.availableVoices = voices
            }
        }
    }
    
    func startConversation(topic: String, ollamaModel: String, participantCount: Int) {
        guard !isConversing else { return }
        
        let count = min(participantCount, personas.count)
        activeParticipantCount = count
        
        isConversing = true
        conversationLog = []
        
        for i in 0..<count {
            personas[i].resetHistory()
        }
        
        // Give the first persona the opening prompt
        personas[0].history.append(OllamaMessage(role: "user", content: "Let's discuss: \(topic)"))
        
        startIdleTimer(count: count)
        
        Task {
            await conversationLoop(ollamaModel: ollamaModel, count: count)
        }
    }
    
    func stopConversation() {
        isConversing = false
        Task { @MainActor in
            stopAnimation()
            stopIdleTimer()
            currentSpeaker = ""
            for i in 0..<activeParticipantCount {
                personas[i].adapter.resetGaze()
                personas[i].adapter.setListening(false)
                personas[i].adapter.setSpeaking(false)
            }
        }
    }
    
    private func conversationLoop(ollamaModel: String, count: Int) async {
        var turnIndex = 0
        
        while await MainActor.run(body: { isConversing }) {
            // Drain any host interjections into all personas' histories
            interjectionLock.lock()
            let interjections = pendingInterjections
            pendingInterjections.removeAll()
            interjectionLock.unlock()
            
            for msg in interjections {
                for i in 0..<count {
                    personas[i].history.append(OllamaMessage(role: "user", content: msg))
                }
            }
            
            let persona = personas[turnIndex]
            let name = await MainActor.run { persona.name }
            let voice = await MainActor.run { persona.voice }
            let rate = await MainActor.run { persona.rate }
            let pitch = await MainActor.run { persona.pitchMultiplier }
            
            await MainActor.run {
                currentSpeaker = name
                updateGazeForSpeaker(speakerIndex: turnIndex, participantCount: count)
            }
            
            let result = await ollamaClient.chat(model: ollamaModel, messages: persona.history)
            
            guard await MainActor.run(body: { isConversing }) else { break }
            
            switch result {
            case .success(let responseText):
                persona.history.append(OllamaMessage(role: "assistant", content: responseText))
                
                await MainActor.run {
                    conversationLog.append(ConversationLine(speaker: name, text: responseText))
                }
                
                await speakText(responseText, voice: voice, rate: rate, pitchMultiplier: pitch, adapter: persona.adapter)
                
                guard await MainActor.run(body: { isConversing }) else { break }
                
                // Feed this response to all OTHER participants as a "user" message
                let attributed = "\(name): \(responseText)"
                for i in 0..<count where i != turnIndex {
                    personas[i].history.append(OllamaMessage(role: "user", content: attributed))
                }
                
            case .failure(let error):
                await MainActor.run {
                    conversationLog.append(ConversationLine(speaker: "System", text: "Error: \(error.localizedDescription)"))
                    isConversing = false
                }
                return
            }
            
            turnIndex = (turnIndex + 1) % count
        }
        
        await MainActor.run {
            isConversing = false
            currentSpeaker = ""
        }
    }
    
    private func speakText(_ text: String, voice: String, rate: Float, pitchMultiplier: Float, adapter: BlendShapeAdapter) async {
        do {
            let wavURL = try await SpeechToWav.synthesizeSpeech(text: text, voice: voice, rate: rate, pitchMultiplier: pitchMultiplier)
            
            var duration: Float = 0
            if let audioFile = try? AVAudioFile(forReading: wavURL) {
                duration = Float(audioFile.length) / Float(audioFile.processingFormat.sampleRate)
            }
            
            await MainActor.run {
                if duration > 0 {
                    adapter.prepareVisemeTimeline(text: text, duration: duration)
                }
                startAnimation(adapter: adapter)
            }
            
            await withCheckedContinuation { continuation in
                audioTracker.playAudio(url: wavURL) { [weak self] in
                    Task { @MainActor [weak self] in
                        self?.stopAnimation()
                        continuation.resume()
                    }
                }
            }
        } catch {
            print("❌ Conversation speech error: \(error.localizedDescription)")
        }
    }
    
    @MainActor
    private func updateGazeForSpeaker(speakerIndex: Int, participantCount: Int) {
        for i in 0..<participantCount {
            if i == speakerIndex {
                personas[i].adapter.resetGaze()
                personas[i].adapter.setSpeaking(true)
                personas[i].adapter.setListening(false)
            } else {
                let (h, v) = Self.gazeDirection(from: i, to: speakerIndex, participantCount: participantCount)
                personas[i].adapter.setGazeDirection(horizontal: h, vertical: v)
                personas[i].adapter.setSpeaking(false)
                personas[i].adapter.setListening(true)
            }
        }
    }
    
    private static func gazeDirection(from listener: Int, to speaker: Int, participantCount: Int) -> (horizontal: Float, vertical: Float) {
        let listenerCol: Float
        let listenerRow: Float
        let speakerCol: Float
        let speakerRow: Float
        
        if participantCount <= 2 {
            listenerCol = Float(listener)
            listenerRow = 0
            speakerCol = Float(speaker)
            speakerRow = 0
        } else {
            listenerCol = Float(listener % 2)
            listenerRow = Float(listener / 2)
            speakerCol = Float(speaker % 2)
            speakerRow = Float(speaker / 2)
        }
        
        let dx = speakerCol - listenerCol
        let dy = speakerRow - listenerRow
        let len = sqrt(dx * dx + dy * dy)
        guard len > 0 else { return (0, 0) }
        
        let horizontal = (dx / len) * 0.9
        let vertical = (-dy / len) * 0.85
        
        return (horizontal, vertical)
    }
    
    @MainActor
    private func startAnimation(adapter: BlendShapeAdapter) {
        stopAnimation()
        activeAdapter = adapter
        animationStartTime = Date()
        
        var frameCount = 0
        animationTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self = self, let adapter = self.activeAdapter else { return }
            let raw = self.audioTracker.currentAmplitude
            let amplitude = min(raw * 4.0, 1.0)
            let elapsed = Float(Date().timeIntervalSince(self.animationStartTime ?? Date()))
            adapter.setMouthFromTimeline(elapsed: elapsed, amplitude: amplitude)
            frameCount += 1
            if frameCount % 60 == 1 {
                print("🎤 \(self.currentSpeaker) f\(frameCount): amp=\(String(format: "%.2f", amplitude)) t=\(String(format: "%.1f", elapsed))s")
            }
        }
    }
    
    @MainActor
    private func stopAnimation() {
        animationTimer?.invalidate()
        animationTimer = nil
        activeAdapter?.resetAllMouthShapes()
        activeAdapter?.setSpeaking(false)
        activeAdapter = nil
    }
    
    @MainActor
    private func startIdleTimer(count: Int) {
        stopIdleTimer()
        let dt: Float = 1.0 / 30.0
        idleTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(dt), repeats: true) { [weak self] _ in
            guard let self = self else { return }
            for i in 0..<count {
                self.personas[i].adapter.tickIdle(deltaTime: dt)
            }
        }
    }
    
    @MainActor
    private func stopIdleTimer() {
        idleTimer?.invalidate()
        idleTimer = nil
    }
    
    // MARK: - Quartet Mode
    
    @Published var isSinging = false
    private var quartetEntries: [(personaIndex: Int, player: AVAudioPlayer, url: URL)] = []
    private var quartetTimer: Timer?
    
    func startQuartet(lyrics: String, count: Int) {
        guard !isSinging else { return }
        isSinging = true
        
        let participantCount = min(count, personas.count)
        startIdleTimer(count: participantCount)
        
        Task {
            var results: [(index: Int, url: URL, duration: Float)] = []
            
            await withTaskGroup(of: (Int, URL?, Float).self) { group in
                for i in 0..<participantCount {
                    let voice = await MainActor.run { personas[i].voice }
                    let rate = await MainActor.run { personas[i].rate }
                    let pitch = await MainActor.run { personas[i].pitchMultiplier }
                    group.addTask {
                        do {
                            let url = try await SpeechToWav.synthesizeSpeech(text: lyrics, voice: voice, rate: rate, pitchMultiplier: pitch)
                            var dur: Float = 0
                            if let af = try? AVAudioFile(forReading: url) {
                                dur = Float(af.length) / Float(af.processingFormat.sampleRate)
                            }
                            return (i, url, dur)
                        } catch {
                            return (i, nil, Float(0))
                        }
                    }
                }
                
                for await (idx, url, dur) in group {
                    if let url = url {
                        results.append((idx, url, dur))
                    }
                }
            }
            
            results.sort { $0.index < $1.index }
            
            await MainActor.run {
                for r in results {
                    personas[r.index].adapter.prepareVisemeTimeline(text: lyrics, duration: r.duration)
                    personas[r.index].adapter.setSpeaking(true)
                }
            }
            
            var entries: [(personaIndex: Int, player: AVAudioPlayer, url: URL)] = []
            for r in results {
                do {
                    let player = try AVAudioPlayer(contentsOf: r.url)
                    player.isMeteringEnabled = true
                    player.prepareToPlay()
                    entries.append((r.index, player, r.url))
                } catch {
                    print("❌ Quartet player error for persona \(r.index): \(error)")
                }
            }
            
            await MainActor.run {
                self.quartetEntries = entries
                
                for entry in entries {
                    entry.player.play()
                }
                
                let startTime = Date()
                
                self.quartetTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                    guard let self = self else { return }
                    let elapsed = Float(Date().timeIntervalSince(startTime))
                    
                    for entry in self.quartetEntries {
                        entry.player.updateMeters()
                        let power = entry.player.averagePower(forChannel: 0)
                        let linear = pow(10, power / 20)
                        let amplitude = min(linear * 4.0, 1.0)
                        self.personas[entry.personaIndex].adapter.setMouthFromTimeline(elapsed: elapsed, amplitude: amplitude)
                    }
                    
                    if self.quartetEntries.allSatisfy({ !$0.player.isPlaying }) {
                        self.stopQuartet()
                    }
                }
            }
        }
    }
    
    @MainActor
    func stopQuartet() {
        quartetTimer?.invalidate()
        quartetTimer = nil
        
        for entry in quartetEntries {
            entry.player.stop()
            try? FileManager.default.removeItem(at: entry.url)
        }
        quartetEntries = []
        
        let count = min(4, personas.count)
        for i in 0..<count {
            personas[i].adapter.resetAllMouthShapes()
            personas[i].adapter.setSpeaking(false)
        }
        
        stopIdleTimer()
        isSinging = false
    }
    
    // MARK: - Camera & Microphone (Eyes & Ears)
    
    @Published var isShowingCamera = false
    @Published var isListeningMic = false
    @Published var lastSnapshotDescription: String?
    
    func showCamera(camHost: String, visionModel: String, participantCount: Int) {
        guard !isShowingCamera else { return }
        isShowingCamera = true
        
        Task {
            defer { Task { @MainActor in self.isShowingCamera = false } }
            
            // 1. Get snapshot from cam-server
            guard let snapshotURL = URL(string: "http://\(camHost):7861/snapshot") else { return }
            
            do {
                var request = URLRequest(url: snapshotURL)
                request.timeoutInterval = 10
                let (data, _) = try await URLSession.shared.data(for: request)
                
                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let imageBase64 = json["image"] as? String else {
                    print("❌ Failed to parse snapshot response")
                    return
                }
                
                print("📷 Got snapshot, sending to vision model...")
                
                // 2. Send to llava for description
                let prompt = "You are watching a live TV talk show. The host is showing you something on camera. Describe what you see concisely in 1-2 sentences. Focus on the main subject."
                let result = await ollamaClient.chatWithVision(model: visionModel, prompt: prompt, imageBase64: imageBase64)
                
                guard case .success(let description) = result else {
                    if case .failure(let error) = result {
                        print("❌ Vision model error: \(error)")
                    }
                    return
                }
                
                let trimmed = description.trimmingCharacters(in: .whitespacesAndNewlines)
                print("📷 Vision: \(trimmed)")
                
                await MainActor.run {
                    lastSnapshotDescription = trimmed
                }
                
                // 3. Inject into conversation as a host action
                let hostMessage = "Host shows something on camera: \(trimmed)"
                let count = min(participantCount, personas.count)
                
                interjectionLock.lock()
                pendingInterjections.append(hostMessage)
                interjectionLock.unlock()
                
                await MainActor.run {
                    conversationLog.append(ConversationLine(speaker: "Camera", text: trimmed))
                }
                
            } catch {
                print("❌ Camera snapshot error: \(error)")
            }
        }
    }
    
    func listenToHost(camHost: String, participantCount: Int, seconds: Int = 5) {
        guard !isListeningMic else { return }
        isListeningMic = true
        
        Task {
            defer { Task { @MainActor in self.isListeningMic = false } }
            
            guard let listenURL = URL(string: "http://\(camHost):7861/listen?seconds=\(seconds)") else { return }
            
            do {
                var request = URLRequest(url: listenURL)
                request.httpMethod = "POST"
                request.timeoutInterval = TimeInterval(seconds + 15)
                
                print("🎤 Listening for \(seconds)s...")
                let (data, _) = try await URLSession.shared.data(for: request)
                
                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let text = json["text"] as? String, !text.isEmpty else {
                    print("❌ No speech detected or failed to parse")
                    return
                }
                
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                print("🎤 Heard: \(trimmed)")
                
                await MainActor.run {
                    self.injectHostMessage(trimmed, participantCount: participantCount)
                }
                
            } catch {
                print("❌ Listen error: \(error)")
            }
        }
    }
    
    // MARK: - Randomize Persona
    
    @Published var randomizingPersona: Set<Int> = []
    
    func randomizePersona(index: Int, ollamaModel: String, sdHost: String) {
        guard index < personas.count, !randomizingPersona.contains(index) else { return }
        randomizingPersona.insert(index)
        
        let persona = personas[index]
        
        Task {
            let characterMessages = [
                OllamaMessage(role: "system", content: """
                    You create fictional TV talk show characters. Output ONLY valid JSON with keys "name" and "description". \
                    The name should be a unique memorable first name. \
                    The description should be a 1-2 sentence personality description suitable as a system prompt. \
                    Example: {"name": "Zara", "description": "You are Zara, a fearless investigative journalist who always uncovers the truth. Keep responses to 1 sentence."}
                    """),
                OllamaMessage(role: "user", content: "Generate a random, creative talk show character. Be inventive — vary ages, backgrounds, attitudes, and quirks. Output only JSON.")
            ]
            
            let result = await ollamaClient.chat(model: ollamaModel, messages: characterMessages)
            
            var newName = persona.name
            var newPrompt = persona.systemPrompt
            
            if case .success(let raw) = result {
                let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if let data = cleaned.data(using: .utf8),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let name = json["name"] as? String,
                   let desc = json["description"] as? String {
                    newName = name
                    newPrompt = desc
                } else if let start = cleaned.firstIndex(of: "{"),
                          let end = cleaned.lastIndex(of: "}") {
                    let sub = String(cleaned[start...end])
                    if let data = sub.data(using: .utf8),
                       let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let name = json["name"] as? String,
                       let desc = json["description"] as? String {
                        newName = name
                        newPrompt = desc
                    }
                }
            }
            
            await MainActor.run {
                persona.name = newName
                persona.systemPrompt = newPrompt
                print("🎲 Randomized persona \(index): \(newName)")
            }
            
            let bgPrompt = await generateBackgroundPrompt(
                personaName: newName,
                personaDescription: newPrompt,
                ollamaModel: ollamaModel
            )
            
            if let image = await generateImage(prompt: bgPrompt, sdHost: sdHost) {
                await MainActor.run {
                    persona.backgroundImage = image
                    print("🎲 Background set for \(newName)")
                }
            }
            
            await MainActor.run {
                randomizingPersona.remove(index)
            }
        }
    }
    
    // MARK: - AI Background Generation
    
    @Published var isGeneratingBackgrounds = false
    
    func generateBackgrounds(sdHost: String, ollamaModel: String, count: Int) {
        guard !isGeneratingBackgrounds else { return }
        isGeneratingBackgrounds = true
        
        Task {
            for i in 0..<min(count, personas.count) {
                let persona = personas[i]
                let name = await MainActor.run { persona.name }
                let prompt = await MainActor.run { persona.systemPrompt }
                
                print("🎨 Generating background for \(name)...")
                
                let bgPrompt = await generateBackgroundPrompt(
                    personaName: name,
                    personaDescription: prompt,
                    ollamaModel: ollamaModel
                )
                
                if let image = await generateImage(prompt: bgPrompt, sdHost: sdHost) {
                    await MainActor.run {
                        persona.backgroundImage = image
                        print("🎨 Background set for \(name)")
                    }
                } else {
                    print("⚠️ Failed to generate background for \(name)")
                }
            }
            
            await MainActor.run {
                isGeneratingBackgrounds = false
            }
        }
    }
    
    private func generateBackgroundPrompt(personaName: String, personaDescription: String, ollamaModel: String) async -> String {
        let messages = [
            OllamaMessage(role: "system", content: "You generate short image prompts for Stable Diffusion. Output ONLY the prompt, nothing else. No quotes."),
            OllamaMessage(role: "user", content: "Generate a Stable Diffusion prompt for a TV talk show studio background that fits this character: \(personaName) - \(personaDescription). The background should be a professional studio set with dramatic lighting. No people or faces. Keep it under 40 words.")
        ]
        
        let result = await ollamaClient.chat(model: ollamaModel, messages: messages)
        switch result {
        case .success(let prompt):
            let cleaned = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            print("🎨 SD prompt for \(personaName): \(cleaned)")
            return cleaned
        case .failure:
            return "professional TV studio background, dramatic \(personaName) themed lighting, bokeh, cinematic, no people"
        }
    }
    
    private func generateImage(prompt: String, sdHost: String) async -> NSImage? {
        guard let url = URL(string: "http://\(sdHost):7860/generate") else { return nil }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 120
        
        let body: [String: Any] = [
            "prompt": prompt,
            "negative_prompt": "text, watermark, blurry, people, person, face, hands, fingers, ugly, deformed",
            "width": 768,
            "height": 768,
            "steps": 25
        ]
        
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let b64String = json["image"] as? String,
                  let imageData = Data(base64Encoded: b64String),
                  let image = NSImage(data: imageData) else { return nil }
            return image
        } catch {
            print("❌ SD generation error: \(error.localizedDescription)")
            return nil
        }
    }
}
