import Foundation
import AVFoundation
import Combine
import Accelerate

class AudioAmplitudeTracker: ObservableObject {
    private var audioEngine: AVAudioEngine!
    private var audioPlayerNode: AVAudioPlayerNode!
    private var audioFile: AVAudioFile?
    private var mixerTapInstalled = false
    private var playCount = 0
    
    @Published var currentAmplitude: Float = 0.0
    private var smoothedAmplitude: Float = 0.0
    private let attackFactor: Float = 0.7
    private let releaseFactor: Float = 0.35
    
    init() {
        setupAudioEngine()
    }
    
    private func setupAudioEngine() {
        audioEngine = AVAudioEngine()
        audioPlayerNode = AVAudioPlayerNode()
        audioEngine.attach(audioPlayerNode)
        
        let mixer = audioEngine.mainMixerNode
        audioEngine.connect(audioPlayerNode, to: mixer, format: mixer.outputFormat(forBus: 0))
        
        installTap()
        
        do {
            try audioEngine.start()
            print("✅ Audio engine started")
        } catch {
            print("❌ Could not start audio engine: \(error.localizedDescription)")
        }
    }
    
    private func installTap() {
        let mixer = audioEngine.mainMixerNode
        if mixerTapInstalled {
            mixer.removeTap(onBus: 0)
            mixerTapInstalled = false
        }
        let bufferSize: AVAudioFrameCount = 512
        mixer.installTap(onBus: 0, bufferSize: bufferSize, format: mixer.outputFormat(forBus: 0)) { [weak self] buffer, _ in
            self?.processAudioBuffer(buffer)
        }
        mixerTapInstalled = true
    }
    
    private func ensureEngineRunning() {
        if !audioEngine.isRunning {
            print("⚠️ Audio engine stopped — restarting...")
            do {
                try audioEngine.start()
                print("✅ Audio engine restarted")
            } catch {
                print("❌ Failed to restart audio engine: \(error.localizedDescription)")
            }
        }
    }
    
    private func processAudioBuffer(_ buffer: AVAudioPCMBuffer) {
        guard let channelData = buffer.floatChannelData else { return }
        let channelDataPointer = channelData[0]
        
        var rms: Float = 0.0
        vDSP_rmsqv(channelDataPointer, 1, &rms, vDSP_Length(buffer.frameLength))
        
        DispatchQueue.main.async {
            let scaled = rms * 2.5
            let factor = scaled > self.smoothedAmplitude ? self.attackFactor : self.releaseFactor
            self.smoothedAmplitude = self.smoothedAmplitude + (scaled - self.smoothedAmplitude) * factor
            self.currentAmplitude = min(1.0, max(0.0, self.smoothedAmplitude))
        }
    }
    
    func playAudio(url: URL, completion: @escaping () -> Void) {
        ensureEngineRunning()
        
        // Reset the player node cleanly before each new playback
        audioPlayerNode.stop()
        audioPlayerNode.reset()
        currentAmplitude = 0.0
        smoothedAmplitude = 0.0
        
        // Periodically reinstall the tap to prevent stale state
        playCount += 1
        if playCount % 8 == 0 {
            installTap()
        }
        
        do {
            audioFile = try AVAudioFile(forReading: url)
            guard let file = audioFile else {
                completion()
                return
            }
            
            audioPlayerNode.scheduleFile(file, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                DispatchQueue.main.async {
                    self?.currentAmplitude = 0.0
                    self?.smoothedAmplitude = 0.0
                    completion()
                    print("✅ Audio playback finished.")
                    
                    do {
                        try FileManager.default.removeItem(at: url)
                        print("🗑️ Removed temporary audio file: \(url.lastPathComponent)")
                    } catch {
                        print("❌ Failed to remove temporary audio file: \(error.localizedDescription)")
                    }
                }
            }
            
            audioPlayerNode.play()
            print("▶️ Playing audio from: \(url.lastPathComponent)")
        } catch {
            print("❌ Could not load or play audio file: \(error.localizedDescription)")
            completion()
        }
    }
    
    func stopAudio() {
        audioPlayerNode.stop()
        audioPlayerNode.reset()
        currentAmplitude = 0.0
        smoothedAmplitude = 0.0
    }
}
