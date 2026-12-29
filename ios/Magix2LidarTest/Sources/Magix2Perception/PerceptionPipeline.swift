import Foundation
#if canImport(Magix2Safety)
import Magix2Safety
#endif
import simd

public struct PerceptionSnapshot: Sendable {
    public var grid: OccupancyGrid
    public var floorY: Float
    public var objects: [TrackedObject]
    public var tracking: TrackingQuality
    public var wheelchairPose: RigidPose
    public var cameraPose: RigidPose
    public var trajectory: [GroundPoint]
    public var mesh: ClassifiedMesh
    public var classes2D: [UInt8]
    public var statusMessage: String
}

/// Chaîne perception : projection, sol, grille, suivi d’objets.
public final class PerceptionPipeline: @unchecked Sendable {
    public var profile: WheelchairProfile
    public var grid: OccupancyGrid
    public var tracker: ObjectTracker
    public var trajectory: [GroundPoint]
    public var lastFloorY: Float
    public var mesh: ClassifiedMesh
    public var accumulateEnabled: Bool
    private var rasterizedMeshCount = -1
    private var cachedClasses: [UInt8] = []

    private let projector = DepthProjector()
    private var lastTrajectoryPoint: GroundPoint?

    public init(profile: WheelchairProfile = .magixII) {
        self.profile = profile
        self.grid = OccupancyGrid()
        self.tracker = ObjectTracker()
        self.trajectory = []
        self.lastFloorY = 0
        self.mesh = ClassifiedMesh()
        self.accumulateEnabled = true
    }

    public func resetGrid() {
        grid.reset()
        trajectory.removeAll()
        lastTrajectoryPoint = nil
        tracker = ObjectTracker()
    }

    public func process(
        frame: DepthFrame,
        cameraPose: RigidPose,
        wheelchairPose: RigidPose,
        intrinsics: CameraIntrinsics,
        tracking: TrackingQuality,
        detections: [RawDetection],
        mesh: ClassifiedMesh?,
        time: Float,
        orientation: CaptureOrientation = .aligned
    ) -> PerceptionSnapshot {
        if let mesh {
            self.mesh = mesh
            rasterizedMeshCount = -1
        }
        var status = tracking.frenchLabel
        let canMap = tracking.allowsMapping && accumulateEnabled

        let samples = projector.project(
            frame: frame,
            pose: cameraPose,
            intrinsics: intrinsics,
            sampleStride: 3,
            minConfidence: 1,
            occlusion: profile.calibration.occlusionMask,
            orientation: orientation
        )
        let floorY = FloorEstimator(maxUsefulHeight: profile.usefulHeightMeters)
            .estimateHeight(points: samples.map(\.world))
        lastFloorY = floorY
        let classifier = FloorEstimator(maxUsefulHeight: profile.usefulHeightMeters)

        if canMap {
            grid.integrate(
                samples: samples,
                cameraGround: GroundPoint(cameraPose.translation),
                floorY: floorY,
                classifier: classifier,
                time: time
            )
            let gp = GroundPoint(wheelchairPose.translation)
            if lastTrajectoryPoint == nil || lastTrajectoryPoint!.distance(to: gp) > 0.08 {
                trajectory.append(gp)
                lastTrajectoryPoint = gp
            }
        } else {
            status = tracking == .limitedInsufficientFeatures ? "Lumière insuffisante" : "Suivi perdu"
        }

        var distances: [Float?] = []
        var grounds: [GroundPoint?] = []
        for detection in detections {
            let median = projector.medianDepth(frame: frame, box: detection.box)
            distances.append(median)
            if let median {
                let u = detection.box.midX * Float(frame.width)
                let v = detection.box.midY * Float(frame.height)
                let camera = CameraGeometry.unprojectOriented(
                    x: u,
                    y: v,
                    depth: median,
                    sensorIntrinsics: intrinsics,
                    orientation: orientation
                )
                let world = cameraPose.transformPoint(camera)
                grounds.append(GroundPoint(world))
            } else {
                grounds.append(nil)
            }
        }
        let objects = tracker.update(detections, distances: distances, grounds: grounds)
        let classes2D: [UInt8]
        if self.mesh.triangleCount != rasterizedMeshCount || cachedClasses.count != grid.width * grid.height {
            cachedClasses = rasterizeClasses()
            rasterizedMeshCount = self.mesh.triangleCount
            classes2D = cachedClasses
        } else {
            classes2D = cachedClasses
        }

        return PerceptionSnapshot(
            grid: grid,
            floorY: floorY,
            objects: objects,
            tracking: tracking,
            wheelchairPose: wheelchairPose,
            cameraPose: cameraPose,
            trajectory: trajectory,
            mesh: self.mesh,
            classes2D: classes2D,
            statusMessage: status
        )
    }

    public func rasterizeClasses() -> [UInt8] {
        var cells = [UInt8](repeating: MeshClass.none.rawValue, count: grid.width * grid.height)
        guard mesh.triangleCount > 0 else { return cells }
        for t in 0..<mesh.triangleCount {
            let cls = mesh.classes[t]
            if cls == MeshClass.ceiling.rawValue { continue }
            let i0 = Int(mesh.indices[t * 3])
            let p = mesh.vertices[i0]
            let c = grid.cellCoord(for: GroundPoint(p))
            if let i = grid.index(x: c.x, z: c.z) {
                if cls == MeshClass.floor.rawValue && cells[i] != MeshClass.none.rawValue { continue }
                cells[i] = cls
            }
        }
        return cells
    }
}
