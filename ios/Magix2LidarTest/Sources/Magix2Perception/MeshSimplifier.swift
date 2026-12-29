import Foundation
import simd

/// Simplification par regroupement de sommets : la surface reste continue.
public enum MeshSimplifier {
    public static func simplified(_ mesh: ClassifiedMesh, maxTriangles: Int = 80_000, cellMeters: Float = 0.04) -> ClassifiedMesh {
        guard mesh.triangleCount > maxTriangles else { return welded(mesh) }
        var cell = cellMeters
        var current = clustered(mesh, cellMeters: cell)
        while current.triangleCount > maxTriangles && cell < 0.20 {
            cell += 0.02
            current = clustered(mesh, cellMeters: cell)
        }
        return current
    }

    public static func welded(_ mesh: ClassifiedMesh) -> ClassifiedMesh {
        clustered(mesh, cellMeters: 0.001)
    }

    public static func clustered(_ mesh: ClassifiedMesh, cellMeters: Float) -> ClassifiedMesh {
        var out = ClassifiedMesh()
        var indexOf: [SIMD3<Int>: UInt32] = [:]
        let scale = 1 / max(cellMeters, 0.001)

        func snapped(_ v: SIMD3<Float>) -> (SIMD3<Int>, SIMD3<Float>) {
            let key = SIMD3<Int>(Int((v.x * scale).rounded()), Int((v.y * scale).rounded()), Int((v.z * scale).rounded()))
            let point = SIMD3<Float>(Float(key.x) / scale, Float(key.y) / scale, Float(key.z) / scale)
            return (key, point)
        }

        for t in 0..<mesh.triangleCount {
            let i0 = Int(mesh.indices[t * 3])
            let i1 = Int(mesh.indices[t * 3 + 1])
            let i2 = Int(mesh.indices[t * 3 + 2])
            guard i0 < mesh.vertices.count, i1 < mesh.vertices.count, i2 < mesh.vertices.count else { continue }
            let a = snapped(mesh.vertices[i0])
            let b = snapped(mesh.vertices[i1])
            let c = snapped(mesh.vertices[i2])
            if a.0 == b.0 || b.0 == c.0 || a.0 == c.0 { continue }
            func mapped(_ item: (SIMD3<Int>, SIMD3<Float>)) -> UInt32 {
                if let existing = indexOf[item.0] { return existing }
                let id = UInt32(out.vertices.count)
                indexOf[item.0] = id
                out.vertices.append(item.1)
                return id
            }
            out.indices.append(contentsOf: [mapped(a), mapped(b), mapped(c)])
            out.classes.append(t < mesh.classes.count ? mesh.classes[t] : MeshClass.none.rawValue)
        }
        return out
    }
}
