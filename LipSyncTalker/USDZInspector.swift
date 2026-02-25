import RealityKit
import Foundation

class USDZInspector {
    static func inspectBlendShapes(in entity: Entity) {
        print("\n🔍 Inspecting USDZ file for blend shapes...")
        print(String(repeating: "=", count: 60))
        
        // Recursively search for ModelEntity with blend shapes
        if let modelEntity = entity as? ModelEntity {
            inspectModelEntity(modelEntity, path: entity.name.isEmpty ? "Root" : entity.name)
        }
        
        // Check children
        for child in entity.children {
            inspectBlendShapes(in: child)
        }
    }
    
    private static func inspectModelEntity(_ entity: ModelEntity, path: String) {
        print("\n📦 ModelEntity: \(path)")
        
        guard let model = entity.model else {
            print("   ⚠️ No ModelComponent found")
            return
        }
        
        print("   ✅ Has mesh")
        print("   Materials: \(model.materials.count)")
        
        // Try to inspect mesh contents
        // Note: RealityKit doesn't expose blend shape enumeration directly
        print("   Mesh resource available")
        
        // Check for blend shape data in mesh
        // Note: RealityKit doesn't expose blend shape enumeration directly
        // But we can check the mesh structure
        
        // Check children for nested entities with blend shapes
        if !entity.children.isEmpty {
            print("   Children: \(entity.children.count)")
            for child in entity.children {
                if let childModel = child as? ModelEntity {
                    inspectModelEntity(childModel, path: "\(path)/\(child.name)")
                }
            }
        }
    }
    
    static func printUSDZStructure(_ entity: Entity, indent: Int = 0) {
        let prefix = String(repeating: "  ", count: indent)
        print("\(prefix)📁 \(entity.name.isEmpty ? "root" : entity.name) (\(type(of: entity)))")
        
        if let modelEntity = entity as? ModelEntity {
            if modelEntity.model != nil {
                print("\(prefix)   ✅ Has ModelComponent")
            }
        }
        
        for child in entity.children {
            printUSDZStructure(child, indent: indent + 1)
        }
    }
}
