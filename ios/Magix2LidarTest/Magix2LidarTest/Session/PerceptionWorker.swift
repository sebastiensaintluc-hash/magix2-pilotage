import ARKit
import CoreVideo
import Foundation
import simd
#if canImport(Magix2Perception)
import Magix2Perception
#endif
#if canImport(Magix2Planning)
import Magix2Planning
#endif
#if canImport(Magix2Recording)
import Magix2Recording
#endif
#if canImport(Magix2Safety)
import Magix2Safety
#endif
import UIKit

struct WorkerInput {
    var depthData: ARDepthData
    var orientation: UIInterfaceOrientation
    var transform: simd_float4x4
    var tracking: TrackingQuality
    var imageResolution: CGSize
    var intrinsics: simd_float3x3
    var anchors: [ARMeshAnchor]
    var detections: [RawDetection]
    var profile: WheelchairProfile
    var settings: SafetySettings
    var showOverlay: Bool
    var recording: Bool
    var extractMesh: Bool
    var time: Float
}

struct WorkerOutput {
    var frame: DepthFrame
    var intrinsics: CameraIntrinsics
    var snapshot: PerceptionSnapshot
    var decision: SafetyDecision
    var overlay: UIImage?
    var mesh: ClassifiedMesh?
}

/// Travail lourd hors du thread principal : profondeur, sécurité, grille, maillage, disque.
final class PerceptionWorker: @unchecked Sendable {
    private var pipeline: PerceptionPipeline
    private var filter = SafetyFilter()
    private let analyzer = DepthZoneAnalyzer()
    private let recorder: SessionRecorder
    private var lastMesh = ClassifiedMesh()

    init(profile: WheelchairProfile, recorder: SessionRecorder) {
        self.pipeline = PerceptionPipeline(profile: profile)
        self.recorder = recorder
    }

    func resetGrid() {
        pipeline.resetGrid()
        pipeline.mesh = ClassifiedMesh()
        lastMesh = ClassifiedMesh()
        filter.reset()
    }

    func replaceGrid(_ grid: OccupancyGrid, trajectory: [GroundPoint], mesh: ClassifiedMesh?) {
        pipeline.grid = grid
        pipeline.trajectory = trajectory
        if let mesh { pipeline.mesh = mesh }
    }

    var lastFloorY: Float { pipeline.lastFloorY }
    var nearestObjects: [TrackedObject] { pipeline.tracker.nearest(limit: 3) }

    func process(_ input: WorkerInput) -> WorkerOutput? {
        guard let frame = DepthBufferConverter.makeFrame(from: input.depthData, orientation: input.orientation) else { return nil }
        let sensorWidth = CVPixelBufferGetWidth(input.depthData.depthMap)
        let sensorHeight = CVPixelBufferGetHeight(input.depthData.depthMap)
        let scaleX = Float(sensorWidth) / Float(input.imageResolution.width)
        let scaleY = Float(sensorHeight) / Float(input.imageResolution.height)
        let cameraIntrinsics = CameraIntrinsics(
            fx: input.intrinsics[0, 0] * scaleX,
            fy: input.intrinsics[1, 1] * scaleY,
            cx: input.intrinsics[2, 0] * scaleX,
            cy: input.intrinsics[2, 1] * scaleY,
            width: sensorWidth,
            height: sensorHeight
        )
        var zoneAnalyzer = analyzer
        zoneAnalyzer.settings = input.settings
        let analysis = zoneAnalyzer.analyze(frame)
        var decision = filter.evaluate(analysis: analysis, settings: input.settings)
        if !input.tracking.allowsMapping {
            decision = SafetyDecision(state: .stop, speedFactor: 0, analysis: analysis, reason: "Suivi perdu. STOP.")
        }
        let overlay = input.showOverlay ? DepthColorizer.makeImage(from: frame, settings: input.settings) : nil

        var meshUpdate: ClassifiedMesh?
        if input.extractMesh, !input.anchors.isEmpty {
            lastMesh = MeshExtractor.classifiedMesh(from: input.anchors)
            meshUpdate = lastMesh
        }

        let cameraPose = RigidPose(matrix: input.transform)
        let wheelchair = CameraGeometry.wheelchairPose(
            camera: cameraPose,
            calibration: input.profile.calibration,
            floorY: pipeline.lastFloorY
        )
        pipeline.profile = input.profile
        pipeline.accumulateEnabled = input.tracking.allowsMapping
        let capture = CaptureOrientation.from(input.orientation)
        let snapshot = pipeline.process(
            frame: frame,
            cameraPose: cameraPose,
            wheelchairPose: wheelchair,
            intrinsics: cameraIntrinsics,
            tracking: input.tracking,
            detections: input.detections,
            mesh: meshUpdate,
            time: input.time,
            orientation: capture
        )
        if input.recording {
            try? recorder.append(
                frame: frame,
                timestamp: Double(input.time),
                cameraPose: cameraPose,
                wheelchairPose: wheelchair,
                tracking: input.tracking,
                safety: decision.state,
                intrinsics: cameraIntrinsics,
                detections: snapshot.objects
            )
        }
        return WorkerOutput(
            frame: frame,
            intrinsics: cameraIntrinsics,
            snapshot: snapshot,
            decision: decision,
            overlay: overlay,
            mesh: meshUpdate
        )
    }
}
