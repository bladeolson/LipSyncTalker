import SceneKit
import Foundation
import Combine

class BlendShapeAdapter: ObservableObject {
    // All morphers that share the same blend shape set (CC3 splits body into primitives)
    private var allMorphers: [(morpher: SCNMorpher, nameToIndex: [String: Int])] = []
    private var teethMorphers: [(morpher: SCNMorpher, nameToIndex: [String: Int])] = []
    private var blendShapeNames: [String] = []
    private var selectedMouthShape: String?
    
    private var nameMap: [String: String] = [:]
    
    private static let aliases: [String: [String]] = [
        "jawOpen":              ["jawOpen", "A25_Jaw_Open", "Jaw_Open", "Mouth_Open", "Open"],
        "jawForward":           ["jawForward", "A26_Jaw_Forward"],
        "mouthFunnel":          ["mouthFunnel", "A29_Mouth_Funnel", "Tight_O"],
        "mouthPucker":          ["mouthPucker", "A30_Mouth_Pucker", "Mouth_Pucker"],
        "mouthClose":           ["mouthClose", "A37_Mouth_Close", "Mouth_Lips_Tight"],
        "mouthSmileLeft":       ["mouthSmileLeft", "A38_Mouth_Smile_Left", "Mouth_Smile_L"],
        "mouthSmileRight":      ["mouthSmileRight", "A39_Mouth_Smile_Right", "Mouth_Smile_R"],
        "mouthFrownLeft":       ["mouthFrownLeft", "A40_Mouth_Frown_Left", "Mouth_Frown_L"],
        "mouthFrownRight":      ["mouthFrownRight", "A41_Mouth_Frown_Right", "Mouth_Frown_R"],
        "mouthDimpleLeft":      ["mouthDimpleLeft", "A42_Mouth_Dimple_Left", "Mouth_Dimple_L"],
        "mouthDimpleRight":     ["mouthDimpleRight", "A43_Mouth_Dimple_Right", "Mouth_Dimple_R"],
        "mouthStretchLeft":     ["mouthStretchLeft", "A50_Mouth_Stretch_Left", "Mouth_Widen"],
        "mouthStretchRight":    ["mouthStretchRight", "A51_Mouth_Stretch_Right", "Mouth_Widen_Sides"],
        "mouthRollLower":       ["mouthRollLower", "A34_Mouth_Roll_Lower", "Mouth_Bottom_Lip_Under"],
        "mouthRollUpper":       ["mouthRollUpper", "A33_Mouth_Roll_Upper", "Mouth_Top_Lip_Under"],
        "mouthShrugLower":      ["mouthShrugLower", "A36_Mouth_Shrug_Lower", "Mouth_Bottom_Lip_Down"],
        "mouthShrugUpper":      ["mouthShrugUpper", "A35_Mouth_Shrug_Upper", "Mouth_Top_Lip_Up"],
        "mouthPressLeft":       ["mouthPressLeft", "A48_Mouth_Press_Left", "Mouth_Plosive"],
        "mouthPressRight":      ["mouthPressRight", "A49_Mouth_Press_Right"],
        "mouthLowerDownLeft":   ["mouthLowerDownLeft", "A46_Mouth_Lower_Down_Left", "Mouth_Bottom_Lip_Down"],
        "mouthLowerDownRight":  ["mouthLowerDownRight", "A47_Mouth_Lower_Down_Right"],
        "mouthUpperUpLeft":     ["mouthUpperUpLeft", "A44_Mouth_Upper_Up_Left", "Mouth_Top_Lip_Up"],
        "mouthUpperUpRight":    ["mouthUpperUpRight", "A45_Mouth_Upper_Up_Right"],
        "browInnerUp":          ["browInnerUp", "A01_Brow_Inner_Up", "Brow_Raise_Inner_L"],
        "cc3_Open":             ["Open"],
        "cc3_Explosive":        ["Explosive"],
        "cc3_Dental_Lip":       ["Dental_Lip"],
        "cc3_Tight_O":          ["Tight_O"],
        "cc3_Wide":             ["Wide"],
        "cc3_Affricate":        ["Affricate"],
        "cc3_Lip_Open":         ["Lip_Open"],
    ]
    
    private struct VisemePose {
        let shapes: [String: Float]
    }
    
    private let arkitPoses: [VisemePose] = [
        VisemePose(shapes: [
            "jawOpen": 0.6,
            "mouthLowerDownLeft": 0.3, "mouthLowerDownRight": 0.3,
            "mouthShrugLower": 0.15
        ]),
        VisemePose(shapes: [
            "jawOpen": 0.35,
            "mouthFunnel": 0.55,
            "mouthPucker": 0.2
        ]),
        VisemePose(shapes: [
            "jawOpen": 0.15,
            "mouthStretchLeft": 0.35, "mouthStretchRight": 0.35,
            "mouthSmileLeft": 0.15, "mouthSmileRight": 0.15
        ]),
        VisemePose(shapes: [
            "jawOpen": 0.05,
            "mouthClose": 0.4,
            "mouthPressLeft": 0.3, "mouthPressRight": 0.3,
            "mouthRollLower": 0.15, "mouthRollUpper": 0.15
        ]),
        VisemePose(shapes: [
            "jawOpen": 0.1,
            "mouthLowerDownLeft": 0.2, "mouthLowerDownRight": 0.2,
            "mouthUpperUpLeft": 0.2, "mouthUpperUpRight": 0.2,
            "mouthShrugUpper": 0.25
        ]),
        VisemePose(shapes: [
            "jawOpen": 0.2,
            "mouthFunnel": 0.1,
            "mouthLowerDownLeft": 0.15, "mouthLowerDownRight": 0.15
        ]),
    ]
    
    private let cc3Poses: [VisemePose] = [
        VisemePose(shapes: ["cc3_Open": 0.7, "jawOpen": 0.5]),
        VisemePose(shapes: ["cc3_Tight_O": 0.7, "jawOpen": 0.3]),
        VisemePose(shapes: ["cc3_Wide": 0.7, "jawOpen": 0.15]),
        VisemePose(shapes: ["cc3_Explosive": 0.7, "jawOpen": 0.05]),
        VisemePose(shapes: ["cc3_Dental_Lip": 0.7, "jawOpen": 0.1]),
        VisemePose(shapes: ["cc3_Affricate": 0.5, "jawOpen": 0.2]),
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
    
    var blendShapeCount: Int { blendShapeNames.count }
    var selectedMouthShapeName: String? { selectedMouthShape }
    
    func setup(with rootNode: SCNNode) {
        allMorphers = []
        teethMorphers = []
        
        collectAllMorphers(in: rootNode)
        
        guard !allMorphers.isEmpty else {
            print("⚠️ No SCNNode with SCNMorpher found in hierarchy.")
            return
        }
        
        // Use the first morpher's names as canonical reference
        let primaryMorpher = allMorphers[0].morpher
        primaryMorpher.calculationMode = .additive
        
        print("📋 Primary SCNMorpher has \(primaryMorpher.targets.count) blend shape targets")
        print("📋 Total morphers collected: \(allMorphers.count) body + \(teethMorphers.count) teeth")
        
        extractBlendShapeNames(from: primaryMorpher)
        
        // Set additive mode on all morphers
        for entry in allMorphers { entry.morpher.calculationMode = .additive }
        for entry in teethMorphers { entry.morpher.calculationMode = .additive }
        
        buildNameMap()
        
        useCC3Poses = nameMap["cc3_Open"] != nil
        activePoses = useCC3Poses ? cc3Poses : arkitPoses
        print("📋 Using \(useCC3Poses ? "CC3" : "ARKit") viseme poses")
        
        print("📋 \(blendShapeNames.count) morph targets, \(nameMap.count) mapped canonical names")
        selectMouthShape()
        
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
    
    /// Walks the scene graph and collects morphers, grouping body vs teeth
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
                print("📦 Body morpher on \"\(node.name ?? "?")\": \(morpher.targets.count) targets")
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
    
    private func extractBlendShapeNames(from morpher: SCNMorpher) {
        var names: [String] = []
        for (i, target) in morpher.targets.enumerated() {
            names.append(target.name ?? "target_\(i)")
        }
        blendShapeNames = names
        
        print("📋 Read \(names.count) morph target names")
        for (i, name) in names.enumerated() {
            let lower = name.lowercased()
            if lower.contains("jaw") || lower.contains("mouth") || lower.contains("open")
                || lower.contains("wide") || lower.contains("explosive") || lower.contains("dental")
                || lower.contains("tight") || lower.contains("affric") || lower.contains("lip") {
                print("   [\(i)] \(name)")
            }
        }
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
    
    func resetAllMouthShapes() {
        currentWeights = [:]
        targetWeights = [:]
        activeCanonicalNames = []
        poseTimer = 0
        prevAmplitude = 0
        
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
    
    // MARK: - Weight setters (broadcast to all morphers)
    
    private func setCanonical(_ canonical: String, value: Float) {
        guard let actual = resolve(canonical) else { return }
        let clamped = CGFloat(max(0, min(1, value)))
        for entry in allMorphers {
            if let index = entry.nameToIndex[actual] {
                entry.morpher.setWeight(clamped, forTargetAt: index)
            }
        }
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
