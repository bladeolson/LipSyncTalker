import SwiftUI
import SceneKit
import GLTFKit2

struct SceneKitView: NSViewRepresentable {
    @Binding var modelLoaded: Bool
    let blendShapeAdapter: BlendShapeAdapter
    let modelName: String
    
    func makeNSView(context: Context) -> SCNView {
        let sceneView = SCNView()
        sceneView.allowsCameraControl = true
        sceneView.autoenablesDefaultLighting = true
        sceneView.backgroundColor = NSColor.darkGray
        
        loadGLBModel(named: modelName, into: sceneView)
        
        return sceneView
    }
    
    func updateNSView(_ nsView: SCNView, context: Context) {}
    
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
        
        removeAllAnimations(from: scene.rootNode)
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
        
        sceneView.scene = scene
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
}
