import Foundation
import simd

public enum PointClass: String, Equatable, Sendable, Codable {
    case floor
    case obstacle
    case above
    case below
    case unknown
}

/// Estime un plan de sol horizontal et classe les points.
public struct FloorEstimator: Sendable {
    public var minObstacleHeight: Float
    public var maxUsefulHeight: Float

    public init(minObstacleHeight: Float = 0.05, maxUsefulHeight: Float = 1.20) {
        self.minObstacleHeight = minObstacleHeight
        self.maxUsefulHeight = maxUsefulHeight
    }

    /// Hauteur du sol : percentile bas des Y, consolidé si un plan ARKit est fourni.
    public func estimateHeight(points: [SIMD3<Float>], arkitFloorY: Float? = nil) -> Float {
        if let arkitFloorY { return arkitFloorY }
        guard !points.isEmpty else { return 0 }
        var ys = points.map(\.y)
        ys.sort()
        let index = min(ys.count - 1, max(0, Int(Float(ys.count) * 0.12)))
        return ys[index]
    }

    public func classify(point: SIMD3<Float>, floorY: Float) -> PointClass {
        let height = point.y - floorY
        if height < -0.08 { return .below }
        if height < minObstacleHeight { return .floor }
        if height <= maxUsefulHeight { return .obstacle }
        return .above
    }
}
