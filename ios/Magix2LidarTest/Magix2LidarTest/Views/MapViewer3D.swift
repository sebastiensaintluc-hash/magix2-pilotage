#if canImport(Magix2Perception)
import Magix2Perception
#endif
import RealityKit
import SwiftUI
import UIKit

struct MapViewer3D: UIViewRepresentable {
    var mesh: ClassifiedMesh
    var hideCeiling: Bool
    var sliceHeight: Float
    var yaw: Float
    var pitch: Float
    var distance: Float
    var center: SIMD3<Float>

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.environment.background = .color(.darkGray)
        context.coordinator.install(on: view)
        return view
    }

    func updateUIView(_ uiView: ARView, context: Context) {
        context.coordinator.update(
            view: uiView,
            mesh: mesh,
            hideCeiling: hideCeiling,
            sliceHeight: sliceHeight,
            yaw: yaw,
            pitch: pitch,
            distance: distance,
            center: center
        )
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        private var meshAnchor: AnchorEntity?
        private var cameraAnchor: AnchorEntity?
        private var lastSignature: String = ""

        func install(on view: ARView) {
            let camera = AnchorEntity(world: .zero)
            let cameraEntity = PerspectiveCamera()
            cameraEntity.camera.fieldOfViewInDegrees = 60
            camera.addChild(cameraEntity)
            view.scene.addAnchor(camera)
            cameraAnchor = camera

            let light = DirectionalLight()
            light.light.intensity = 2000
            let lightAnchor = AnchorEntity(world: .zero)
            lightAnchor.addChild(light)
            lightAnchor.orientation = simd_quatf(angle: -.pi / 3, axis: SIMD3(1, 0, 0))
            view.scene.addAnchor(lightAnchor)
        }

        func update(
            view: ARView,
            mesh: ClassifiedMesh,
            hideCeiling: Bool,
            sliceHeight: Float,
            yaw: Float,
            pitch: Float,
            distance: Float,
            center: SIMD3<Float>
        ) {
            let signature = "\(mesh.triangleCount)-\(hideCeiling)-\(sliceHeight)"
            if signature != lastSignature {
                lastSignature = signature
                if let meshAnchor {
                    view.scene.removeAnchor(meshAnchor)
                }
                let sliced = mesh.sliced(maxHeight: sliceHeight, hideCeiling: hideCeiling)
                if let entity = makeEntity(from: sliced) {
                    let anchor = AnchorEntity(world: .zero)
                    anchor.addChild(entity)
                    view.scene.addAnchor(anchor)
                    meshAnchor = anchor
                }
            }
            updateCamera(yaw: yaw, pitch: pitch, distance: distance, center: center)
        }

        private func updateCamera(yaw: Float, pitch: Float, distance: Float, center: SIMD3<Float>) {
            guard let cameraAnchor, let camera = cameraAnchor.children.first else { return }
            let clampedPitch = max(-1.2, min(1.2, pitch))
            let x = center.x + distance * cos(clampedPitch) * sin(yaw)
            let y = center.y + distance * sin(clampedPitch)
            let z = center.z + distance * cos(clampedPitch) * cos(yaw)
            camera.position = SIMD3(x, y, z)
            camera.look(at: center, from: camera.position, relativeTo: nil)
        }

        private func makeEntity(from mesh: ClassifiedMesh) -> ModelEntity? {
            guard mesh.triangleCount > 0 else { return nil }
            var descriptor = MeshDescriptor(name: "carte")
            descriptor.positions = MeshBuffers.Positions(mesh.vertices)
            descriptor.primitives = .triangles(mesh.indices)
            do {
                let resource = try MeshResource.generate(from: [descriptor])
                let material = SimpleMaterial(color: .init(white: 0.82, alpha: 1), isMetallic: false)
                return ModelEntity(mesh: resource, materials: [material])
            } catch {
                return nil
            }
        }
    }
}
