import ARKit
import Foundation
#if canImport(Magix2Perception)
import Magix2Perception
#endif
import simd

enum MeshExtractor {
    static func classifiedMesh(from anchors: [ARMeshAnchor], maxTriangles: Int = 12_000) -> ClassifiedMesh {
        var mesh = ClassifiedMesh()
        let totalFaces = anchors.reduce(0) { $0 + $1.geometry.faces.count }
        let stride = max(1, Int(ceil(Double(totalFaces) / Double(maxTriangles))))

        for anchor in anchors {
            let geometry = anchor.geometry
            let transform = anchor.transform
            let vertices = geometry.vertices
            let faces = geometry.faces
            let classes = geometry.classification
            let vertexCount = vertices.count
            guard vertexCount > 0, faces.count > 0 else { continue }

            var local: [SIMD3<Float>] = []
            local.reserveCapacity(vertexCount)
            let vertexPointer = vertices.buffer.contents().advanced(by: vertices.offset)
            for index in 0..<vertexCount {
                let pointer = vertexPointer.advanced(by: index * vertices.stride).assumingMemoryBound(to: SIMD3<Float>.self)
                let world = transform * SIMD4<Float>(pointer.pointee.x, pointer.pointee.y, pointer.pointee.z, 1)
                local.append(SIMD3(world.x, world.y, world.z))
            }

            let faceCount = faces.count
            let indexCount = faces.indexCountPerPrimitive
            let bytesPerIndex = faces.bytesPerIndex
            let facePointer = faces.buffer.contents()
            var faceIndex = 0
            while faceIndex < faceCount {
                defer { faceIndex += stride }
                let base = faceIndex * indexCount
                var indices: [UInt32] = []
                for corner in 0..<indexCount {
                    let offset = (base + corner) * bytesPerIndex
                    let value: UInt32
                    if bytesPerIndex == 4 {
                        value = facePointer.advanced(by: offset).assumingMemoryBound(to: UInt32.self).pointee
                    } else {
                        value = UInt32(facePointer.advanced(by: offset).assumingMemoryBound(to: UInt16.self).pointee)
                    }
                    indices.append(value)
                }
                guard indices.count == 3,
                      Int(indices[0]) < local.count,
                      Int(indices[1]) < local.count,
                      Int(indices[2]) < local.count else { continue }
                let start = UInt32(mesh.vertices.count)
                mesh.vertices.append(local[Int(indices[0])])
                mesh.vertices.append(local[Int(indices[1])])
                mesh.vertices.append(local[Int(indices[2])])
                mesh.indices.append(contentsOf: [start, start + 1, start + 2])
                mesh.classes.append(classification(classes, faceIndex: faceIndex))
            }
        }
        return mesh
    }

    private static func classification(_ source: ARGeometrySource?, faceIndex: Int) -> UInt8 {
        guard let source, faceIndex < source.count else { return MeshClass.none.rawValue }
        let pointer = source.buffer.contents().advanced(by: source.offset + faceIndex * source.stride)
        let raw = pointer.assumingMemoryBound(to: UInt8.self).pointee
        switch ARMeshClassification(rawValue: Int(raw)) {
        case .wall: return MeshClass.wall.rawValue
        case .floor: return MeshClass.floor.rawValue
        case .ceiling: return MeshClass.ceiling.rawValue
        case .table: return MeshClass.table.rawValue
        case .seat: return MeshClass.seat.rawValue
        case .window: return MeshClass.window.rawValue
        case .door: return MeshClass.door.rawValue
        default: return MeshClass.none.rawValue
        }
    }
}
