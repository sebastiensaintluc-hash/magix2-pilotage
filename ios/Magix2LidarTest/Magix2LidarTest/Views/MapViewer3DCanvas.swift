import SwiftUI
#if canImport(Magix2Perception)
import Magix2Perception
#endif

/// Vue 3D de secours, sans RealityKit : utile si le moteur Metal du simulateur est indisponible.
/// Sur iPhone, `MapViewer3D` (RealityKit, mode nonAR) reste la vue principale.
struct MapViewer3DCanvas: View {
    var mesh: ClassifiedMesh
    var hideCeiling: Bool
    var sliceHeight: Float
    var yaw: Float
    var pitch: Float
    var distance: Float

    var body: some View {
        Canvas { context, size in
            let sliced = mesh.sliced(maxHeight: sliceHeight, hideCeiling: hideCeiling)
            let projected = project(mesh: sliced, size: size)
            for triangle in projected {
                var path = Path()
                path.move(to: triangle.0)
                path.addLine(to: triangle.1)
                path.addLine(to: triangle.2)
                path.closeSubpath()
                context.fill(path, with: .color(triangle.3))
                context.stroke(path, with: .color(.white.opacity(0.25)), lineWidth: 0.6)
            }
        }
        .background(Color(red: 0.08, green: 0.09, blue: 0.11))
        .accessibilityLabel("Vue 3D de la carte")
    }

    private func project(mesh: ClassifiedMesh, size: CGSize) -> [(CGPoint, CGPoint, CGPoint, Color)] {
        let cy = cos(yaw), sy = sin(yaw)
        let cp = cos(pitch), sp = sin(pitch)
        let center = SIMD3<Float>(3.6, 0.8, 2.7)
        func map(_ v: SIMD3<Float>) -> (CGPoint, Float) {
            let p = v - center
            let x1 = cy * p.x + sy * p.z
            let z1 = -sy * p.x + cy * p.z
            let y2 = cp * p.y - sp * z1
            let z2 = sp * p.y + cp * z1
            let scale = min(size.width, size.height) / CGFloat(max(distance, 2))
            let point = CGPoint(
                x: size.width / 2 + CGFloat(x1) * scale,
                y: size.height / 2 - CGFloat(y2) * scale
            )
            return (point, z2)
        }
        var triangles: [(CGPoint, CGPoint, CGPoint, Color, Float)] = []
        for t in 0..<mesh.triangleCount {
            let a = map(mesh.vertices[Int(mesh.indices[t * 3])])
            let b = map(mesh.vertices[Int(mesh.indices[t * 3 + 1])])
            let c = map(mesh.vertices[Int(mesh.indices[t * 3 + 2])])
            let depth = (a.1 + b.1 + c.1) / 3
            triangles.append((a.0, b.0, c.0, color(mesh.classes[t]), depth))
        }
        return triangles.sorted { $0.4 < $1.4 }.map { ($0.0, $0.1, $0.2, $0.3) }
    }

    private func color(_ raw: UInt8) -> Color {
        switch MeshClass(rawValue: raw) ?? .none {
        case .floor: return Color(red: 0.75, green: 0.78, blue: 0.72)
        case .wall: return Color(red: 0.45, green: 0.50, blue: 0.58)
        case .ceiling: return Color(red: 0.85, green: 0.85, blue: 0.88)
        case .table: return Color(red: 0.62, green: 0.42, blue: 0.22)
        case .seat: return Color(red: 0.25, green: 0.40, blue: 0.70)
        case .door: return Color(red: 0.80, green: 0.55, blue: 0.20)
        case .window: return Color(red: 0.45, green: 0.70, blue: 0.85)
        case .none: return Color.gray
        }
    }
}
