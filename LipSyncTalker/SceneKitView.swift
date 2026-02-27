import SwiftUI
import SceneKit
import GLTFKit2
import CoreImage
import CoreImage.CIFilterBuiltins

struct SceneKitView: NSViewRepresentable {
    @Binding var modelLoaded: Bool
    let blendShapeAdapter: BlendShapeAdapter
    let modelName: String
    var backgroundIndex: Int = -1
    var backgroundImage: NSImage? = nil
    
    func makeNSView(context: Context) -> SCNView {
        let sceneView = SCNView()
        sceneView.allowsCameraControl = true
        sceneView.autoenablesDefaultLighting = true
        sceneView.backgroundColor = NSColor.darkGray
        
        loadGLBModel(named: modelName, into: sceneView)
        
        return sceneView
    }
    
    func updateNSView(_ nsView: SCNView, context: Context) {
        if let image = backgroundImage, let scene = nsView.scene {
            scene.background.contents = image
        }
    }
    
    private func loadGLBModel(named name: String, into sceneView: SCNView) {
        guard let url = Bundle.main.url(forResource: name, withExtension: "glb") else {
            print("❌ Failed to find \(name).glb in bundle")
            return
        }
        
        print("📦 Loading \(name).glb via GLTFKit2...")
        
        GLTFAsset.load(with: url, options: [:]) { progress, status, maybeAsset, maybeError, _ in
            if status == .error {
                print("❌ GLB load error: \(maybeError?.localizedDescription ?? "unknown")")
                return
            }
            
            guard status == .complete, let asset = maybeAsset else { return }
            
            print("✅ GLTFAsset loaded successfully")
            
            DispatchQueue.main.async {
                self.buildScene(from: asset, into: sceneView)
            }
        }
    }
    
    private func buildScene(from asset: GLTFAsset, into sceneView: SCNView) {
        let sceneSource = GLTFSCNSceneSource(asset: asset)
        
        guard let scene = sceneSource.defaultScene else {
            print("❌ No default scene in GLTFSCNSceneSource")
            return
        }
        
        print("📦 SceneKit scene created from GLB")
        
        let isFullBody = hasBodySkeleton(in: scene.rootNode)
        let glTFAnimations = sceneSource.animations
        
        if !isFullBody {
            removeAllAnimations(from: scene.rootNode)
        }
        
        if !glTFAnimations.isEmpty {
            print("🎬 GLB contains \(glTFAnimations.count) animation(s): \(glTFAnimations.map { $0.name })")
        }
        
        printHierarchy(node: scene.rootNode, indent: "")
        
        var morpherFound = false
        findMorphers(in: scene.rootNode) { node, morpher in
            morpherFound = true
            print("✅ Found SCNMorpher on \"\(node.name ?? "unnamed")\" with \(morpher.targets.count) targets")
            
            for (i, target) in morpher.targets.enumerated() {
                let name = target.name ?? "target_\(i)"
                if i < 10 || name.lowercased().contains("jaw") || name.lowercased().contains("mouth") {
                    print("   [\(i)] \(name)")
                }
            }
            if morpher.targets.count > 10 {
                print("   ... (\(morpher.targets.count) total)")
            }
        }
        
        if morpherFound {
            blendShapeAdapter.setup(with: scene.rootNode)
        } else {
            print("⚠️ No SCNMorpher found — dumping geometry info")
            inspectGeometry(in: scene.rootNode)
        }
        
        addLighting(to: scene)
        frameCameraOnHead(in: scene, sceneView: sceneView)
        
        if backgroundIndex >= 0, let bg = Self.generateStudioBackground(index: backgroundIndex) {
            scene.background.contents = bg
        }
        
        sceneView.scene = scene
        
        if isFullBody && !glTFAnimations.isEmpty {
            let anim = glTFAnimations[0]
            let player = anim.animationPlayer
            print("🦴 Applying animation '\(anim.name)' (duration: \(player.animation.duration)s) as pose")
            player.animation.usesSceneTimeBase = true
            scene.rootNode.addAnimationPlayer(player, forKey: "Pose")
            player.play()
            sceneView.sceneTime = 0
            SCNTransaction.flush()
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                self.bakePoseAndRemoveAnimation(in: scene, sceneView: sceneView)
            }
        }
        
        modelLoaded = true
        
        print("✅ Scene assigned with GLB model")
    }
    
    private func addLighting(to scene: SCNScene) {
        let ambientLight = SCNNode()
        ambientLight.light = SCNLight()
        ambientLight.light!.type = .ambient
        ambientLight.light!.color = NSColor(white: 0.7, alpha: 1.0)
        scene.rootNode.addChildNode(ambientLight)
        
        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light!.type = .directional
        keyLight.light!.color = NSColor.white
        keyLight.light!.intensity = 1500
        keyLight.light!.castsShadow = false
        keyLight.eulerAngles = SCNVector3(x: -.pi / 5, y: .pi / 6, z: 0)
        scene.rootNode.addChildNode(keyLight)
        
        let fillLight = SCNNode()
        fillLight.light = SCNLight()
        fillLight.light!.type = .directional
        fillLight.light!.color = NSColor(white: 0.8, alpha: 1.0)
        fillLight.light!.intensity = 800
        fillLight.light!.castsShadow = false
        fillLight.eulerAngles = SCNVector3(x: -.pi / 6, y: -.pi / 4, z: 0)
        scene.rootNode.addChildNode(fillLight)
        
        let frontLight = SCNNode()
        frontLight.light = SCNLight()
        frontLight.light!.type = .directional
        frontLight.light!.color = NSColor.white
        frontLight.light!.intensity = 600
        frontLight.light!.castsShadow = false
        frontLight.eulerAngles = SCNVector3(x: -0.1, y: 0, z: 0)
        scene.rootNode.addChildNode(frontLight)
    }
    
    private func frameCameraOnHead(in scene: SCNScene, sceneView: SCNView) {
        guard hasBodySkeleton(in: scene.rootNode) else {
            print("📸 Head-only model, using default camera")
            return
        }
        
        guard let headBone = findNamedHeadNode(in: scene.rootNode) else {
            print("📸 Full-body but no head bone found, using default camera")
            return
        }
        
        let headCenter = headBone.worldPosition
        let headBoneY = abs(headCenter.y)
        guard headBoneY > 0.001 else { return }
        
        // Head bone is at ~90% of body height; head is ~1/7 of body height
        let estimatedBodyHeight = headBoneY * 1.1
        let headSize = estimatedBodyHeight * 0.15
        
        print("📸 Head bone: \"\(headBone.name ?? "?")\" at y=\(headCenter.y), estBodyH=\(estimatedBodyHeight), headSize=\(headSize)")
        
        let fov: CGFloat = 30
        let halfFovRad = (fov / 2) * .pi / 180
        let distance = headSize / (2 * tan(halfFovRad)) * 1.3
        
        let cameraNode = SCNNode()
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.fieldOfView = fov
        cameraNode.camera?.zNear = 0.01
        cameraNode.camera?.zFar = 200
        cameraNode.position = SCNVector3(
            headCenter.x,
            headCenter.y + headSize * 0.15,
            headCenter.z + distance
        )
        
        scene.rootNode.addChildNode(cameraNode)
        sceneView.pointOfView = cameraNode
        
        print("📸 Full-body: camera distance=\(distance)")
    }
    
    private func bakePoseAndRemoveAnimation(in scene: SCNScene, sceneView: SCNView) {
        bakeTransforms(in: scene.rootNode)
        scene.rootNode.removeAnimation(forKey: "Pose")
        sceneView.sceneTime = 0
        print("🦴 Pose baked into node transforms — animation removed (morphers now free)")
    }
    
    private func bakeTransforms(in node: SCNNode) {
        node.transform = node.presentation.transform
        for child in node.childNodes {
            bakeTransforms(in: child)
        }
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
    
    private func findNamedHeadNode(in node: SCNNode) -> SCNNode? {
        let name = (node.name ?? "").lowercased()
        if name.contains("head") && !name.contains("blend") && !name.contains("shape") {
            return node
        }
        for child in node.childNodes {
            if let found = findNamedHeadNode(in: child) { return found }
        }
        return nil
    }
    
    private func findMorphers(in node: SCNNode, handler: (SCNNode, SCNMorpher) -> Void) {
        if let morpher = node.morpher {
            handler(node, morpher)
        }
        for child in node.childNodes {
            findMorphers(in: child, handler: handler)
        }
    }
    
    private func printHierarchy(node: SCNNode, indent: String) {
        let name = node.name ?? "(unnamed)"
        let hasGeo = node.geometry != nil
        let hasMorpher = node.morpher != nil
        var flags: [String] = []
        if hasGeo { flags.append("geo") }
        if hasMorpher { flags.append("morpher") }
        let flagStr = flags.isEmpty ? "" : " [\(flags.joined(separator: ", "))]"
        print("\(indent)\(name)\(flagStr) (\(node.childNodes.count) children)")
        
        for child in node.childNodes {
            printHierarchy(node: child, indent: indent + "  ")
        }
    }
    
    private func removeAllAnimations(from node: SCNNode) {
        let keys = node.animationKeys
        if !keys.isEmpty {
            for key in keys {
                node.removeAnimation(forKey: key)
            }
        }
        for child in node.childNodes {
            removeAllAnimations(from: child)
        }
    }
    
    private func inspectGeometry(in node: SCNNode) {
        if let geometry = node.geometry {
            let vCount = geometry.sources.first(where: { $0.semantic == .vertex })?.vectorCount ?? 0
            let hasNormals = geometry.sources.contains { $0.semantic == .normal }
            let semantics = geometry.sources.map { $0.semantic.rawValue }
            print("📐 \(node.name ?? "?"): v=\(vCount), normals=\(hasNormals), semantics=\(semantics)")
        }
        for child in node.childNodes {
            inspectGeometry(in: child)
        }
    }
    
    // MARK: - Studio Background Generator
    
    private struct StudioTheme {
        let base: CIColor
        let mid: CIColor
        let accent: CIColor
        let highlight: CIColor
    }
    
    private static let studioThemes: [StudioTheme] = [
        StudioTheme(
            base: CIColor(red: 0.02, green: 0.01, blue: 0.10),
            mid: CIColor(red: 0.07, green: 0.05, blue: 0.22),
            accent: CIColor(red: 0.18, green: 0.10, blue: 0.45),
            highlight: CIColor(red: 0.35, green: 0.20, blue: 0.70)
        ),
        StudioTheme(
            base: CIColor(red: 0.10, green: 0.05, blue: 0.01),
            mid: CIColor(red: 0.22, green: 0.10, blue: 0.03),
            accent: CIColor(red: 0.40, green: 0.22, blue: 0.06),
            highlight: CIColor(red: 0.65, green: 0.40, blue: 0.12)
        ),
        StudioTheme(
            base: CIColor(red: 0.01, green: 0.07, blue: 0.09),
            mid: CIColor(red: 0.03, green: 0.16, blue: 0.18),
            accent: CIColor(red: 0.06, green: 0.32, blue: 0.30),
            highlight: CIColor(red: 0.15, green: 0.55, blue: 0.45)
        ),
        StudioTheme(
            base: CIColor(red: 0.09, green: 0.01, blue: 0.06),
            mid: CIColor(red: 0.20, green: 0.04, blue: 0.14),
            accent: CIColor(red: 0.38, green: 0.08, blue: 0.25),
            highlight: CIColor(red: 0.60, green: 0.18, blue: 0.40)
        ),
    ]
    
    static func generateStudioBackground(index: Int, size: CGSize = CGSize(width: 1024, height: 1024)) -> NSImage? {
        let theme = studioThemes[index % studioThemes.count]
        let context = CIContext()
        let transparent = CIColor(red: 0, green: 0, blue: 0, alpha: 0)
        
        guard let baseGrad = radialGradient(
            center: CIVector(x: size.width * 0.5, y: size.height * 0.55),
            innerRadius: size.width * 0.05,
            outerRadius: size.width * 0.85,
            innerColor: theme.mid,
            outerColor: theme.base
        ) else { return nil }
        
        var composite = baseGrad
        
        let spotDefs: [(cx: CGFloat, cy: CGFloat, r: CGFloat, color: CIColor)] = [
            (0.30, 0.70, 0.28, theme.accent),
            (0.72, 0.45, 0.22, theme.accent),
            (0.20, 0.30, 0.18, theme.highlight),
            (0.80, 0.80, 0.15, theme.highlight),
            (0.50, 0.25, 0.20, theme.accent),
            (0.15, 0.60, 0.10, theme.highlight),
            (0.85, 0.20, 0.12, theme.accent),
        ]
        
        for spot in spotDefs {
            guard let spotImage = radialGradient(
                center: CIVector(x: size.width * spot.cx, y: size.height * spot.cy),
                innerRadius: 0,
                outerRadius: size.width * spot.r,
                innerColor: spot.color,
                outerColor: transparent
            ) else { continue }
            
            let blend = CIFilter.screenBlendMode()
            blend.backgroundImage = composite
            blend.inputImage = spotImage
            if let result = blend.outputImage {
                composite = result
            }
        }
        
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = composite
        blur.radius = 40
        guard let blurred = blur.outputImage else { return nil }
        
        let rect = CGRect(origin: .zero, size: size)
        guard let cgImage = context.createCGImage(blurred, from: rect) else { return nil }
        
        return NSImage(cgImage: cgImage, size: size)
    }
    
    private static func radialGradient(center: CIVector, innerRadius: CGFloat, outerRadius: CGFloat, innerColor: CIColor, outerColor: CIColor) -> CIImage? {
        let filter = CIFilter.radialGradient()
        filter.center = CGPoint(x: center.x, y: center.y)
        filter.radius0 = Float(innerRadius)
        filter.radius1 = Float(outerRadius)
        filter.color0 = innerColor
        filter.color1 = outerColor
        return filter.outputImage
    }
}
