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
    private var headTurnNode: SCNNode?
    private var originalHeadEulerAngles = SCNVector3Zero
    
    private static let aliases: [String: [String]] = [
        // Jaw
        "jawOpen":              ["jawOpen", "A25_Jaw_Open", "Jaw_Open", "Mouth_Open"],
        "jawForward":           ["jawForward", "A26_Jaw_Forward", "Jaw_Forward"],
        // Mouth – core
        "mouthFunnel":          ["mouthFunnel", "A29_Mouth_Funnel", "Mouth_Funnel_Up_L", "Tight_O"],
        "mouthPucker":          ["mouthPucker", "A30_Mouth_Pucker", "Mouth_Pucker_Up_L", "Mouth_Pucker"],
        "mouthClose":           ["mouthClose", "A37_Mouth_Close", "Mouth_Close", "Mouth_Lips_Tight"],
        // Smile / Frown
        "mouthSmileLeft":       ["mouthSmileLeft", "mouthSmile_L", "A38_Mouth_Smile_Left", "Mouth_Smile_L"],
        "mouthSmileRight":      ["mouthSmileRight", "mouthSmile_R", "A39_Mouth_Smile_Right", "Mouth_Smile_R"],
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
        VisemePose(shapes: ["cc3_Open": 0.8, "jawOpen": 0.2]),
        VisemePose(shapes: ["cc3_Tight_O": 0.8, "jawOpen": 0.12]),
        VisemePose(shapes: ["cc3_Wide": 0.8, "jawOpen": 0.06]),
        VisemePose(shapes: ["cc3_Explosive": 0.8]),
        VisemePose(shapes: ["cc3_Dental_Lip": 0.8, "jawOpen": 0.03]),
        VisemePose(shapes: ["cc3_Affricate": 0.7, "jawOpen": 0.06]),
        VisemePose(shapes: ["cc3_Lip_Open": 0.7, "jawOpen": 0.15]),
        VisemePose(shapes: ["cc3_Tight": 0.8]),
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
        
        let primaryMorpher = allMorphers.max(by: { $0.morpher.targets.count < $1.morpher.targets.count })!.morpher
        primaryMorpher.calculationMode = .additive
        
        print("📋 Primary SCNMorpher has \(primaryMorpher.targets.count) blend shape targets")
        print("📋 Total morphers collected: \(allMorphers.count) body + \(teethMorphers.count) teeth")
        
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
        
        if let node = headTurnNode {
            let yaw = CGFloat(h) * 0.35
            let pitch = CGFloat(-v) * 0.25
            node.eulerAngles = SCNVector3(
                originalHeadEulerAngles.x + pitch,
                originalHeadEulerAngles.y + yaw,
                originalHeadEulerAngles.z
            )
        }
        
        SCNTransaction.commit()
    }
    
    func resetGaze() {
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
