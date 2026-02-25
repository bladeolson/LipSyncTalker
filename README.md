# LipSync Talker

A macOS SwiftUI + SceneKit application that animates facial blend shapes in a USDZ model while speaking LLM responses from Ollama.

## Features

- **3D Model Animation**: Loads `LipSyncs.usdz` and animates facial blend shapes based on audio amplitude using SceneKit's native support.
- **LLM Integration**: Connects to Ollama API for generating conversational responses
- **Text-to-Speech**: Uses macOS `/usr/bin/say` to generate WAV audio files
- **Real-time Lip Sync**: Drives blend shape weights at ~60 Hz based on audio RMS amplitude
- **Smart Blend Shape Selection**: Automatically detects and uses mouth-related blend shapes, including "A##_" prefixed names common in character models.

## Requirements

- macOS 14.0+ (Sequoia)
- Xcode 15.0+
- Ollama server running at `http://Kokoro.local:11434` (or configured host/port)
- USDZ model file `LipSyncs.usdz` in the app bundle

## Setup

1. **Ensure Ollama is running** on your network at the configured host/port (default: `Kokoro.local:11434`)

2. **Verify USDZ model** is included in the app bundle:
   - The file `LipSyncs.usdz` should be in the `LipSyncTalker` directory
   - Xcode will automatically include it in the app bundle

3. **Build and run** the project in Xcode

## Usage

1. **Configure Ollama Settings**:
   - Enter the host (default: `Kokoro.local`)
   - Enter the port (default: `11434`)
   - Enter the model name (default: `llama3.1:8b`)
   - Click "Test Connection" to verify connectivity

2. **Send a prompt**:
   - Type your prompt in the text editor
   - Click "Send to Ollama" to get an LLM response and speak it with lip sync
   - Or click "Talk (local text)" to speak the prompt text directly without Ollama

3. **Monitor status**:
   - Check the status panel for:
     - Model loading status
     - Blend shape count
     - Selected mouth shape name
     - Ollama connection status
     - Speaking status

## Architecture

The application is built with SwiftUI for the UI and SceneKit for 3D rendering and animation.

- **`LipSyncTalkerApp.swift`**: Main entry point.
- **`ContentView.swift`**: Main UI, hosts the `SceneKitView` and controls.
- **`SceneKitView.swift`**: `NSViewRepresentable` wrapper for `SCNView`. Handles loading `LipSyncs.usdz`, setting up the SceneKit scene, camera, and lighting. It also ensures all model parts are visible and correctly scaled/positioned.
- **`OllamaClient.swift`**: Manages API calls to the local Ollama server.
- **`SpeechToWav.swift`**: Interfaces with `/usr/bin/say` for text-to-speech.
- **`AudioAmplitudeTracker.swift`**: Plays audio and calculates RMS amplitude for animation.
- **`BlendShapeAdapter.swift`**: Adapts `SCNNode` and `SCNMorpher` to control blend shapes. It identifies relevant blend shapes and applies weights.
- **`TalkController.swift`**: Orchestrates the entire process: LLM response -> TTS -> audio playback -> blend shape animation.

## Blend Shape Selection Logic

The `BlendShapeAdapter` attempts to find a suitable mouth-related blend shape using the following priority:

1. **Specific mouth shapes**: `A25_Jaw_Open` (highest priority), `Wide`, `Tight_O`, `Dental_Lip`, `Explosive`, `Jaw_Open`, `Mouth_Open`, `jawOpen`, `mouthOpen`, and other `A##_Mouth_...` or `A##_Jaw_...` prefixed shapes.
2. **Viseme patterns**: Any blend shape starting with `viseme` (e.g., `viseme_AA`, `viseme_CH`).
3. **Keyword matching**: Any blend shape containing `mouth`, `jaw`, `lip`, or `viseme`.
4. **Fallback**: If none found, uses the first available blend shape.
5. **Error**: If no blend shapes are found at all, shows an error in the UI and logs available shapes.

## Troubleshooting

### Model Not Loading / Black Screen / Distorted Graphics

- **Check console logs**: Look for "Failed to find LipSyncs.usdz" or "Failed to load USDZ file" errors.
- **Verify USDZ**: Ensure `LipSyncs.usdz` is in the `LipSyncTalker` directory and included in the app target's "Copy Bundle Resources".
- **Camera/Lighting**: The `SceneKitView` now includes robust camera positioning and lighting. If still black, check for "No camera node found" or "No character root node found" messages.
- **Distorted Graphics**: This usually means the camera is inside the model. The camera positioning logic has been improved to prevent this. Try zooming out with the scroll wheel or rotating the view with click-and-drag.
- **Partial Character**: If only parts are visible (e.g., pants, eyes), check the "Node Hierarchy" log in the console to understand the USDZ structure. The code attempts to make all nodes visible.

### No Blend Shapes Found

- **Check console**: All detected blend shape names are printed on load.
- **Verify USDZ**: Ensure the USDZ file actually contains blend shape data.
- **Check selection**: The status panel shows which mouth shape was selected (or error if none).

### Ollama Connection Issues

- **Verify server**: Ensure Ollama is running at the configured host/port.
- **Test connection**: Use the "Test Connection" button.
- **Check logs**: All HTTP requests are logged with method, URL, status code, and response preview.
- **405 errors**: If you see "Wrong method for endpoint", check that Ollama API endpoints match expected methods.

### Audio Issues

- **Permissions**: Ensure the app has microphone/audio permissions if needed.
- **TTS**: `/usr/bin/say` should be available (standard macOS command).
- **WAV generation**: Check console for errors from `say` command.

### Animation Not Working

- **Blend shape selection**: Check status panel to see if a mouth shape was found.
- **Amplitude**: Check if `currentAmplitude` is updating (you can add debug logging).
- **Timer**: Ensure the 60 Hz timer is running (check `isSpeaking` status).

## Development Notes

- **MainActor**: All SceneKit updates and UI updates are on `@MainActor`.
- **Animation rate**: ~60 Hz using `Timer.scheduledTimer`.
- **Amplitude smoothing**: Exponential smoothing with factor 0.2.
- **Audio format**: LEF32@22050 (Little-endian float 32-bit at 22050 Hz).
- **Error handling**: Comprehensive logging for all HTTP requests and errors.

## License

Created for LipSyncTalker project.
