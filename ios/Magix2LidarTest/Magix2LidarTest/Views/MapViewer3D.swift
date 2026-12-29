#if canImport(Magix2Perception)
import Magix2Perception
#endif
#if canImport(Magix2World)
import Magix2World
#endif
import SceneKit
import SwiftUI
import UIKit

/// Visualiseur 3D GPU, cadré sur les bornes réelles de la carte.
struct MapViewer3D: UIViewRepresentable {
    var mesh: ClassifiedMesh
    var hideCeiling: Bool
    var sliceHeight: Float
    var yaw: Float
    var pitch: Float
    var distance: Float
    var places: [NamedPlace]
    var path: [GroundPoint]
    var floorY: Float

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.scene = SCNScene()
        view.backgroundColor = UIColor(red: 0.08, green: 0.09, blue: 0.11, alpha: 1)
        view.allowsCameraControl = false
        view.autoenablesDefaultLighting = false
        view.antialiasingMode = .multisampling4X
        context.coordinator.install(on: view)
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        context.coordinator.update(
            view: uiView,
            mesh: mesh,
            hideCeiling: hideCeiling,
            sliceHeight: sliceHeight,
            yaw: yaw,
            pitch: pitch,
            distance: distance,
            places: places,
            path: path,
            floorY: floorY
        )
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        private var meshSignature = ""
        private let meshNode = SCNNode()
        private let overlayNode = SCNNode()
        private let cameraNode = SCNNode()

        func install(on view: SCNView) {
            guard let scene = view.scene else { return }
            let ambient = SCNNode()
            ambient.light = SCNLight()
            ambient.light?.type = .ambient
            ambient.light?.intensity = 400
            let sun = SCNNode()
            sun.light = SCNLight()
            sun.light?.type = .directional
            sun.light?.intensity = 800
            sun.eulerAngles = SCNVector3(-0.9, 0.6, 0)
            cameraNode.camera = SCNCamera()
            cameraNode.camera?.zFar = 80
            scene.rootNode.addChildNode(ambient)
            scene.rootNode.addChildNode(sun)
            scene.rootNode.addChildNode(meshNode)
            scene.rootNode.addChildNode(overlayNode)
            scene.rootNode.addChildNode(cameraNode)
            view.pointOfView = cameraNode
        }

        func update(
            view: SCNView,
            mesh: ClassifiedMesh,
            hideCeiling: Bool,
            sliceHeight: Float,
            yaw: Float,
            pitch: Float,
            distance: Float,
            places: [NamedPlace],
            path: [GroundPoint],
            floorY: Float
        ) {
            let signature = "\(mesh.triangleCount)-\(hideCeiling)-\(sliceHeight)-\(places.count)-\(path.count)"
            if signature != meshSignature {
                meshSignature = signature
                rebuild(mesh: mesh, hideCeiling: hideCeiling, sliceHeight: sliceHeight, places: places, path: path, floorY: floorY)
            }
            let center = mesh.boundsCenter
            let radius = max(mesh.boundsExtent, 2)
            let dist = max(distance, radius * 0.9)
            let cp = cos(pitch), sp = sin(pitch)
            let cy = cos(yaw), sy = sin(yaw)
            cameraNode.position = SCNVector3(
                center.x + dist * cp * sy,
                center.y + dist * sp,
                center.z + dist * cp * cy
            )
            cameraNode.look(at: SCNVector3(center.x, center.y, center.z))
        }

        private func rebuild(
            mesh: ClassifiedMesh,
            hideCeiling: Bool,
            sliceHeight: Float,
            places: [NamedPlace],
            path: [GroundPoint],
            floorY: Float
        ) {
            meshNode.geometry = geometry(from: mesh.sliced(aboveFloor: sliceHeight, hideCeiling: hideCeiling))
            overlayNode.childNodes.forEach { $0.removeFromParentNode() }
            for place in places {
                let sphere = SCNSphere(radius: 0.08)
                sphere.firstMaterial?.diffuse.contents = UIColor.systemOrange
                let node = SCNNode(geometry: sphere)
                node.position = SCNVector3(place.point.x, floorY + 0.12, place.point.z)
                overlayNode.addChildNode(node)
                let text = SCNText(string: place.name, extrusionDepth: 0.4)
                text.font = UIFont.boldSystemFont(ofSize: 8)
                text.firstMaterial?.diffuse.contents = UIColor.white
                let label = SCNNode(geometry: text)
                label.scale = SCNVector3(0.03, 0.03, 0.03)
                label.position = SCNVector3(place.point.x, floorY + 0.35, place.point.z)
                label.constraints = [SCNBillboardConstraint()]
                overlayNode.addChildNode(label)
            }
            if path.count >= 2 {
                for index in 1..<path.count {
                    let a = path[index - 1]
                    let b = path[index]
                    let dx = b.x - a.x
                    let dz = b.z - a.z
                    let length = hypot(dx, dz)
                    guard length > 0.02 else { continue }
                    let cylinder = SCNCylinder(radius: 0.03, height: CGFloat(length))
                    cylinder.firstMaterial?.diffuse.contents = UIColor.systemYellow
                    let node = SCNNode(geometry: cylinder)
                    node.position = SCNVector3((a.x + b.x) * 0.5, floorY + 0.04, (a.z + b.z) * 0.5)
                    node.eulerAngles.x = .pi / 2
                    node.eulerAngles.y = atan2(dx, dz)
                    overlayNode.addChildNode(node)
                }
            }
        }

        private func geometry(from mesh: ClassifiedMesh) -> SCNGeometry? {
            guard mesh.triangleCount > 0 else { return nil }
            let vertices = mesh.vertices.map { SCNVector3($0.x, $0.y, $0.z) }
            let source = SCNGeometrySource(vertices: vertices)
            var elements: [SCNGeometryElement] = []
            var groups: [UInt8: [UInt32]] = [:]
            for t in 0..<mesh.triangleCount {
                let cls = t < mesh.classes.count ? mesh.classes[t] : 0
                groups[cls, default: []].append(contentsOf: [
                    mesh.indices[t * 3], mesh.indices[t * 3 + 1], mesh.indices[t * 3 + 2]
                ])
            }
            var materials: [SCNMaterial] = []
            for (cls, indices) in groups.sorted(by: { $0.key < $1.key }) {
                let data = indices.withUnsafeBufferPointer { Data(buffer: $0) }
                elements.append(
                    SCNGeometryElement(
                        data: data,
                        primitiveType: .triangles,
                        primitiveCount: indices.count / 3,
                        bytesPerIndex: MemoryLayout<UInt32>.size
                    )
                )
                let material = SCNMaterial()
                material.diffuse.contents = color(cls)
                material.lightingModel = .blinn
                material.isDoubleSided = true
                materials.append(material)
            }
            let geometry = SCNGeometry(sources: [source], elements: elements)
            geometry.materials = materials
            return geometry
        }

        private func color(_ raw: UInt8) -> UIColor {
            switch MeshClass(rawValue: raw) ?? .none {
            case .floor: return UIColor(red: 0.75, green: 0.78, blue: 0.72, alpha: 1)
            case .wall: return UIColor(red: 0.45, green: 0.50, blue: 0.58, alpha: 1)
            case .ceiling: return UIColor(red: 0.85, green: 0.85, blue: 0.88, alpha: 1)
            case .table: return UIColor(red: 0.62, green: 0.42, blue: 0.22, alpha: 1)
            case .seat: return UIColor(red: 0.25, green: 0.40, blue: 0.70, alpha: 1)
            case .door: return UIColor(red: 0.80, green: 0.55, blue: 0.20, alpha: 1)
            case .window: return UIColor(red: 0.45, green: 0.70, blue: 0.85, alpha: 1)
            case .none: return .gray
            }
        }
    }
}
