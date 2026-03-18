import SceneKit
import Foundation
import Combine

class BlendShapeAdapter: ObservableObject {
    private var allMorphers: [(morpher: SCNMorpher, nameToIndex: [String: Int])] = []
    private var faceMorphers: [(morpher: SCNMorpher, nameToIndex: [String: Int])] = []
    private var teethMorphers: [(morpher: SCNMorpher, nameToIndex: [String: Int])] = []
    private var isFullBody = false
    private var blendShapeNames: [String] = []
    private var selectedMouthShape: String?
    
    private var nameMap: [String: String] = [:]
    private var headTurnNode: SCNNode?
    private var originalHeadEulerAngles = SCNVector3Zero
    
    private static let aliases: [String: [String]] = [
        // Jaw
        "jawOpen":              ["jawOpen", "A25_Jaw_Open", "Jaw_Open", "mouthOpen", "Mouth_Open"],
        "jawForward":           ["jawForward", "A26_Jaw_Forward", "Jaw_Forward"],
        // Mouth – core
        "mouthFunnel":          ["mouthFunnel", "A29_Mouth_Funnel", "Mouth_Funnel_Up_L", "Tight_O"],
        "mouthPucker":          ["mouthPucker", "A30_Mouth_Pucker", "Mouth_Pucker_Up_L", "Mouth_Pucker"],
        "mouthClose":           ["mouthClose", "A37_Mouth_Close", "Mouth_Close", "Mouth_Lips_Tight"],
        // Smile / Frown
        "mouthSmileLeft":       ["mouthSmileLeft", "mouthSmile", "mouthSmile_L", "A38_Mouth_Smile_Left", "Mouth_Smile_L"],
        "mouthSmileRight":      ["mouthSmileRight", "mouthSmile", "mouthSmile_R", "A39_Mouth_Smile_Right", "Mouth_Smile_R"],
        "mouthFrownLeft":       ["mouthFrownLeft", "mouthFrown_L", "A40_Mouth_Frown_Left", "Mouth_Frown_L"],
        "mouthFrownRight":      ["mouthFrownRight", "mouthFrown_R", "A41_Mouth_Frown_Right", "Mouth_Frown_R"],
        // Dimple
        "mouthDimpleLeft":      ["mouthDimpleLeft", "mouthDimple_L", "A42_Mouth_Dimple_Left", "Mouth_Dimple_L"],
        "mouthDimpleRight":     ["mouthDimpleRight", "mouthDimple_R", "A43_Mouth_Dimple_Right", "Mouth_Dimple_R"],
        // Stretch
        "mouthStretchLeft":     ["mouthStretchLeft", "mouthStretch_L", "A50_Mouth_Stretch_Left", "Mouth_Stretch_L", "Mouth_Widen"],
        "mouthStretchRight":    ["mouthStretchRight", "mouthStretch_R", "A51_Mouth_Stretch_Right", "Mouth_Stretch_R"],
        // Roll
        "mouthRollLower":       ["mouthRollLower", "A34_Mouth_Roll_Lower", "Mouth_Roll_In_Lower_L", "Mouth_Bottom_Lip_Under"],
        "mouthRollUpper":       ["mouthRollUpper", "A33_Mouth_Roll_Upper", "Mouth_Roll_In_Upper_L", "Mouth_Top_Lip_Under"],
        // Shrug
        "mouthShrugLower":      ["mouthShrugLower", "A36_Mouth_Shrug_Lower", "Mouth_Shrug_Lower", "Mouth_Drop_Lower"],
        "mouthShrugUpper":      ["mouthShrugUpper", "A35_Mouth_Shrug_Upper", "Mouth_Shrug_Upper", "Mouth_Drop_Upper"],
        // Press
        "mouthPressLeft":       ["mouthPressLeft", "mouthPress_L", "A48_Mouth_Press_Left", "Mouth_Press_L", "Mouth_Plosive"],
        "mouthPressRight":      ["mouthPressRight", "mouthPress_R", "A49_Mouth_Press_Right", "Mouth_Press_R"],
        // Lower-down / Upper-up
        "mouthLowerDownLeft":   ["mouthLowerDownLeft", "mouthLowerDown_L", "A46_Mouth_Lower_Down_Left", "Mouth_Down_Lower_L"],
        "mouthLowerDownRight":  ["mouthLowerDownRight", "mouthLowerDown_R", "A47_Mouth_Lower_Down_Right", "Mouth_Down_Lower_R"],
        "mouthUpperUpLeft":     ["mouthUpperUpLeft", "mouthUpperUp_L", "A44_Mouth_Upper_Up_Left", "Mouth_Up_Upper_L"],
        "mouthUpperUpRight":    ["mouthUpperUpRight", "mouthUpperUp_R", "A45_Mouth_Upper_Up_Right", "Mouth_Up_Upper_R"],
        // Brow
        "browInnerUp":          ["browInnerUp", "A01_Brow_Inner_Up", "Brow_Raise_Inner_L"],
        "browDownLeft":         ["browDownLeft", "browDown_L", "A03_Brow_Down_Left", "Brow_Drop_L"],
        "browDownRight":        ["browDownRight", "browDown_R", "A04_Brow_Down_Right", "Brow_Drop_R"],
        "browOuterUpLeft":      ["browOuterUpLeft", "browOuterUp_L", "A05_Brow_Outer_Up_Left", "Brow_Raise_Outer_L"],
        "browOuterUpRight":     ["browOuterUpRight", "browOuterUp_R", "A06_Brow_Outer_Up_Right", "Brow_Raise_Outer_R"],
        // Eye blink / squint / wide
        "eyeBlinkLeft":         ["eyeBlinkLeft", "eyeBlink_L", "A07_Eye_Blink_Left", "Eye_Blink_L"],
        "eyeBlinkRight":        ["eyeBlinkRight", "eyeBlink_R", "A08_Eye_Blink_Right", "Eye_Blink_R"],
        "eyeSquintLeft":        ["eyeSquintLeft", "eyeSquint_L", "A11_Eye_Squint_Left", "Eye_Squint_L"],
        "eyeSquintRight":       ["eyeSquintRight", "eyeSquint_R", "A12_Eye_Squint_Right", "Eye_Squint_R"],
        "eyeWideLeft":          ["eyeWideLeft", "eyeWide_L", "A09_Eye_Wide_Left", "Eye_Wide_L"],
        "eyeWideRight":         ["eyeWideRight", "eyeWide_R", "A10_Eye_Wide_Right", "Eye_Wide_R"],
        // Cheek / nose
        "cheekSquintLeft":      ["cheekSquintLeft", "cheekSquint_L", "A19_Cheek_Squint_Left", "Cheek_Raise_L"],
        "cheekSquintRight":     ["cheekSquintRight", "cheekSquint_R", "A20_Cheek_Squint_Right", "Cheek_Raise_R"],
        "noseSneerLeft":        ["noseSneerLeft", "noseSneer_L", "A21_Nose_Sneer_Left", "Nose_Sneer_L"],
        "noseSneerRight":       ["noseSneerRight", "noseSneer_R", "A22_Nose_Sneer_Right", "Nose_Sneer_R"],
        // Eye gaze  (CC3: Eye_{side}_Look_{dir})
        "eyeLookInLeft":        ["eyeLookInLeft", "eyeLookIn_L", "Eye_L_Look_R"],
        "eyeLookOutLeft":       ["eyeLookOutLeft", "eyeLookOut_L", "Eye_L_Look_L"],
        "eyeLookUpLeft":        ["eyeLookUpLeft", "eyeLookUp_L", "Eye_L_Look_Up"],
        "eyeLookDownLeft":      ["eyeLookDownLeft", "eyeLookDown_L", "Eye_L_Look_Down"],
        "eyeLookInRight":       ["eyeLookInRight", "eyeLookIn_R", "Eye_R_Look_L"],
        "eyeLookOutRight":      ["eyeLookOutRight", "eyeLookOut_R", "Eye_R_Look_R"],
        "eyeLookUpRight":       ["eyeLookUpRight", "eyeLookUp_R", "Eye_R_Look_Up"],
        "eyeLookDownRight":     ["eyeLookDownRight", "eyeLookDown_R", "Eye_R_Look_Down"],
        // CC3 visemes (V_ prefix)
        "cc3_Open":             ["V_Open", "Open"],
        "cc3_Explosive":        ["V_Explosive", "Explosive"],
        "cc3_Dental_Lip":       ["V_Dental_Lip", "Dental_Lip"],
        "cc3_Tight_O":          ["V_Tight_O", "Tight_O"],
        "cc3_Tight":            ["V_Tight", "Tight"],
        "cc3_Wide":             ["V_Wide", "Wide"],
        "cc3_Affricate":        ["V_Affricate", "Affricate"],
        "cc3_Lip_Open":         ["V_Lip_Open", "Lip_Open"],
    ]
    
    private struct VisemePose {
        let shapes: [String: Float]
    }
    
    private let arkitPoses: [VisemePose] = [
        VisemePose(shapes: [
            "jawOpen": 0.8,
            "mouthLowerDownLeft": 0.4, "mouthLowerDownRight": 0.4,
            "mouthShrugLower": 0.2
        ]),
        VisemePose(shapes: [
            "jawOpen": 0.5,
            "mouthFunnel": 0.7,
            "mouthPucker": 0.3
        ]),
        VisemePose(shapes: [
            "jawOpen": 0.25,
            "mouthStretchLeft": 0.5, "mouthStretchRight": 0.5,
            "mouthSmileLeft": 0.2, "mouthSmileRight": 0.2
        ]),
        VisemePose(shapes: [
            "jawOpen": 0.08,
            "mouthClose": 0.5,
            "mouthPressLeft": 0.4, "mouthPressRight": 0.4,
            "mouthRollLower": 0.2, "mouthRollUpper": 0.2
        ]),
        VisemePose(shapes: [
            "jawOpen": 0.2,
            "mouthLowerDownLeft": 0.3, "mouthLowerDownRight": 0.3,
            "mouthUpperUpLeft": 0.3, "mouthUpperUpRight": 0.3,
            "mouthShrugUpper": 0.35
        ]),
        VisemePose(shapes: [
            "jawOpen": 0.35,
            "mouthFunnel": 0.15,
            "mouthLowerDownLeft": 0.25, "mouthLowerDownRight": 0.25
        ]),
    ]
    
    private let cc3Poses: [VisemePose] = [
        VisemePose(shapes: ["cc3_Open": 1.0, "jawOpen": 0.55, "mouthLowerDownLeft": 0.2, "mouthLowerDownRight": 0.2]),
        VisemePose(shapes: ["cc3_Tight_O": 1.0, "jawOpen": 0.35, "mouthFunnel": 0.3]),
        VisemePose(shapes: ["cc3_Wide": 1.0, "jawOpen": 0.2, "mouthStretchLeft": 0.2, "mouthStretchRight": 0.2]),
        VisemePose(shapes: ["cc3_Explosive": 1.0, "mouthClose": 0.3, "mouthPressLeft": 0.2, "mouthPressRight": 0.2]),
        VisemePose(shapes: ["cc3_Dental_Lip": 1.0, "jawOpen": 0.15, "mouthUpperUpLeft": 0.15, "mouthUpperUpRight": 0.15]),
        VisemePose(shapes: ["cc3_Affricate": 0.9, "jawOpen": 0.2, "mouthStretchLeft": 0.15, "mouthStretchRight": 0.15]),
        VisemePose(shapes: ["cc3_Lip_Open": 0.9, "jawOpen": 0.4, "mouthLowerDownLeft": 0.15, "mouthLowerDownRight": 0.15]),
        VisemePose(shapes: ["cc3_Tight": 1.0, "mouthClose": 0.2]),
    ]
    
    private var activePoses: [VisemePose] = []
    private var useCC3Poses = false
    
    private var currentPoseIndex: Int = 0
    private var currentWeights: [String: Float] = [:]
    private var targetWeights: [String: Float] = [:]
    private var poseTimer: Float = 0
    private var poseDuration: Float = 0.12
    private var prevAmplitude: Float = 0
    private var amplitudeVelocity: Float = 0
    private var activeCanonicalNames: Set<String> = []
    
    // MARK: - Text-driven viseme timeline
    
    private struct VisemeKeyframe {
        let time: Float
        let poseIndex: Int
    }
    
    private var visemeTimeline: [VisemeKeyframe] = []
    private var visemeDuration: Float = 0
    private var useTextVisemes = false
    
    // MARK: - Idle expression state
    
    private struct IdleExpression {
        let shapes: [String: Float]
        let durationRange: ClosedRange<Float>
    }
    
    private(set) var isListening = false
    private(set) var isSpeaking = false
    
    private var blinkPhase: Float = 0
    private var nextBlinkTime: Float = 3.0
    private var blinkWeight: Float = 0
    private var isBlinking = false
    
    private var idleExpressionIndex: Int = 0
    private var idleExpressionTimer: Float = 0
    private var idleExpressionDuration: Float = 2.0
    private var idleCurrentWeights: [String: Float] = [:]
    private var idleTargetWeights: [String: Float] = [:]
    private var activeIdleNames: Set<String> = []
    
    private var microNodTimer: Float = 0
    private var nextNodTime: Float = 4.0
    private var nodPhase: Float = -1
    
    private var currentGazePitch: CGFloat = 0
    private var currentGazeYaw: CGFloat = 0
    
    private static let idleExpressions: [IdleExpression] = [
        IdleExpression(shapes: [:], durationRange: 2.0...4.0),
        IdleExpression(shapes: ["browInnerUp": 0.15, "browOuterUpLeft": 0.1, "browOuterUpRight": 0.1], durationRange: 1.5...3.0),
        IdleExpression(shapes: ["mouthSmileLeft": 0.08, "mouthSmileRight": 0.08], durationRange: 2.0...3.5),
        IdleExpression(shapes: ["browDownLeft": 0.1, "browDownRight": 0.1], durationRange: 1.0...2.0),
        IdleExpression(shapes: ["mouthSmileLeft": 0.12, "mouthSmileRight": 0.12, "eyeSquintLeft": 0.08, "eyeSquintRight": 0.08], durationRange: 1.5...3.0),
    ]
    
    private static let listeningExpressions: [IdleExpression] = [
        IdleExpression(shapes: [:], durationRange: 0.8...1.5),
        IdleExpression(shapes: ["browInnerUp": 0.3, "browOuterUpLeft": 0.2, "browOuterUpRight": 0.2], durationRange: 0.8...2.0),
        IdleExpression(shapes: ["mouthSmileLeft": 0.18, "mouthSmileRight": 0.18, "cheekSquintLeft": 0.1, "cheekSquintRight": 0.1, "browInnerUp": 0.08], durationRange: 1.0...2.5),
        IdleExpression(shapes: ["browDownLeft": 0.18, "browDownRight": 0.18, "eyeSquintLeft": 0.1, "eyeSquintRight": 0.1], durationRange: 1.0...2.0),
        IdleExpression(shapes: ["mouthSmileLeft": 0.25, "mouthSmileRight": 0.25, "eyeSquintLeft": 0.15, "eyeSquintRight": 0.15, "cheekSquintLeft": 0.12, "cheekSquintRight": 0.12], durationRange: 1.5...2.5),
        IdleExpression(shapes: ["browInnerUp": 0.35, "browOuterUpLeft": 0.25, "browOuterUpRight": 0.25, "eyeWideLeft": 0.12, "eyeWideRight": 0.12], durationRange: 0.6...1.2),
        IdleExpression(shapes: ["browOuterUpLeft": 0.25, "browDownRight": 0.08, "mouthSmileLeft": 0.1, "noseSneerRight": 0.06], durationRange: 0.8...1.5),
        IdleExpression(shapes: ["mouthSmileLeft": 0.15, "mouthSmileRight": 0.15, "browInnerUp": 0.2, "noseSneerLeft": 0.05, "noseSneerRight": 0.05], durationRange: 1.2...2.0),
    ]
    
    var blendShapeCount: Int { blendShapeNames.count }
    var selectedMouthShapeName: String? { selectedMouthShape }
    
    func setup(with rootNode: SCNNode) {
        allMorphers = []
        faceMorphers = []
        teethMorphers = []
        isFullBody = hasBodySkeleton(in: rootNode)
        
        collectAllMorphers(in: rootNode)
        
        guard !allMorphers.isEmpty else {
            print("⚠️ No SCNNode with SCNMorpher found in hierarchy.")
            return
        }
        
        if faceMorphers.isEmpty {
            faceMorphers = allMorphers
            print("📋 No dedicated face morphers found — using all morphers for face shapes")
        }
        
        let primaryMorpher = allMorphers.max(by: { $0.morpher.targets.count < $1.morpher.targets.count })!.morpher
        primaryMorpher.calculationMode = .additive
        
        print("📋 Primary SCNMorpher has \(primaryMorpher.targets.count) blend shape targets")
        print("📋 Total morphers: \(allMorphers.count) all, \(faceMorphers.count) face, \(teethMorphers.count) teeth, fullBody=\(isFullBody)")
        
        extractAllBlendShapeNames()
        
        // Set additive mode on all morphers
        for entry in allMorphers { entry.morpher.calculationMode = .additive }
        for entry in teethMorphers { entry.morpher.calculationMode = .additive }
        
        buildNameMap()
        
        let hasV_Visemes = blendShapeNames.contains(where: { $0.hasPrefix("V_") && $0 != "V_None" })
        useCC3Poses = hasV_Visemes && nameMap["cc3_Open"] != nil
        activePoses = useCC3Poses ? cc3Poses : arkitPoses
        print("📋 Using \(useCC3Poses ? "CC3" : "ARKit") viseme poses\(hasV_Visemes ? "" : " (no V_ visemes found)")")
        
        let poseKeys = Set(activePoses.flatMap { $0.shapes.keys })
        let resolved = poseKeys.filter { nameMap[$0] != nil }.sorted()
        let missing = poseKeys.filter { nameMap[$0] == nil }.sorted()
        print("📋 \(blendShapeNames.count) morph targets, \(nameMap.count) mapped canonical names")
        if !missing.isEmpty {
            print("⚠️ Pose shapes NOT mapped: \(missing.joined(separator: ", "))")
        }
        print("✅ Pose shapes mapped: \(resolved.joined(separator: ", "))")
        selectMouthShape()
        
        if let primaryNode = findPrimaryMorpherNode(in: rootNode) {
            headTurnNode = findHeadTurnNode(from: primaryNode, sceneRoot: rootNode)
            originalHeadEulerAngles = headTurnNode?.eulerAngles ?? SCNVector3Zero
            print("🔄 Head turn node: \"\(headTurnNode?.name ?? "unnamed")\"")
        }
        
        if selectedMouthShape != nil {
            let jawName = resolve("jawOpen") ?? "?"
            print("🧪 Testing morpher: pulsing \(jawName) to 1.0 across \(allMorphers.count) morphers")
            setCanonical("jawOpen", value: 1.0)
            setTeethCanonical("jawOpen", value: 1.0)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.resetAllMouthShapes()
                print("🧪 Test pulse reset")
            }
        }
    }
    
    private func collectAllMorphers(in node: SCNNode) {
        if let morpher = node.morpher, morpher.targets.count > 0 {
            var nameToIdx: [String: Int] = [:]
            for (i, target) in morpher.targets.enumerated() {
                if let name = target.name { nameToIdx[name] = i }
            }
            
            let nodeName = (node.name ?? "").lowercased()
            let parentName = (node.parent?.name ?? "").lowercased()
            let isTeeth = nodeName.contains("teeth") || parentName.contains("teeth")
            
            if isTeeth {
                teethMorphers.append((morpher: morpher, nameToIndex: nameToIdx))
                print("🦷 Teeth morpher on \"\(node.name ?? "?")\": \(morpher.targets.count) targets")
            } else {
                allMorphers.append((morpher: morpher, nameToIndex: nameToIdx))
                
                let isFace = nodeName.contains("head") || nodeName.contains("face")
                    || parentName.contains("head") || parentName.contains("face")
                    || nameToIdx.keys.contains(where: { $0.hasPrefix("V_") || $0.contains("Jaw_Open") || $0.contains("jawOpen") })
                
                if isFace {
                    faceMorphers.append((morpher: morpher, nameToIndex: nameToIdx))
                    print("😊 Face morpher on \"\(node.name ?? "?")\": \(morpher.targets.count) targets")
                } else {
                    print("📦 Body morpher on \"\(node.name ?? "?")\": \(morpher.targets.count) targets")
                }
            }
        }
        for child in node.childNodes {
            collectAllMorphers(in: child)
        }
    }
    
    private func buildNameMap() {
        nameMap = [:]
        let available = Set(blendShapeNames)
        
        for (canonical, candidates) in Self.aliases {
            for candidate in candidates {
                if available.contains(candidate) {
                    nameMap[canonical] = candidate
                    break
                }
            }
        }
        
        let mapped = nameMap.map { "\($0.key) → \($0.value)" }.sorted()
        print("📋 Name mappings (\(mapped.count)):")
        for m in mapped { print("   \(m)") }
    }
    
    private func resolve(_ canonical: String) -> String? {
        nameMap[canonical]
    }
    
    private func extractAllBlendShapeNames() {
        var seen = Set<String>()
        var names: [String] = []
        for entry in allMorphers + teethMorphers {
            for (i, target) in entry.morpher.targets.enumerated() {
                let name = target.name ?? "target_\(i)"
                if seen.insert(name).inserted {
                    names.append(name)
                }
            }
        }
        blendShapeNames = names
        
        print("📋 Read \(names.count) morph target names (across all morphers)")
        for (i, name) in names.enumerated() {
            let lower = name.lowercased()
            if lower.contains("jaw") || lower.contains("mouth") || lower.contains("open")
                || lower.contains("wide") || lower.contains("explosive") || lower.contains("dental")
                || lower.contains("tight") || lower.contains("affric") || lower.contains("lip") {
                print("   [\(i)] \(name)")
            }
        }
    }
    
    private func findPrimaryMorpherNode(in node: SCNNode) -> SCNNode? {
        var bestNode: SCNNode?
        var bestCount = 0
        func search(_ n: SCNNode) {
            if let morpher = n.morpher, morpher.targets.count > bestCount {
                bestCount = morpher.targets.count
                bestNode = n
            }
            for child in n.childNodes { search(child) }
        }
        search(node)
        return bestNode
    }
    
    private func findHeadTurnNode(from morpherNode: SCNNode, sceneRoot: SCNNode) -> SCNNode? {
        if !hasBodySkeleton(in: sceneRoot) {
            return sceneRoot.childNodes.first
        }
        
        if let headBone = findNamedHeadBone(in: sceneRoot) {
            return headBone
        }
        
        return morpherNode.parent
    }
    
    private func findNamedHeadBone(in node: SCNNode) -> SCNNode? {
        let name = (node.name ?? "").lowercased()
        if name.contains("head") && !name.contains("blend") && !name.contains("shape")
            && !name.contains("occlusion") && !name.contains("scalp") {
            return node
        }
        for child in node.childNodes {
            if let found = findNamedHeadBone(in: child) { return found }
        }
        return nil
    }
    
    private func hasBodySkeleton(in node: SCNNode) -> Bool {
        let name = (node.name ?? "").lowercased()
        if name.contains("spine") || name.contains("hip") || name.contains("pelvis")
            || name.contains("thigh") || name.contains("clavicle") || name.contains("boneroot") {
            return true
        }
        for child in node.childNodes {
            if hasBodySkeleton(in: child) { return true }
        }
        return false
    }
    
    private func selectMouthShape() {
        guard !blendShapeNames.isEmpty else {
            selectedMouthShape = nil
            return
        }
        
        if let actual = resolve("jawOpen") {
            selectedMouthShape = actual
            print("✅ Selected mouth shape: \(actual)")
            return
        }
        
        let keywords = ["jaw", "mouth", "open", "lip", "viseme"]
        for keyword in keywords {
            if let found = blendShapeNames.first(where: { $0.lowercased().contains(keyword) }) {
                selectedMouthShape = found
                print("✅ Selected keyword-based mouth shape: \(found)")
                return
            }
        }
        
        selectedMouthShape = blendShapeNames.first
    }
    
    // MARK: - Lip sync animation
    
    func setMouthOpenness(_ amplitude: Float) {
        let amp = max(0.0, min(1.0, amplitude))
        
        amplitudeVelocity = amp - prevAmplitude
        prevAmplitude = amp
        poseTimer += 1.0 / 60.0
        
        let shouldSwitch = (poseTimer > poseDuration) || (abs(amplitudeVelocity) > 0.15)
        
        if shouldSwitch && amp > 0.05 {
            poseTimer = 0
            poseDuration = Float.random(in: 0.08...0.18)
            currentPoseIndex = selectPoseForAmplitude(amp)
        }
        
        targetWeights = [:]
        if amp > 0.02 {
            let pose = activePoses[currentPoseIndex]
            for (canonical, weight) in pose.shapes {
                targetWeights[canonical] = weight * amp
            }
        }
        
        if amp > 0.6 {
            targetWeights["browInnerUp"] = (amp - 0.6) * 0.5
        }
        
        let lerp: Float = 0.55
        activeCanonicalNames.formUnion(targetWeights.keys)
        activeCanonicalNames.formUnion(currentWeights.keys)
        
        for key in activeCanonicalNames {
            let current = currentWeights[key] ?? 0
            let target = targetWeights[key] ?? 0
            let blended = current + (target - current) * lerp
            let final = blended < 0.005 ? 0 : blended
            
            if final == 0 && current == 0 {
                currentWeights.removeValue(forKey: key)
                continue
            }
            
            currentWeights[key] = final
            setCanonical(key, value: final)
        }
        
        activeCanonicalNames = Set(currentWeights.keys)
        
        setTeethCanonical("jawOpen", value: currentWeights["jawOpen"] ?? 0)
        setTeethCanonical("mouthClose", value: currentWeights["mouthClose"] ?? 0)
    }
    
    private func selectPoseForAmplitude(_ amp: Float) -> Int {
        let count = activePoses.count
        if amp < 0.1 {
            return 3 % count
        } else if amp < 0.3 {
            return [2, 3, 4, 5].map { $0 % count }.randomElement()!
        } else if amp < 0.6 {
            return Int.random(in: 0..<count)
        } else {
            return [0, 0, 1, 5].map { $0 % count }.randomElement()!
        }
    }
    
    // MARK: - Text-driven lip sync
    
    func prepareVisemeTimeline(text: String, duration: Float) {
        visemeDuration = duration
        visemeTimeline = buildTimeline(from: text)
        useTextVisemes = !visemeTimeline.isEmpty
        print("📝 Viseme timeline: \(visemeTimeline.count) keyframes for \(String(format: "%.1f", duration))s audio")
    }
    
    func clearVisemeTimeline() {
        visemeTimeline = []
        visemeDuration = 0
        useTextVisemes = false
    }
    
    func setMouthFromTimeline(elapsed: Float, amplitude: Float) {
        guard useTextVisemes, visemeDuration > 0, !visemeTimeline.isEmpty else {
            setMouthOpenness(amplitude)
            return
        }
        
        let progress = min(elapsed / visemeDuration, 1.0)
        let amp = max(0.0, min(1.0, amplitude))
        
        amplitudeVelocity = amp - prevAmplitude
        prevAmplitude = amp
        
        var curIdx = 0
        for i in 0..<visemeTimeline.count {
            if visemeTimeline[i].time <= progress { curIdx = i } else { break }
        }
        let nextIdx = min(curIdx + 1, visemeTimeline.count - 1)
        
        let curKF = visemeTimeline[curIdx]
        let nextKF = visemeTimeline[nextIdx]
        let segLen = nextKF.time - curKF.time
        let t: Float = segLen > 0.001 ? min((progress - curKF.time) / segLen, 1.0) : 0
        
        let smoothT = t * t * (3.0 - 2.0 * t)
        
        let curPose = activePoses[curKF.poseIndex % activePoses.count]
        let nextPose = activePoses[nextKF.poseIndex % activePoses.count]
        
        let allKeys = Set(curPose.shapes.keys).union(nextPose.shapes.keys)
        
        targetWeights = [:]
        for key in allKeys {
            let from = curPose.shapes[key] ?? 0
            let to = nextPose.shapes[key] ?? 0
            let interpolated = from + (to - from) * smoothT
            targetWeights[key] = interpolated * amp
        }
        
        if amp > 0.6 {
            targetWeights["browInnerUp"] = (amp - 0.6) * 0.5
        }
        
        let lerp: Float = 0.45
        activeCanonicalNames.formUnion(targetWeights.keys)
        activeCanonicalNames.formUnion(currentWeights.keys)
        
        for key in activeCanonicalNames {
            let current = currentWeights[key] ?? 0
            let target = targetWeights[key] ?? 0
            let blended = current + (target - current) * lerp
            let final = blended < 0.005 ? 0 : blended
            
            if final == 0 && current == 0 {
                currentWeights.removeValue(forKey: key)
                continue
            }
            
            currentWeights[key] = final
            setCanonical(key, value: final)
        }
        
        activeCanonicalNames = Set(currentWeights.keys)
        
        setTeethCanonical("jawOpen", value: currentWeights["jawOpen"] ?? 0)
        setTeethCanonical("mouthClose", value: currentWeights["mouthClose"] ?? 0)
    }
    
    private func buildTimeline(from text: String) -> [VisemeKeyframe] {
        let chars = Array(text.lowercased())
        guard !chars.isEmpty else { return [] }
        
        var events: [(poseIndex: Int, weight: Float)] = []
        var i = 0
        
        while i < chars.count {
            let c = chars[i]
            let next: Character? = i + 1 < chars.count ? chars[i + 1] : nil
            
            let (pose, weight, skip) = visemeForChars(c, next: next)
            events.append((poseIndex: pose, weight: weight))
            i += 1 + skip
        }
        
        let totalWeight = events.reduce(Float(0)) { $0 + $1.weight }
        guard totalWeight > 0 else { return [] }
        
        var keyframes: [VisemeKeyframe] = []
        var accum: Float = 0
        
        for ev in events {
            keyframes.append(VisemeKeyframe(time: accum / totalWeight, poseIndex: ev.poseIndex))
            accum += ev.weight
        }
        
        return keyframes
    }
    
    private func visemeForChars(_ c: Character, next: Character?) -> (poseIndex: Int, weight: Float, skip: Int) {
        if useCC3Poses {
            return cc3VisemeForChars(c, next: next)
        } else {
            return arkitVisemeForChars(c, next: next)
        }
    }
    
    private func cc3VisemeForChars(_ c: Character, next: Character?) -> (Int, Float, Int) {
        // CC3 pose indices: 0=Open, 1=Tight_O, 2=Wide, 3=Explosive, 4=Dental_Lip, 5=Affricate, 6=Lip_Open, 7=Tight
        
        // Handle digraphs first
        if let n = next {
            switch (c, n) {
            case ("t", "h"): return (4, 1.2, 1) // "th" → dental
            case ("s", "h"): return (5, 1.2, 1) // "sh" → affricate
            case ("c", "h"): return (5, 1.2, 1) // "ch" → affricate
            case ("p", "h"): return (4, 1.2, 1) // "ph" → dental lip (like F)
            case ("w", "h"): return (1, 1.2, 1) // "wh" → rounded
            case ("n", "g"): return (0, 1.0, 1) // "ng" → open/back
            case ("o", "o"): return (1, 1.8, 1) // "oo" → tight O
            case ("e", "e"): return (2, 1.8, 1) // "ee" → wide
            case ("e", "a"): return (2, 1.8, 1) // "ea" → wide
            case ("o", "u"): return (1, 1.8, 1) // "ou" → tight O
            case ("a", "i"): return (2, 1.8, 1) // "ai" → wide
            case ("a", "y"): return (2, 1.8, 1) // "ay" → wide
            default: break
            }
        }
        
        switch c {
        case "a":           return (0, 1.4, 0)
        case "o":           return (1, 1.4, 0)
        case "u":           return (1, 1.3, 0)
        case "e":           return (2, 1.4, 0)
        case "i":           return (2, 1.3, 0)
        case "b", "m", "p": return (3, 0.8, 0)
        case "f", "v":      return (4, 0.9, 0)
        case "s", "z", "x": return (5, 0.8, 0)
        case "t", "d":      return (6, 0.7, 0)
        case "n", "l":      return (6, 0.8, 0)
        case "k", "g":      return (0, 0.7, 0)
        case "h":           return (0, 0.6, 0)
        case "w":           return (1, 0.8, 0)
        case "r":           return (6, 0.8, 0)
        case "y":           return (2, 0.7, 0)
        case "j":           return (5, 0.8, 0)
        case "c":           return (5, 0.8, 0)
        case "q":           return (1, 0.8, 0)
        case " ":           return (7, 0.6, 0)
        case ",":           return (7, 1.4, 0)
        case ".", "!", "?": return (7, 2.0, 0)
        case "'":           return (7, 0.2, 0)
        default:            return (7, 0.4, 0)
        }
    }
    
    private func arkitVisemeForChars(_ c: Character, next: Character?) -> (Int, Float, Int) {
        // ARKit pose indices: 0=Open, 1=Funnel, 2=Stretch, 3=Closed, 4=Dental, 5=SlightOpen
        let count = activePoses.count
        
        if let n = next {
            switch (c, n) {
            case ("t", "h"): return (4 % count, 1.2, 1)
            case ("s", "h"): return (4 % count, 1.2, 1)
            case ("c", "h"): return (4 % count, 1.2, 1)
            case ("p", "h"): return (4 % count, 1.2, 1)
            case ("w", "h"): return (1 % count, 1.2, 1)
            case ("n", "g"): return (0 % count, 1.0, 1)
            case ("o", "o"): return (1 % count, 1.8, 1)
            case ("e", "e"): return (2 % count, 1.8, 1)
            case ("e", "a"): return (2 % count, 1.8, 1)
            case ("o", "u"): return (1 % count, 1.8, 1)
            case ("a", "i"): return (2 % count, 1.8, 1)
            case ("a", "y"): return (2 % count, 1.8, 1)
            default: break
            }
        }
        
        switch c {
        case "a":           return (0 % count, 1.4, 0)
        case "o", "u":      return (1 % count, 1.4, 0)
        case "e", "i":      return (2 % count, 1.4, 0)
        case "b", "m", "p": return (3 % count, 0.8, 0)
        case "f", "v":      return (4 % count, 0.9, 0)
        case "s", "z", "x": return (4 % count, 0.8, 0)
        case "t", "d":      return (4 % count, 0.7, 0)
        case "n", "l":      return (4 % count, 0.8, 0)
        case "k", "g", "h": return (0 % count, 0.7, 0)
        case "w":           return (1 % count, 0.8, 0)
        case "r":           return (5 % count, 0.8, 0)
        case "y":           return (2 % count, 0.7, 0)
        case "j", "c":      return (4 % count, 0.8, 0)
        case "q":           return (1 % count, 0.8, 0)
        case " ":           return (3 % count, 0.6, 0)
        case ",":           return (3 % count, 1.4, 0)
        case ".", "!", "?": return (3 % count, 2.0, 0)
        case "'":           return (3 % count, 0.2, 0)
        default:            return (3 % count, 0.4, 0)
        }
    }
    
    func resetAllMouthShapes() {
        currentWeights = [:]
        targetWeights = [:]
        activeCanonicalNames = []
        poseTimer = 0
        prevAmplitude = 0
        clearVisemeTimeline()
        
        for entry in allMorphers {
            for i in 0..<entry.morpher.targets.count {
                entry.morpher.setWeight(0, forTargetAt: i)
            }
        }
        for entry in teethMorphers {
            for i in 0..<entry.morpher.targets.count {
                entry.morpher.setWeight(0, forTargetAt: i)
            }
        }
    }
    
    // MARK: - Eye gaze
    
    /// horizontal: -1 = look screen-left, +1 = look screen-right
    /// vertical: -1 = look down, +1 = look up
    func setGazeDirection(horizontal: Float, vertical: Float) {
        let h = max(-1, min(1, horizontal))
        let v = max(-1, min(1, vertical))
        let eyeH = min(abs(h) * 1.2, 1.0)
        let eyeV = min(abs(v) * 1.2, 1.0)
        
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.4
        
        if h < 0 {
            setCanonical("eyeLookInLeft", value: eyeH)
            setCanonical("eyeLookOutRight", value: eyeH)
            setCanonical("eyeLookOutLeft", value: 0)
            setCanonical("eyeLookInRight", value: 0)
        } else {
            setCanonical("eyeLookOutLeft", value: eyeH)
            setCanonical("eyeLookInRight", value: eyeH)
            setCanonical("eyeLookInLeft", value: 0)
            setCanonical("eyeLookOutRight", value: 0)
        }
        
        if v > 0 {
            setCanonical("eyeLookUpLeft", value: eyeV)
            setCanonical("eyeLookUpRight", value: eyeV)
            setCanonical("eyeLookDownLeft", value: 0)
            setCanonical("eyeLookDownRight", value: 0)
        } else {
            setCanonical("eyeLookDownLeft", value: eyeV)
            setCanonical("eyeLookDownRight", value: eyeV)
            setCanonical("eyeLookUpLeft", value: 0)
            setCanonical("eyeLookUpRight", value: 0)
        }
        
        currentGazeYaw = CGFloat(h) * 0.35
        currentGazePitch = CGFloat(-v) * 0.25
        
        if let node = headTurnNode {
            node.eulerAngles = SCNVector3(
                originalHeadEulerAngles.x + currentGazePitch,
                originalHeadEulerAngles.y + currentGazeYaw,
                originalHeadEulerAngles.z
            )
        }
        
        SCNTransaction.commit()
    }
    
    func resetGaze() {
        currentGazePitch = 0
        currentGazeYaw = 0
        
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.4
        for name in ["eyeLookInLeft", "eyeLookOutLeft", "eyeLookInRight", "eyeLookOutRight",
                      "eyeLookUpLeft", "eyeLookUpRight", "eyeLookDownLeft", "eyeLookDownRight"] {
            setCanonical(name, value: 0)
        }
        if let node = headTurnNode {
            node.eulerAngles = originalHeadEulerAngles
        }
        SCNTransaction.commit()
    }
    
    // MARK: - Idle expression system
    
    func setListening(_ listening: Bool) {
        isListening = listening
        if listening {
            idleExpressionTimer = 0
            idleExpressionDuration = 0.5
            microNodTimer = 0
            nextNodTime = Float.random(in: 2.0...4.0)
        }
    }
    
    func setSpeaking(_ speaking: Bool) {
        isSpeaking = speaking
        if speaking {
            clearIdleExpressions()
        }
    }
    
    func tickIdle(deltaTime dt: Float) {
        tickBlink(dt: dt)
        tickExpressions(dt: dt)
        if isListening {
            tickMicroNod(dt: dt)
        }
    }
    
    private func tickBlink(dt: Float) {
        blinkPhase += dt
        
        if isBlinking {
            if blinkPhase < 0.07 {
                blinkWeight = min(blinkPhase / 0.07, 1.0)
            } else if blinkPhase < 0.14 {
                blinkWeight = 1.0 - (blinkPhase - 0.07) / 0.07
            } else {
                blinkWeight = 0
                isBlinking = false
                blinkPhase = 0
                nextBlinkTime = Float.random(in: isListening ? 1.8...4.0 : 2.5...6.0)
            }
            setCanonical("eyeBlinkLeft", value: blinkWeight)
            setCanonical("eyeBlinkRight", value: blinkWeight)
        } else {
            if blinkPhase >= nextBlinkTime {
                isBlinking = true
                blinkPhase = 0
            }
        }
    }
    
    private func tickExpressions(dt: Float) {
        idleExpressionTimer += dt
        
        if idleExpressionTimer >= idleExpressionDuration {
            idleExpressionTimer = 0
            let expressions = isListening ? Self.listeningExpressions : Self.idleExpressions
            var next = Int.random(in: 0..<expressions.count)
            if next == idleExpressionIndex && expressions.count > 1 {
                next = (next + 1) % expressions.count
            }
            idleExpressionIndex = next
            let expr = expressions[next]
            idleExpressionDuration = Float.random(in: expr.durationRange)
            
            idleTargetWeights = [:]
            for (key, value) in expr.shapes {
                if isSpeaking && isMouthShape(key) { continue }
                idleTargetWeights[key] = value
            }
        }
        
        let lerp: Float = 0.08
        activeIdleNames.formUnion(idleTargetWeights.keys)
        activeIdleNames.formUnion(idleCurrentWeights.keys)
        
        for key in activeIdleNames {
            if isSpeaking && isMouthShape(key) {
                idleCurrentWeights.removeValue(forKey: key)
                continue
            }
            let current = idleCurrentWeights[key] ?? 0
            let target = idleTargetWeights[key] ?? 0
            let blended = current + (target - current) * lerp
            let final = blended < 0.003 ? 0 : blended
            
            if final == 0 && current == 0 {
                idleCurrentWeights.removeValue(forKey: key)
                continue
            }
            
            idleCurrentWeights[key] = final
            setCanonical(key, value: final)
        }
        activeIdleNames = Set(idleCurrentWeights.keys)
    }
    
    private func tickMicroNod(dt: Float) {
        if nodPhase >= 0 {
            nodPhase += dt * 4.0
            if nodPhase > Float.pi * 2 {
                nodPhase = -1
                applyHeadAngles(pitchOffset: 0, yawOffset: 0)
                return
            }
            let nodAmount = sin(nodPhase) * 0.06
            applyHeadAngles(pitchOffset: CGFloat(nodAmount), yawOffset: 0)
        } else {
            microNodTimer += dt
            if microNodTimer >= nextNodTime {
                microNodTimer = 0
                nextNodTime = Float.random(in: 2.5...5.0)
                nodPhase = 0
            }
        }
    }
    
    private func applyHeadAngles(pitchOffset: CGFloat, yawOffset: CGFloat) {
        guard let node = headTurnNode else { return }
        node.eulerAngles = SCNVector3(
            originalHeadEulerAngles.x + currentGazePitch + pitchOffset,
            originalHeadEulerAngles.y + currentGazeYaw + yawOffset,
            originalHeadEulerAngles.z
        )
    }
    
    private func isMouthShape(_ canonical: String) -> Bool {
        canonical.hasPrefix("mouth") || canonical.hasPrefix("jaw") || canonical.hasPrefix("cc3_")
            || canonical.hasPrefix("V_")
    }
    
    private func clearIdleExpressions() {
        for key in idleCurrentWeights.keys {
            setCanonical(key, value: 0)
        }
        idleCurrentWeights = [:]
        idleTargetWeights = [:]
        activeIdleNames = []
    }
    
    // MARK: - Weight setters (broadcast to morphers)
    
    private func setCanonical(_ canonical: String, value: Float) {
        guard let actual = resolve(canonical) else { return }
        let clamped = CGFloat(max(0, min(1, value)))
        let morphers = (isFullBody && isFaceShape(canonical)) ? faceMorphers : allMorphers
        for entry in morphers {
            if let index = entry.nameToIndex[actual] {
                entry.morpher.setWeight(clamped, forTargetAt: index)
            }
        }
    }
    
    private func isFaceShape(_ canonical: String) -> Bool {
        canonical.hasPrefix("mouth") || canonical.hasPrefix("jaw")
            || canonical.hasPrefix("cc3_") || canonical.hasPrefix("brow")
            || canonical.hasPrefix("eye") || canonical.hasPrefix("cheek")
            || canonical.hasPrefix("nose")
    }
    
    private func setTeethCanonical(_ canonical: String, value: Float) {
        guard let actual = resolve(canonical) else { return }
        let clamped = CGFloat(max(0, min(1, value)))
        for entry in teethMorphers {
            if let index = entry.nameToIndex[actual] {
                entry.morpher.setWeight(clamped, forTargetAt: index)
            }
        }
    }
    
    func setBlendShape(name: String, value: Float) {
        let clamped = CGFloat(max(0, min(1, value)))
        for entry in allMorphers {
            if let index = entry.nameToIndex[name] {
                entry.morpher.setWeight(clamped, forTargetAt: index)
            }
        }
    }
    
    func indexForName(_ name: String) -> Int? {
        allMorphers.first?.nameToIndex[name]
    }
    
    func setBlendShapeNames(_ names: [String]) {
        blendShapeNames = names
        buildNameMap()
        selectMouthShape()
    }
}
