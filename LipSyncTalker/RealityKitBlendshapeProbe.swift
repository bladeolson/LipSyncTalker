import SwiftUI
import RealityKit

struct RealityKitBlendshapeProbe: View {
    @State private var logLines: [String] = []
    @State private var probeComplete = false
    @State private var loadedEntity: ModelEntity?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("RealityKit Blendshape Probe")
                .font(.title2).fontWeight(.bold)

            RealityView { content in
                guard let url = Bundle.main.url(forResource: "LipSyncs", withExtension: "usdz") else {
                    log("FAIL: LipSyncs.usdz not found in bundle")
                    return
                }

                do {
                    let entity = try await ModelEntity.load(contentsOf: url)
                    content.add(entity)
                    log("OK: USDZ loaded. Root: \"\(entity.name)\"")

                    printHierarchy(entity, indent: 0)

                    let meshEntities = collectModelEntities(in: entity)
                    log("\nFound \(meshEntities.count) ModelEntity node(s)")

                    for me in meshEntities {
                        probeModelEntity(me)
                    }

                    attemptJawOpen(on: meshEntities)

                    DispatchQueue.main.async {
                        loadedEntity = meshEntities.first
                        probeComplete = true
                    }
                } catch {
                    log("FAIL: Load error: \(error)")
                    DispatchQueue.main.async { probeComplete = true }
                }
            }
            .frame(width: 400, height: 400)

            Divider()

            ScrollView {
                Text(logLines.joined(separator: "\n"))
                    .font(.system(.caption, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(maxHeight: 300)

            if probeComplete {
                Text("Probe complete — check Xcode console for full output")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(width: 600, height: 700)
    }

    private func printHierarchy(_ entity: Entity, indent: Int) {
        let prefix = String(repeating: "  ", count: indent)
        let kind = entity is ModelEntity ? "ModelEntity" : String(describing: type(of: entity))
        log("\(prefix)\"\(entity.name)\" (\(kind)) children=\(entity.children.count)")
        for child in entity.children {
            printHierarchy(child, indent: indent + 1)
        }
    }

    private func collectModelEntities(in entity: Entity) -> [ModelEntity] {
        var result: [ModelEntity] = []
        if let me = entity as? ModelEntity {
            result.append(me)
        }
        for child in entity.children {
            result.append(contentsOf: collectModelEntities(in: child))
        }
        return result
    }

    private func probeModelEntity(_ entity: ModelEntity) {
        log("\n--- ModelEntity: \"\(entity.name)\" ---")

        guard let model = entity.model else {
            log("  No ModelComponent")
            return
        }

        log("  Materials: \(model.materials.count)")
        log("  Mesh: \(model.mesh)")

        let contents = model.mesh.contents

        for (mi, m) in contents.models.enumerated() {
            for (pi, part) in m.parts.enumerated() {
                log("  Model[\(mi)] Part[\(pi)] id=\(part.id)")
                log("    positions: \(part.positions.count)")
                log("    normals: \(part.normals?.count ?? 0)")
            }
        }

        log("  NOTE: RealityKit blend shape APIs (blendShapes, setBlendShapeWeights) are visionOS-only.")
        log("  Use SceneKit SCNMorpher for macOS blend shape control.")
    }

    private func attemptJawOpen(on entities: [ModelEntity]) {
        log("\n=== jawOpen Test ===")
        log("  SKIPPED: setBlendShapeWeights is not available on macOS RealityKit.")
        log("  Blend shape animation must use SceneKit SCNMorpher on this platform.")
    }

    private func log(_ message: String) {
        print(message)
        DispatchQueue.main.async {
            logLines.append(message)
        }
    }
}

#Preview("Blendshape Probe") {
    RealityKitBlendshapeProbe()
}
