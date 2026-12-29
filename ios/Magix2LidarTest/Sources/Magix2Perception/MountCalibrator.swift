import Foundation
#if canImport(Magix2Safety)
import Magix2Safety
#endif
import simd

/// Calibration du support : mur, avance de 1 m, masque d’auto-occlusion.
public struct MountCalibrator: Sendable {
    public init() {}

    public struct WallEstimate: Equatable, Sendable {
        public var heightMeters: Float
        public var pitchRadians: Float
        public var lateralOffsetMeters: Float
        public var wallDistanceMeters: Float
        public var floorHeightMeters: Float
    }

    /// Estime hauteur, inclinaison et décalage à partir d’une carte face à un mur.
    public func estimateAgainstWall(
        frame: DepthFrame,
        pose: RigidPose,
        intrinsics: CameraIntrinsics,
        measuredWallDistanceMeters: Float
    ) -> WallEstimate? {
        guard frame.isValid else { return nil }
        let projector = DepthProjector()
        let points = projector.project(
            frame: frame,
            pose: pose,
            intrinsics: intrinsics,
            sampleStride: 2,
            minConfidence: 1
        )
        guard points.count > 40 else { return nil }

        let floorY = FloorEstimator().estimateHeight(points: points.map(\.world))
        let cameraHeight = pose.translation.y - floorY

        // Mur : points dont la profondeur est proche de la distance mesurée.
        var wallPoints: [SIMD3<Float>] = []
        wallPoints.reserveCapacity(points.count / 3)
        for sample in points {
            if abs(sample.depth - measuredWallDistanceMeters) < 0.18 {
                wallPoints.append(sample.world)
            }
        }
        guard wallPoints.count > 20 else { return nil }

        let meanX = wallPoints.reduce(Float(0)) { $0 + $1.x } / Float(wallPoints.count)
        let cameraX = pose.translation.x
        let lateral = cameraX - meanX

        let forward = pose.rotation.act(SIMD3<Float>(0, 0, -1))
        let pitch = asin(max(-1, min(1, forward.y)))

        return WallEstimate(
            heightMeters: max(0.4, cameraHeight),
            pitchRadians: pitch,
            lateralOffsetMeters: lateral,
            wallDistanceMeters: measuredWallDistanceMeters,
            floorHeightMeters: floorY
        )
    }

    /// Vérifie qu’une avance d’environ 1 m suit l’axe avant estimé.
    public func verifyForwardAxis(
        start: RigidPose,
        end: RigidPose,
        expectedDistanceMeters: Float = 1.0,
        toleranceMeters: Float = 0.25
    ) -> (ok: Bool, yawErrorRadians: Float, traveledMeters: Float) {
        let delta = end.translation - start.translation
        let traveled = hypot(delta.x, delta.z)
        let motionYaw = atan2(delta.x, -delta.z)
        var yawError = motionYaw - start.yawRadians
        while yawError > .pi { yawError -= 2 * .pi }
        while yawError < -.pi { yawError += 2 * .pi }
        let ok = abs(traveled - expectedDistanceMeters) <= toleranceMeters && abs(yawError) < 0.25
        return (ok, yawError, traveled)
    }

    /// Pixels trop proches, typiquement jambes, repose-pieds et accoudoirs.
    public func captureOcclusionMask(
        frame: DepthFrame,
        nearThresholdMeters: Float = 0.55
    ) -> OcclusionMask {
        var bits = [UInt8](repeating: 0, count: frame.width * frame.height)
        for y in 0..<frame.height {
            for x in 0..<frame.width {
                let depth = frame.depth(x: x, y: y)
                let conf = frame.confidenceValue(x: x, y: y) ?? 2
                if depth.isFinite, depth > 0.05, depth < nearThresholdMeters, conf >= 1 {
                    bits[y * frame.width + x] = 1
                }
            }
        }
        return OcclusionMask(width: frame.width, height: frame.height, bits: bits)
    }

    public func apply(
        estimate: WallEstimate,
        yawOffsetRadians: Float,
        mask: OcclusionMask?,
        onto calibration: MountCalibration
    ) -> MountCalibration {
        var result = calibration
        result.heightMeters = estimate.heightMeters
        result.pitchRadians = estimate.pitchRadians
        result.lateralOffsetMeters = estimate.lateralOffsetMeters
        result.yawOffsetRadians = yawOffsetRadians
        result.occlusionMask = mask
        result.isCalibrated = true
        return result
    }
}
