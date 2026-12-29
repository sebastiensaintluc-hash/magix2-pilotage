import Foundation
#if canImport(Magix2Safety)
import Magix2Safety
#endif
import simd

public struct ProjectedSample: Equatable, Sendable {
    public var pixelX: Int
    public var pixelY: Int
    public var depth: Float
    public var confidence: UInt8
    public var camera: SIMD3<Float>
    public var world: SIMD3<Float>
}

/// Projette une carte de profondeur dans le repère monde.
public struct DepthProjector: Sendable {
    public init() {}

    public func project(
        frame: DepthFrame,
        pose: RigidPose,
        intrinsics: CameraIntrinsics,
        sampleStride: Int = 2,
        minConfidence: UInt8 = 1,
        occlusion: OcclusionMask? = nil,
        maxRangeMeters: Float = 5.0
    ) -> [ProjectedSample] {
        guard frame.isValid else { return [] }
        let stride = max(sampleStride, 1)
        let scaled = intrinsics.width == frame.width && intrinsics.height == frame.height
            ? intrinsics
            : intrinsics.scaled(toWidth: frame.width, height: frame.height)
        var samples: [ProjectedSample] = []
        samples.reserveCapacity((frame.width / stride) * (frame.height / stride))

        var y = 0
        while y < frame.height {
            var x = 0
            while x < frame.width {
                defer { x += stride }
                if let occlusion, occlusion.width == frame.width, occlusion.height == frame.height,
                   occlusion.isOccluded(x: x, y: y) {
                    continue
                }
                let depth = frame.depth(x: x, y: y)
                guard depth.isFinite, depth > 0.08, depth <= maxRangeMeters else { continue }
                let confidence = frame.confidenceValue(x: x, y: y) ?? 2
                guard confidence >= minConfidence else { continue }

                let camera = SIMD3<Float>(
                    (Float(x) - scaled.cx) * depth / scaled.fx,
                    -(Float(y) - scaled.cy) * depth / scaled.fy,
                    -depth
                )
                let world = pose.transformPoint(camera)
                samples.append(
                    ProjectedSample(
                        pixelX: x,
                        pixelY: y,
                        depth: depth,
                        confidence: confidence,
                        camera: camera,
                        world: world
                    )
                )
            }
            y += stride
        }
        return samples
    }

    /// Distance médiane robuste dans une boîte image, pixels peu fiables écartés.
    public func medianDepth(
        frame: DepthFrame,
        box: ImageBox,
        minConfidence: UInt8 = 1
    ) -> Float? {
        guard frame.isValid else { return nil }
        let x0 = max(0, Int((box.x * Float(frame.width)).rounded(.down)))
        let y0 = max(0, Int((box.y * Float(frame.height)).rounded(.down)))
        let x1 = min(frame.width, Int(((box.x + box.width) * Float(frame.width)).rounded(.up)))
        let y1 = min(frame.height, Int(((box.y + box.height) * Float(frame.height)).rounded(.up)))
        guard x1 > x0, y1 > y0 else { return nil }

        var values: [Float] = []
        values.reserveCapacity((x1 - x0) * (y1 - y0))
        for y in y0..<y1 {
            for x in x0..<x1 {
                let depth = frame.depth(x: x, y: y)
                let confidence = frame.confidenceValue(x: x, y: y) ?? 2
                if depth.isFinite, depth > 0.08, depth < 8, confidence >= minConfidence {
                    values.append(depth)
                }
            }
        }
        guard values.count >= 6 else { return nil }
        values.sort()
        return values[values.count / 2]
    }
}

/// Boîte normalisée 0...1 dans l’image, origine en haut à gauche.
public struct ImageBox: Equatable, Sendable, Codable {
    public var x: Float
    public var y: Float
    public var width: Float
    public var height: Float

    public init(x: Float, y: Float, width: Float, height: Float) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var midX: Float { x + width * 0.5 }
    public var midY: Float { y + height * 0.5 }

    public func iou(with other: ImageBox) -> Float {
        let ax2 = x + width
        let ay2 = y + height
        let bx2 = other.x + other.width
        let by2 = other.y + other.height
        let ix1 = max(x, other.x)
        let iy1 = max(y, other.y)
        let ix2 = min(ax2, bx2)
        let iy2 = min(ay2, by2)
        let iw = max(0, ix2 - ix1)
        let ih = max(0, iy2 - iy1)
        let inter = iw * ih
        let union = width * height + other.width * other.height - inter
        return union > 0 ? inter / union : 0
    }
}
