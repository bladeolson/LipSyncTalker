import SwiftUI
import SceneKit

enum AppMode: String, CaseIterable {
    case single = "Single"
    case conversation = "Conversation"
    case chatShow = "Chat Show"
    case quartet = "Quartet"
}

struct ContentView: View {
    @StateObject private var ollamaClient = OllamaClient()
    @StateObject private var audioTracker = AudioAmplitudeTracker()
    @StateObject private var blendShapeAdapter = BlendShapeAdapter()
    @StateObject private var talkController: TalkController
    @StateObject private var convoController: ConversationController
    
    @State private var host = "Kokoro.local"
    @State private var port = "11434"
    @State private var model = "llama3.1:8b"
    @State private var promptText = ""
    @State private var connectionStatus = "Not tested"
    @State private var modelLoaded = false
    @State private var selectedHead = "head"
    @State private var availableHeads: [String] = ["head"]
    @State private var appMode: AppMode = .single
    @State private var hostMessage = ""
    @State private var micPressStart: Date?
    @State private var isMicPressed = false
    
    init() {
        let client = OllamaClient()
        let tracker = AudioAmplitudeTracker()
        let adapter = BlendShapeAdapter()
        _ollamaClient = StateObject(wrappedValue: client)
        _audioTracker = StateObject(wrappedValue: tracker)
        _blendShapeAdapter = StateObject(wrappedValue: adapter)
        _talkController = StateObject(wrappedValue: TalkController(ollamaClient: client, audioTracker: tracker, blendShapeAdapter: adapter))
        _convoController = StateObject(wrappedValue: ConversationController(ollamaClient: client, audioTracker: tracker))
    }
    
    private var participantCount: Int {
        switch appMode {
        case .single: return 1
        case .conversation: return 2
        case .chatShow, .quartet: return 4
        }
    }
    
    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("LipSync Talker")
                        .font(.title)
                        .fontWeight(.bold)
                    
                    Picker("Mode", selection: $appMode) {
                        ForEach(AppMode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    
                    Divider()
                    
                    ollamaSettingsSection
                    
                    switch appMode {
                    case .single:
                        singleModeControls
                    case .conversation:
                        multiModeControls(count: 2)
                    case .chatShow:
                        multiModeControls(count: 4)
                    case .quartet:
                        quartetModeControls
                    }
                    
                    Spacer()
                }
                .padding()
            }
            .frame(width: 420)
            .background(Color(NSColor.controlBackgroundColor))
            
            Divider()
            
            stageView
        }
        .frame(minWidth: 1100, minHeight: 650)
        .onAppear {
            discoverHeadModels()
        }
    }
    
    // MARK: - Ollama Settings
    
    private var ollamaSettingsSection: some View {
        GroupBox("Ollama Settings") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Host:")
                    TextField("Host", text: $host)
                        .textFieldStyle(.roundedBorder)
                }
                HStack {
                    Text("Port:")
                    TextField("Port", text: $port)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 100)
                }
                HStack {
                    Text("Model:")
                    TextField("Model", text: $model)
                        .textFieldStyle(.roundedBorder)
                }
                HStack {
                    Button("Test Connection") {
                        Task { await testConnection() }
                    }
                    .buttonStyle(.borderedProminent)
                    
                    Text(connectionStatus)
                        .font(.caption)
                        .foregroundColor(connectionStatus == "Connected" ? .green : .secondary)
                }
            }
        }
    }
    
    // MARK: - Single Mode
    
    private var singleModeControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            GroupBox("Head Model") {
                Picker("Model:", selection: $selectedHead) {
                    ForEach(availableHeads, id: \.self) { Text($0).tag($0) }
                }
                .onChange(of: selectedHead) { modelLoaded = false }
            }
            
            GroupBox("Voice") {
                Picker("Voice:", selection: $talkController.selectedVoice) {
                    ForEach(talkController.availableVoices, id: \.self) { Text($0).tag($0) }
                }
            }
            
            GroupBox("Input") {
                VStack(alignment: .leading, spacing: 8) {
                    TextEditor(text: $promptText)
                        .frame(height: 80)
                        .border(Color.gray.opacity(0.3))
                    HStack {
                        Button("Send to Ollama") {
                            Task {
                                ollamaClient.updateSettings(host: host, port: Int(port) ?? 11434)
                                talkController.ttsHost = host
                                await talkController.speakWithOllama(prompt: promptText, model: model)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(talkController.isSpeaking || !modelLoaded)
                        
                        Button("Talk (local text)") {
                            talkController.ttsHost = host
                            Task { await talkController.speakLocalText(promptText) }
                        }
                        .buttonStyle(.bordered)
                        .disabled(talkController.isSpeaking || !modelLoaded)
                    }
                }
            }
            
            GroupBox("Response") {
                ScrollView {
                    Text(talkController.lastResponse.isEmpty ? "No response yet" : talkController.lastResponse)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                }
                .frame(height: 80)
                .background(Color.gray.opacity(0.1))
                .cornerRadius(4)
            }
            
            GroupBox("Status") {
                VStack(alignment: .leading, spacing: 4) {
                    StatusRow(label: "Model loaded:", value: modelLoaded ? "Yes" : "No")
                    StatusRow(label: "Blend shapes:", value: "\(blendShapeAdapter.blendShapeCount)")
                    if let ms = blendShapeAdapter.selectedMouthShapeName {
                        StatusRow(label: "Mouth shape:", value: ms)
                    }
                    StatusRow(label: "Speaking:", value: talkController.isSpeaking ? "Yes" : "No")
                }
                .font(.caption)
            }
        }
    }
    
    // MARK: - Multi-participant Mode (Conversation + Chat Show)
    
    private func multiModeControls(count: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(0..<count, id: \.self) { i in
                personaConfig(index: i)
            }
            
            GroupBox("AI Backgrounds") {
                HStack {
                    Button(convoController.isGeneratingBackgrounds ? "Generating..." : "Generate AI Backgrounds") {
                        let sdHost = host
                        convoController.generateBackgrounds(sdHost: sdHost, ollamaModel: model, count: count)
                    }
                    .buttonStyle(.bordered)
                    .disabled(convoController.isGeneratingBackgrounds)
                    
                    if convoController.isGeneratingBackgrounds {
                        ProgressView()
                            .scaleEffect(0.7)
                    }
                }
            }
            
            topicAndControls(count: count)
            conversationLogView(count: count)
        }
    }
    
    private func personaConfig(index: Int) -> some View {
        let persona = convoController.personas[index]
        let colors: [Color] = [.blue, .green, .orange, .purple]
        let color = colors[index % colors.count]
        
        let isRandomizing = convoController.randomizingPersona.contains(index)
        
        return GroupBox("Persona \(index + 1) — \(persona.name)") {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Name:")
                        .frame(width: 44, alignment: .leading)
                    TextField("Name", text: Binding(
                        get: { persona.name },
                        set: { persona.name = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)
                    
                    Button {
                        ollamaClient.updateSettings(host: host, port: Int(port) ?? 11434)
                        convoController.randomizePersona(index: index, ollamaModel: model, sdHost: host)
                    } label: {
                        if isRandomizing {
                            ProgressView()
                                .scaleEffect(0.6)
                                .frame(width: 20, height: 20)
                        } else {
                            Image(systemName: "dice.fill")
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isRandomizing || convoController.isConversing)
                    .help("Randomize character & background")
                }
                HStack {
                    Text("Head:")
                        .frame(width: 44, alignment: .leading)
                    Picker("", selection: Binding(
                        get: { persona.headModel },
                        set: { persona.headModel = $0 }
                    )) {
                        ForEach(availableHeads, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                }
                HStack {
                    Text("Voice:")
                        .frame(width: 44, alignment: .leading)
                    Picker("", selection: Binding(
                        get: { persona.voice },
                        set: { persona.voice = $0 }
                    )) {
                        ForEach(convoController.availableVoices, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                }
                HStack(spacing: 8) {
                    HStack(spacing: 4) {
                        Text("Rate:")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Slider(value: Binding(
                            get: { persona.rate },
                            set: { persona.rate = $0 }
                        ), in: 0.3...0.65, step: 0.01)
                        Text(String(format: "%.2f", persona.rate))
                            .font(.caption2)
                            .monospacedDigit()
                            .frame(width: 30)
                    }
                    HStack(spacing: 4) {
                        Text("Pitch:")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Slider(value: Binding(
                            get: { persona.pitchMultiplier },
                            set: { persona.pitchMultiplier = $0 }
                        ), in: 0.5...1.5, step: 0.01)
                        Text(String(format: "%.2f", persona.pitchMultiplier))
                            .font(.caption2)
                            .monospacedDigit()
                            .frame(width: 30)
                    }
                }
                
                TextEditor(text: Binding(
                    get: { persona.systemPrompt },
                    set: { persona.systemPrompt = $0 }
                ))
                .frame(height: 36)
                .border(color.opacity(0.4))
                .font(.caption)
                
                // Diagnostic: blend shape status
                HStack(spacing: 4) {
                    let count = persona.adapter.blendShapeCount
                    let mouth = persona.adapter.selectedMouthShapeName
                    if count > 0 {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                        Text("\(count) shapes, mouth: \(mouth ?? "none")")
                    } else if persona.headLoaded {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.red)
                        Text("No blend shapes found")
                    } else {
                        Image(systemName: "circle.dashed")
                            .foregroundColor(.gray)
                        Text("Loading...")
                    }
                }
                .font(.caption2)
            }
        }
    }
    
    private func topicAndControls(count: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupBox("Topic") {
                VStack(alignment: .leading, spacing: 8) {
                    TextEditor(text: $promptText)
                        .frame(height: 50)
                        .border(Color.gray.opacity(0.3))
                    
                    HStack {
                        if convoController.isConversing {
                            Button("Stop") {
                                convoController.stopConversation()
                            }
                            .buttonStyle(.bordered)
                            .tint(.red)
                        } else {
                            Button(count == 2 ? "Start Conversation" : "Start Chat Show") {
                                ollamaClient.updateSettings(host: host, port: Int(port) ?? 11434)
                                convoController.ttsHost = host
                                convoController.startConversation(topic: promptText, ollamaModel: model, participantCount: count)
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(promptText.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        
                        if !convoController.currentSpeaker.isEmpty {
                            Text("\(convoController.currentSpeaker) is speaking...")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            
            if convoController.isConversing {
                GroupBox("Host Interjection") {
                    HStack(spacing: 6) {
                        TextField("Ask a question or steer the conversation...", text: $hostMessage)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { sendHostMessage(count: count) }
                        
                        Button {
                            sendHostMessage(count: count)
                        } label: {
                            Image(systemName: "paperplane.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(hostMessage.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                
                GroupBox("Eyes & Ears") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Button {
                                ollamaClient.updateSettings(host: host, port: Int(port) ?? 11434)
                                convoController.showCamera(camHost: host, visionModel: "llava:7b", participantCount: count)
                            } label: {
                                HStack(spacing: 4) {
                                    if convoController.isShowingCamera {
                                        ProgressView().scaleEffect(0.6).frame(width: 14, height: 14)
                                    } else {
                                        Image(systemName: "camera.fill")
                                    }
                                    Text("Show Camera")
                                }
                            }
                            .buttonStyle(.bordered)
                            .disabled(convoController.isShowingCamera)
                            
                            pushToTalkButton(count: count)
                        }
                        
                        if let desc = convoController.lastSnapshotDescription {
                            Text(desc)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(3)
                        }
                        
                        if let heard = convoController.lastHeardHostText {
                            Text("Heard: \(heard)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(2)
                        }
                        
                        if let status = convoController.lastListenStatus {
                            Text(status)
                                .font(.caption2)
                                .foregroundColor(status.hasPrefix("Listen failed") ? .red : .secondary)
                        }
                    }
                }
            }
        }
    }
    
    private func sendHostMessage(count: Int) {
        let text = hostMessage.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        convoController.injectHostMessage(text, participantCount: count)
        hostMessage = ""
    }
    
    @ViewBuilder
    private var stageView: some View {
        switch appMode {
        case .single:
            SceneKitView(modelLoaded: $modelLoaded, blendShapeAdapter: blendShapeAdapter, modelName: selectedHead)
                .id(selectedHead)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .conversation:
            headsRow(indices: [0, 1])
                .overlay(alignment: .bottomTrailing) { cameraPiPOverlay }
        case .chatShow, .quartet:
            headsGrid
                .overlay(alignment: .bottomTrailing) { cameraPiPOverlay }
        }
    }
    
    @ViewBuilder
    private var cameraPiPOverlay: some View {
        if appMode != .single, convoController.lastSnapshotImage != nil || convoController.isShowingCamera {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "video.fill")
                    Text("Host Camera")
                        .font(.caption2)
                        .fontWeight(.semibold)
                }
                .foregroundColor(.white.opacity(0.9))
                
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.black.opacity(0.6))
                    
                    if let image = convoController.lastSnapshotImage {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ProgressView()
                            .scaleEffect(0.8)
                    }
                }
                .frame(width: 240, height: 135)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .padding(8)
            .background(Color.black.opacity(0.45))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.white.opacity(0.25), lineWidth: 1)
            )
            .padding(16)
        }
    }

    private func pushToTalkButton(count: Int) -> some View {
        let activelyPressing = isMicPressed && !convoController.isListeningMic
        let isBusy = convoController.isListeningMic
        
        return HStack(spacing: 4) {
            if isBusy {
                ProgressView().scaleEffect(0.6).frame(width: 14, height: 14)
            } else {
                Image(systemName: activelyPressing ? "mic.circle.fill" : "mic.fill")
            }
            Text(isBusy ? "Transcribing..." : (activelyPressing ? "Release to Send" : "Hold to Talk"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(activelyPressing ? Color.red.opacity(0.2) : Color.gray.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(activelyPressing ? Color.red.opacity(0.65) : Color.gray.opacity(0.35), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .allowsHitTesting(!isBusy)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    beginPushToTalkPress()
                }
                .onEnded { _ in
                    endPushToTalkPress(count: count)
                }
        )
        .help("Press and hold to capture host speech, then release to send")
    }

    private func beginPushToTalkPress() {
        guard !convoController.isListeningMic, !isMicPressed else { return }
        isMicPressed = true
        micPressStart = Date()
    }

    private func endPushToTalkPress(count: Int) {
        guard isMicPressed else { return }
        isMicPressed = false
        
        let heldSeconds = Date().timeIntervalSince(micPressStart ?? Date())
        micPressStart = nil
        
        let listenSeconds = max(1, min(20, Int(ceil(heldSeconds))))
        convoController.listenToHost(camHost: host, participantCount: count, seconds: listenSeconds)
    }
    
    // MARK: - Quartet Mode
    
    private var quartetModeControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(0..<4, id: \.self) { i in
                personaConfig(index: i)
            }
            
            GroupBox("Lyrics") {
                VStack(alignment: .leading, spacing: 8) {
                    TextEditor(text: $promptText)
                        .frame(height: 80)
                        .border(Color.gray.opacity(0.3))
                        .font(.body)
                    
                    HStack {
                        if convoController.isSinging {
                            Button("Stop") {
                                convoController.stopQuartet()
                            }
                            .buttonStyle(.bordered)
                            .tint(.red)
                            
                            Text("Singing...")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        } else {
                            Button("Sing Together") {
                                convoController.startQuartet(lyrics: promptText, count: 4)
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(promptText.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                }
            }
        }
    }
    
    private func conversationLogView(count: Int) -> some View {
        let colors: [Color] = [.blue, .green, .orange, .purple]
        
        return GroupBox(count == 2 ? "Conversation" : "Chat Show Log") {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(convoController.conversationLog) { line in
                            HStack(alignment: .top, spacing: 6) {
                                let idx = convoController.personas.prefix(count).firstIndex { $0.name == line.speaker } ?? 0
                                Text("\(line.speaker):")
                                    .fontWeight(.semibold)
                                    .foregroundColor(colors[idx % colors.count])
                                    .frame(width: 60, alignment: .trailing)
                                Text(line.text)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .font(.caption)
                            .id(line.id)
                        }
                    }
                    .padding(6)
                }
                .frame(height: 120)
                .background(Color.gray.opacity(0.1))
                .cornerRadius(4)
                .onChange(of: convoController.conversationLog.count) {
                    if let last = convoController.conversationLog.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
        }
    }
    
    // MARK: - Head Views
    
    private func headCell(index: Int) -> some View {
        let persona = convoController.personas[index]
        let colors: [Color] = [.blue, .green, .orange, .purple]
        let color = colors[index % colors.count]
        let isSpeaking = convoController.currentSpeaker == persona.name
        
        return VStack(spacing: 0) {
            Text(persona.name)
                .font(.caption)
                .fontWeight(.bold)
                .foregroundColor(isSpeaking ? color : .secondary)
                .padding(.top, 4)
            SceneKitView(
                modelLoaded: Binding(
                    get: { persona.headLoaded },
                    set: { persona.headLoaded = $0 }
                ),
                blendShapeAdapter: persona.adapter,
                modelName: persona.headModel,
                backgroundIndex: index,
                backgroundImage: persona.backgroundImage
            )
            .id("p\(index)-\(persona.headModel)")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(isSpeaking ? color : Color.clear, lineWidth: 2)
        )
    }
    
    private func headsRow(indices: [Int]) -> some View {
        HStack(spacing: 2) {
            ForEach(indices, id: \.self) { i in
                headCell(index: i)
            }
        }
    }
    
    private var headsGrid: some View {
        VStack(spacing: 2) {
            headsRow(indices: [0, 1])
            headsRow(indices: [2, 3])
        }
    }
    
    // MARK: - Helpers
    
    private func discoverHeadModels() {
        guard let resourcePath = Bundle.main.resourcePath else { return }
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(atPath: resourcePath) else { return }
        
        let glbFiles = files
            .filter { $0.hasSuffix(".glb") }
            .map { String($0.dropLast(4)) }
            .sorted()
        
        if !glbFiles.isEmpty {
            availableHeads = glbFiles
            if !glbFiles.contains(selectedHead) {
                selectedHead = glbFiles[0]
            }
        }
    }
    
    private func testConnection() async {
        ollamaClient.updateSettings(host: host, port: Int(port) ?? 11434)
        talkController.refreshVoices(host: host)
        convoController.refreshVoices(host: host)
        let result = await ollamaClient.testConnection()
        switch result {
        case .success:
            connectionStatus = "Connected"
        case .failure(let error):
            connectionStatus = (error as NSError).code == 405
                ? "Wrong method for endpoint"
                : "Error: \(error.localizedDescription)"
        }
    }
}

struct StatusRow: View {
    let label: String
    let value: String
    var isError: Bool = false
    
    var body: some View {
        HStack {
            Text(label)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .foregroundColor(isError ? .red : .primary)
        }
    }
}

#Preview {
    ContentView()
}
