import Foundation
import Combine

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
    
    var history: [OllamaMessage] = []
    
    init(id: Int, name: String, systemPrompt: String, voice: String, headModel: String) {
        self.id = id
        self.name = name
        self.systemPrompt = systemPrompt
        self.voice = voice
        self.headModel = headModel
    }
    
    func resetHistory() {
        history = [OllamaMessage(role: "system", content: systemPrompt)]
    }
}

class ConversationController: ObservableObject {
    private let ollamaClient: OllamaClient
    private let audioTracker: AudioAmplitudeTracker
    
    private var animationTimer: Timer?
    private var activeAdapter: BlendShapeAdapter?
    private var activeParticipantCount: Int = 0
    
    @Published var isConversing: Bool = false
    @Published var conversationLog: [ConversationLine] = []
    @Published var currentSpeaker: String = ""
    @Published var availableVoices: [String] = ["Samantha"]
    
    let personas: [Persona] = [
        Persona(id: 0, name: "Joan", systemPrompt: "You are Joan, a curious and enthusiastic person. Keep responses to 2-3 sentences.", voice: "Samantha", headModel: "head2"),
        Persona(id: 1, name: "Kama", systemPrompt: "You are Kama, a thoughtful and analytical person. Keep responses to 2-3 sentences.", voice: "Daniel", headModel: "Kama"),
        Persona(id: 2, name: "Head", systemPrompt: "You are Head, a witty comedian who loves making jokes. Keep responses to 2-3 sentences.", voice: "Fred", headModel: "head"),
        Persona(id: 3, name: "McGawski", systemPrompt: "You are McGawski, a wise and calm philosopher. Keep responses to 2-3 sentences.", voice: "Karen", headModel: "head3"),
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
        
        Task {
            await conversationLoop(ollamaModel: ollamaModel, count: count)
        }
    }
    
    func stopConversation() {
        isConversing = false
        Task { @MainActor in
            stopAnimation()
            currentSpeaker = ""
            for i in 0..<activeParticipantCount {
                personas[i].adapter.resetGaze()
            }
        }
    }
    
    private func conversationLoop(ollamaModel: String, count: Int) async {
        var turnIndex = 0
        
        while await MainActor.run(body: { isConversing }) {
            let persona = personas[turnIndex]
            let name = await MainActor.run { persona.name }
            let voice = await MainActor.run { persona.voice }
            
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
                
                await speakText(responseText, voice: voice, adapter: persona.adapter)
                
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
    
    private func speakText(_ text: String, voice: String, adapter: BlendShapeAdapter) async {
        do {
            let wavURL = try await SpeechToWav.synthesizeSpeech(text: text, voice: voice)
            
            await MainActor.run {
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
            } else {
                let (h, v) = Self.gazeDirection(from: i, to: speakerIndex, participantCount: participantCount)
                personas[i].adapter.setGazeDirection(horizontal: h, vertical: v)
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
        
        var frameCount = 0
        animationTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self = self, let adapter = self.activeAdapter else { return }
            let raw = self.audioTracker.currentAmplitude
            let amplitude = min(raw * 4.0, 1.0)
            adapter.setMouthOpenness(amplitude)
            frameCount += 1
            if frameCount % 60 == 1 {
                print("🎤 \(self.currentSpeaker) f\(frameCount): amp=\(String(format: "%.2f", amplitude))")
            }
        }
    }
    
    @MainActor
    private func stopAnimation() {
        animationTimer?.invalidate()
        animationTimer = nil
        activeAdapter?.resetAllMouthShapes()
        activeAdapter = nil
    }
}
