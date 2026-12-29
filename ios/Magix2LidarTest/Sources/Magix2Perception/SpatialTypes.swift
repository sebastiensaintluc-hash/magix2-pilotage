import Foundation
import simd

/// Pose rigide dans le repère monde ARKit (Y vers le haut, aligné sur la gravité).
public struct RigidPose: Equatable, Sendable {
    public var rotation: simd_quatf
    public var translation: SIMD3<Float>

    public init(rotation: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), translation: SIMD3<Float> = .zero) {
        self.rotation = rotation
        self.translation = translation
    }

    public init(matrix: simd_float4x4) {
        self.rotation = simd_quatf(matrix)
        self.translation = SIMD3<Float>(matrix.columns.3.x, matrix.columns.3.y, matrix.columns.3.z)
    }

    public var matrix: simd_float4x4 {
        var m = simd_float4x4(rotation)
        m.columns.3 = SIMD4<Float>(translation.x, translation.y, translation.z, 1)
        return m
    }

    public func transformPoint(_ point: SIMD3<Float>) -> SIMD3<Float> {
        rotation.act(point) + translation
    }

    public func inverseTransformPoint(_ point: SIMD3<Float>) -> SIMD3<Float> {
        rotation.inverse.act(point - translation)
    }

    /// Lacet autour de la verticale, 0 = +Z monde, positif vers +X.
    public var yawRadians: Float {
        let forward = rotation.act(SIMD3<Float>(0, 0, -1))
        return atan2(forward.x, -forward.z)
    }

    public static func yaw(_ radians: Float, translation: SIMD3<Float> = .zero) -> RigidPose {
        RigidPose(rotation: simd_quatf(angle: radians, axis: SIMD3<Float>(0, 1, 0)), translation: translation)
    }
}

/// Paramètres internes d’une caméra pinhole, en pixels de la carte de profondeur.
public struct CameraIntrinsics: Equatable, Sendable {
    public var fx: Float
    public var fy: Float
    public var cx: Float
    public var cy: Float
    public var width: Int
    public var height: Int

    public init(fx: Float, fy: Float, cx: Float, cy: Float, width: Int, height: Int) {
        self.fx = fx
        self.fy = fy
        self.cx = cx
        self.cy = cy
        self.width = width
        self.height = height
    }

    /// Intrinsèques approximatives d’un iPhone LiDAR, mises à l’échelle de la carte.
    public static func lidarDefault(width: Int, height: Int) -> CameraIntrinsics {
        let scaleX = Float(width) / 192
        let scaleY = Float(height) / 256
        return CameraIntrinsics(
            fx: 160 * scaleX,
            fy: 160 * scaleY,
            cx: Float(width) * 0.5,
            cy: Float(height) * 0.5,
            width: width,
            height: height
        )
    }

    public func scaled(toWidth width: Int, height: Int) -> CameraIntrinsics {
        let sx = Float(width) / Float(max(self.width, 1))
        let sy = Float(height) / Float(max(self.height, 1))
        return CameraIntrinsics(fx: fx * sx, fy: fy * sy, cx: cx * sx, cy: cy * sy, width: width, height: height)
    }
}

/// Point 2D dans le plan du sol (X, Z du monde ARKit).
public struct GroundPoint: Equatable, Sendable, Hashable, Codable {
    public var x: Float
    public var z: Float

    public init(x: Float, z: Float) {
        self.x = x
        self.z = z
    }

    public init(_ v: SIMD3<Float>) {
        self.x = v.x
        self.z = v.z
    }

    public var simd: SIMD2<Float> { SIMD2(x, z) }

    public func distance(to other: GroundPoint) -> Float {
        hypot(x - other.x, z - other.z)
    }
}

/// Transformation plane session → carte (translation + lacet).
public struct PlanarTransform: Equatable, Sendable, Codable {
    public var dx: Float
    public var dz: Float
    public var yawRadians: Float

    public init(dx: Float = 0, dz: Float = 0, yawRadians: Float = 0) {
        self.dx = dx
        self.dz = dz
        self.yawRadians = yawRadians
    }

    public static let identity = PlanarTransform()

    public func apply(_ point: GroundPoint) -> GroundPoint {
        let c = cos(yawRadians)
        let s = sin(yawRadians)
        return GroundPoint(
            x: c * point.x - s * point.z + dx,
            z: s * point.x + c * point.z + dz
        )
    }

    public func apply(yaw: Float) -> Float {
        yaw + yawRadians
    }

    public func inverted() -> PlanarTransform {
        let c = cos(-yawRadians)
        let s = sin(-yawRadians)
        return PlanarTransform(
            dx: -(c * dx - s * dz),
            dz: -(s * dx + c * dz),
            yawRadians: -yawRadians
        )
    }
}

public enum TrackingQuality: String, Equatable, Sendable, Codable {
    case normal
    case limitedInitializing
    case limitedRelocalizing
    case limitedExcessiveMotion
    case limitedInsufficientFeatures
    case notAvailable

    public var allowsMapping: Bool { self == .normal }

    public var frenchLabel: String {
        switch self {
        case .normal: return "Suivi normal"
        case .limitedInitializing: return "Initialisation du suivi"
        case .limitedRelocalizing: return "Recherche de ma position…"
        case .limitedExcessiveMotion: return "Mouvement trop rapide"
        case .limitedInsufficientFeatures: return "Lumière insuffisante"
        case .notAvailable: return "Suivi perdu"
        }
    }
}
