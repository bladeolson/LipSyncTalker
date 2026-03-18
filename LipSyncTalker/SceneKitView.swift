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
        
        if !isFullBody && glTFAnimations.isEmpty {
            removeAllAnimations(from: scene.rootNode)
        }
        
        print("📦 isFullBody=\(isFullBody), animations=\(glTFAnimations.count)")
        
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
        
        fixMaterials(in: scene.rootNode, asset: asset)
        addLighting(to: scene)
        frameCameraOnHead(in: scene, sceneView: sceneView)
        
        if backgroundIndex >= 0, let bg = Self.generateStudioBackground(index: backgroundIndex) {
            scene.background.contents = bg
        }
        
        sceneView.scene = scene
        
        if !glTFAnimations.isEmpty {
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
    
    // MARK: - Material Fixup
    
    private func fixMaterials(in rootNode: SCNNode, asset: GLTFAsset) {
        let isCCModel = hasCCNodes(in: rootNode)
        if !isCCModel {
            print("🔧 Non-CC model detected — skipping material fixup")
            return
        }
        let gltfAlpha = buildAlphaLookup(from: asset)
        dumpEyeInfo(in: rootNode, gltfAlpha: gltfAlpha)
        fixMaterialsRecursive(in: rootNode, gltfAlpha: gltfAlpha)
    }
    
    private func hasCCNodes(in node: SCNNode) -> Bool {
        let name = (node.name ?? "").lowercased()
        if name.contains("cc_base_") || name.contains("cc_game_") {
            return true
        }
        for child in node.childNodes {
            if hasCCNodes(in: child) { return true }
        }
        return false
    }
    
    private func dumpEyeInfo(in node: SCNNode, gltfAlpha: [String: GLTFMaterialInfo]) {
        let name = (node.name ?? "").lowercased()
        let isEyeRelated = name.contains("eye") || name.contains("cornea") || name.contains("iris")
            || name.contains("sclera") || name.contains("occlusion") || name.contains("tearline")
        
        if isEyeRelated || (node.geometry?.materials.contains(where: {
            let m = ($0.name ?? "").lowercased()
            return m.contains("eye") || m.contains("cornea") || m.contains("iris") || m.contains("sclera")
        }) == true) {
            let geoInfo: String
            if let geo = node.geometry {
                let verts = geo.sources.first(where: { $0.semantic == .vertex })?.vectorCount ?? 0
                let matNames = geo.materials.map { mat -> String in
                    let mn = mat.name ?? "?"
                    let hasDiffTex = mat.diffuse.contents is NSImage || mat.diffuse.contents is NSObject
                    let alpha = gltfAlpha[mn]?.alphaMode.rawValue ?? -1
                    let blend = mat.blendMode == .alpha ? "alphaBlend" : "replace"
                    let fragMod = mat.shaderModifiers?[.fragment] != nil ? "hasFrag" : "noFrag"
                    return "\"\(mn)\"(v=\(verts), alpha=\(alpha), \(blend), \(fragMod), diffuse=\(type(of: mat.diffuse.contents as Any)), hasDiffTex=\(hasDiffTex))"
                }
                geoInfo = matNames.joined(separator: ", ")
            } else {
                geoInfo = "no geometry"
            }
            print("👁️ Eye node: \"\(node.name ?? "?")\" children=\(node.childNodes.count) — \(geoInfo)")
        }
        
        for child in node.childNodes {
            dumpEyeInfo(in: child, gltfAlpha: gltfAlpha)
        }
    }
    
    private struct GLTFMaterialInfo {
        let alphaMode: GLTFAlphaMode
        let alphaCutoff: Float
        let doubleSided: Bool
    }
    
    private func buildAlphaLookup(from asset: GLTFAsset) -> [String: GLTFMaterialInfo] {
        var lookup: [String: GLTFMaterialInfo] = [:]
        for material in asset.materials {
            guard let name = material.name else { continue }
            lookup[name] = GLTFMaterialInfo(
                alphaMode: material.alphaMode,
                alphaCutoff: material.alphaCutoff,
                doubleSided: material.isDoubleSided
            )
        }
        return lookup
    }
    
    private func fixMaterialsRecursive(in node: SCNNode, gltfAlpha: [String: GLTFMaterialInfo]) {
        let nodeName = (node.name ?? "").lowercased()
        
        let isTearlineContainer = nodeName.contains("tearline") || nodeName.contains("tear_line")
        if isTearlineContainer {
            node.isHidden = true
            node.enumerateChildNodes { child, _ in child.isHidden = true; child.geometry = nil }
            print("🔧 Removed CC tearline container: \"\(node.name ?? "?")\" and \(node.childNodes.count) children")
            return
        }
        
        if let geometry = node.geometry {
            for material in geometry.materials {
                let matName = material.name ?? ""
                let matLower = matName.lowercased()
                let isHair = matLower.contains("hair") || matLower.contains("scalp")
                    || nodeName.contains("hair") || nodeName.contains("scalp")
                let isEyelash = matLower.contains("eyelash") || matLower.contains("lash")
                    || nodeName.contains("eyelash") || nodeName.contains("lash")
                let isCornea = matLower.contains("cornea") || nodeName.contains("cornea")
                let isTearline = matLower.contains("tear") || nodeName.contains("tear")
                let isEye = matLower.contains("eye") || matLower.contains("cornea")
                    || matLower.contains("iris") || matLower.contains("sclera")
                    || nodeName.contains("eye") || nodeName.contains("cornea")
                
                let gltfInfo = gltfAlpha[matName]
                let isAlphaMask = gltfInfo?.alphaMode == .mask
                let isAlphaBlend = gltfInfo?.alphaMode == .blend
                let hasTransparency = isAlphaMask || isAlphaBlend
                    || material.blendMode == .alpha
                    || (material.shaderModifiers?[.fragment]?.contains("discard_fragment") == true)
                
                if isHair || isEyelash {
                    material.isDoubleSided = true
                    material.writesToDepthBuffer = isAlphaMask
                    material.readsFromDepthBuffer = true
                    node.renderingOrder = isEyelash ? 110 : 100
                    
                    if isAlphaMask, let cutoff = gltfInfo?.alphaCutoff, cutoff > 0 {
                        let adjusted = max(cutoff * 0.8, 0.1)
                        material.shaderModifiers?[.fragment] = material.shaderModifiers?[.fragment]?
                            .replacingOccurrences(of: String(format: "%f", cutoff),
                                                  with: String(format: "%f", adjusted))
                    }
                    
                    print("🔧 Fixed \(isHair ? "hair" : "eyelash") material: \"\(matName)\" on \"\(node.name ?? "?")\" (alpha=\(gltfInfo?.alphaMode.rawValue ?? -1), doubleSided=true, renderOrder=\(node.renderingOrder))")
                } else if isCornea || isTearline {
                    node.isHidden = true
                    node.geometry = nil
                    print("🔧 Removed CC eye overlay: \"\(matName)\" on \"\(node.name ?? "?")\" (cornea/tear/occlusion → removed)")
                } else if isEye && !isHair && !isEyelash && !matLower.contains("occlusion") && !nodeName.contains("occlusion") {
                    let isCCEye = matLower.contains("std_eye") || matLower.contains("ga_eye")
                        || (nodeName.contains("cc_base_eye") && !nodeName.contains("occlusion"))
                    if isCCEye {
                        let irisColor = Self.irisColorForMaterial(matName)
                        let eyeTex = Self.generateEyeTexture(size: 1024, irisColor: irisColor)
                        material.diffuse.contents = eyeTex
                        material.lightingModel = .physicallyBased
                        material.roughness.contents = NSNumber(value: 0.2)
                        material.metalness.contents = NSNumber(value: 0.0)
                        print("👁️ Generated procedural iris for CC eye: \"\(matName)\" on \"\(node.name ?? "?")\"")
                    } else {
                        print("👁️ Eyeball material untouched: \"\(matName)\" on \"\(node.name ?? "?")\"")
                    }
                } else if hasTransparency {
                    material.writesToDepthBuffer = isAlphaMask
                    material.readsFromDepthBuffer = true
                    if !isAlphaMask {
                        node.renderingOrder = 90
                    }
                    
                    print("🔧 Fixed transparent material: \"\(matName)\" on \"\(node.name ?? "?")\" (alpha=\(gltfInfo?.alphaMode.rawValue ?? -1))")
                }
                
                if gltfInfo?.doubleSided == true {
                    material.isDoubleSided = true
                }
            }
        }
        
        for child in node.childNodes {
            fixMaterialsRecursive(in: child, gltfAlpha: gltfAlpha)
        }
    }
    
    // MARK: - Procedural Eye Iris
    
    private static func eyeTextureNeedsIris(material: SCNMaterial) -> Bool {
        let bitmap: NSBitmapImageRep?
        
        if let image = material.diffuse.contents as? NSImage,
           let tiff = image.tiffRepresentation {
            bitmap = NSBitmapImageRep(data: tiff)
        } else if let contents = material.diffuse.contents, CFGetTypeID(contents as CFTypeRef) == CGImage.typeID {
            bitmap = NSBitmapImageRep(cgImage: contents as! CGImage)
        } else {
            return false
        }
        
        guard let bmp = bitmap, bmp.pixelsWide > 0, bmp.pixelsHigh > 0 else { return false }
        
        let samplePoints = [
            (bmp.pixelsWide / 2, bmp.pixelsHigh / 2),
            (bmp.pixelsWide / 3, bmp.pixelsHigh / 2),
            (bmp.pixelsWide * 2 / 3, bmp.pixelsHigh / 2),
            (bmp.pixelsWide / 2, bmp.pixelsHigh / 3),
        ]
        
        var brightCount = 0
        for (x, y) in samplePoints {
            guard let color = bmp.colorAt(x: x, y: y) else { continue }
            let brightness = (color.redComponent + color.greenComponent + color.blueComponent) / 3.0
            if brightness > 0.65 { brightCount += 1 }
        }
        
        let result = brightCount >= 3
        print("👁️ Iris check: \(bmp.pixelsWide)x\(bmp.pixelsHigh), bright=\(brightCount)/4 → \(result ? "NEEDS IRIS" : "has detail")")
        return result
    }
    
    private static func irisColorForMaterial(_ name: String) -> NSColor {
        let normalized = name.lowercased()
            .replacingOccurrences(of: "_r", with: "")
            .replacingOccurrences(of: "_l", with: "")
            .replacingOccurrences(of: ".00", with: "")
        let hash = abs(normalized.hashValue)
        let colors: [NSColor] = [
            NSColor(red: 0.28, green: 0.20, blue: 0.12, alpha: 1),  // brown
            NSColor(red: 0.22, green: 0.16, blue: 0.10, alpha: 1),  // dark brown
            NSColor(red: 0.35, green: 0.25, blue: 0.14, alpha: 1),  // hazel
            NSColor(red: 0.18, green: 0.30, blue: 0.22, alpha: 1),  // green
        ]
        return colors[hash % colors.count]
    }
    
    static func generateEyeTexture(size: Int, irisColor: NSColor) -> NSImage {
        let s = CGFloat(size)
        let image = NSImage(size: NSSize(width: s, height: s))
        image.lockFocus()
        
        guard let ctx = NSGraphicsContext.current?.cgContext else {
            image.unlockFocus()
            return image
        }
        
        // Sclera (off-white, slight pink tint)
        ctx.setFillColor(NSColor(red: 0.95, green: 0.93, blue: 0.91, alpha: 1).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))
        
        let center = CGPoint(x: s * 0.5, y: s * 0.5)
        
        // Subtle sclera blood vessel tint near edges
        let scleraGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor(red: 0.95, green: 0.91, blue: 0.89, alpha: 1).cgColor,
            NSColor(red: 0.92, green: 0.86, blue: 0.84, alpha: 1).cgColor,
        ] as CFArray, locations: [0.3, 1.0])!
        ctx.drawRadialGradient(scleraGrad, startCenter: center, startRadius: 0, endCenter: center, endRadius: s * 0.5, options: [])
        
        // Limbal ring (dark border around iris)
        let limbalRadius = s * 0.22
        ctx.setFillColor(NSColor(red: 0.08, green: 0.06, blue: 0.04, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: center.x - limbalRadius, y: center.y - limbalRadius, width: limbalRadius * 2, height: limbalRadius * 2))
        
        // Iris
        let irisRadius = s * 0.19
        var iR: CGFloat = 0, iG: CGFloat = 0, iB: CGFloat = 0, iA: CGFloat = 0
        irisColor.getRed(&iR, green: &iG, blue: &iB, alpha: &iA)
        
        let irisGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            NSColor(red: iR * 0.7, green: iG * 0.7, blue: iB * 0.7, alpha: 1).cgColor,
            irisColor.cgColor,
            NSColor(red: iR * 1.2, green: iG * 1.1, blue: iB * 0.9, alpha: 1).cgColor,
            NSColor(red: iR * 0.5, green: iG * 0.5, blue: iB * 0.5, alpha: 1).cgColor,
        ] as CFArray, locations: [0.0, 0.3, 0.7, 1.0])!
        
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: center.x - irisRadius, y: center.y - irisRadius, width: irisRadius * 2, height: irisRadius * 2))
        ctx.clip()
        ctx.drawRadialGradient(irisGrad, startCenter: center, startRadius: 0, endCenter: center, endRadius: irisRadius, options: [])
        
        // Radial fiber pattern
        let fiberCount = 60
        for i in 0..<fiberCount {
            let angle = CGFloat(i) * (2.0 * .pi / CGFloat(fiberCount))
            let variation = CGFloat.random(in: 0.6...1.0)
            let fiberColor = NSColor(red: iR * variation, green: iG * variation, blue: iB * variation, alpha: 0.4)
            ctx.setStrokeColor(fiberColor.cgColor)
            ctx.setLineWidth(1.0)
            ctx.move(to: CGPoint(x: center.x + cos(angle) * s * 0.05, y: center.y + sin(angle) * s * 0.05))
            ctx.addLine(to: CGPoint(x: center.x + cos(angle) * irisRadius * 0.95, y: center.y + sin(angle) * irisRadius * 0.95))
            ctx.strokePath()
        }
        ctx.restoreGState()
        
        // Pupil
        let pupilRadius = s * 0.08
        ctx.setFillColor(NSColor(red: 0.02, green: 0.02, blue: 0.02, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: center.x - pupilRadius, y: center.y - pupilRadius, width: pupilRadius * 2, height: pupilRadius * 2))
        
        // Specular highlight
        let hlCenter = CGPoint(x: center.x - s * 0.05, y: center.y + s * 0.06)
        let hlRadius = s * 0.035
        ctx.setFillColor(NSColor(white: 1.0, alpha: 0.6).cgColor)
        ctx.fillEllipse(in: CGRect(x: hlCenter.x - hlRadius, y: hlCenter.y - hlRadius, width: hlRadius * 2, height: hlRadius * 2))
        
        image.unlockFocus()
        return image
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
            || name.contains("thigh") || name.contains("clavicle") || name.contains("boneroot")
            || name.contains("hips") || name.contains("armature") || name.contains("skeleton")
            || name.contains("upperarm") || name.contains("upper_arm") || name.contains("upperleg")
            || name.contains("upper_leg") || name.contains("mixamorig") || name.contains("root_bone")
            || name.contains("torso") || name.contains("abdomen") || name.contains("chest") {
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
