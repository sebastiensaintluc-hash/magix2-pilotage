import ARKit
import SceneKit
import SwiftUI
#if canImport(Magix2Perception)
import Magix2Perception
#endif

struct ARCameraView: UIViewRepresentable {
    let session: ARSession
    var path: [GroundPoint] = []
    var floorY: Float = 0

    func makeUIView(context: Context) -> ARSCNView {
        let view = ARSCNView(frame: .zero)
        view.session = session
        view.automaticallyUpdatesLighting = false
        view.scene = SCNScene()
        view.isUserInteractionEnabled = false
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.contentMode = .scaleAspectFill
        return view
    }

    func updateUIView(_ uiView: ARSCNView, context: Context) {
        if uiView.session !== session {
            uiView.session = session
        }
        context.coordinator.draw(path: path, floorY: floorY, in: uiView.scene)
    }

    static func dismantleUIView(_ uiView: ARSCNView, coordinator: Coordinator) {
        // La session appartient au contrôleur. La mettre en pause ici couperait le LiDAR
        // dès que SwiftUI retire la vue, y compris pendant un simple changement d’écran.
        uiView.scene.rootNode.childNodes.forEach { $0.removeFromParentNode() }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        private var signature = ""

        func draw(path: [GroundPoint], floorY: Float, in scene: SCNScene) {
            let next = path.map { "\($0.x),\($0.z)" }.joined(separator: ";") + "@\(floorY)"
            guard next != signature else { return }
            signature = next
            scene.rootNode.childNode(withName: "chemin", recursively: false)?.removeFromParentNode()
            guard path.count >= 2 else { return }
            let root = SCNNode()
            root.name = "chemin"
            for index in 1..<path.count {
                let a = path[index - 1]
                let b = path[index]
                let dx = b.x - a.x
                let dz = b.z - a.z
                let length = hypot(dx, dz)
                guard length > 0.02 else { continue }
                let cylinder = SCNCylinder(radius: 0.025, height: CGFloat(length))
                cylinder.firstMaterial?.diffuse.contents = UIColor.systemYellow
                cylinder.firstMaterial?.emission.contents = UIColor.systemYellow
                let node = SCNNode(geometry: cylinder)
                node.position = SCNVector3((a.x + b.x) * 0.5, floorY + 0.02, (a.z + b.z) * 0.5)
                node.eulerAngles.x = .pi / 2
                node.eulerAngles.y = atan2(dx, dz)
                root.addChildNode(node)
            }
            scene.rootNode.addChildNode(root)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ARSCNView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}
