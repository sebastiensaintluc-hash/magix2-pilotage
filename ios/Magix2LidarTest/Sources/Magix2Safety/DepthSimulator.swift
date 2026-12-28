import Foundation

/// Génère une carte de distance animée réaliste pour le Simulateur Xcode ou le mode Simulation.
public struct DepthSimulator: Sendable {
    public var width: Int
    public var height: Int

    public init(width: Int = 192, height: Int = 256) {
        self.width = width
        self.height = height
    }

    /// `time` en secondes. Cycle d’environ 12 s : libre → ralentir → stop → recul.
    public func frame(at time: TimeInterval) -> DepthFrame {
        let cycle = time.truncatingRemainder(dividingBy: 12.0)
        let obstacleDistance = obstacleDistance(for: cycle)
        let obstacleCenterX = obstacleCenterX(for: cycle)

        var depths = [Float](repeating: 3.4, count: width * height)
        var confidence = [UInt8](repeating: 2, count: width * height)

        for y in 0..<height {
            let v = Float(y) / Float(max(height - 1, 1))
            for x in 0..<width {
                let u = Float(x) / Float(max(width - 1, 1))
                var depth = backgroundDepth(u: u, v: v)

                // Obstacle mobile au centre, assez large pour peser dans le percentile.
                let dx = (u - obstacleCenterX) / 0.20
                let dy = (v - 0.50) / 0.24
                let blob = dx * dx + dy * dy
                if blob < 0.72 {
                    depth = obstacleDistance
                } else if blob < 1 {
                    let mix = (1 - blob) / 0.28
                    depth = depth * (1 - mix) + obstacleDistance * mix
                }

                let noise = 0.012 * sin(Float(time) * 3.1 + u * 17 + v * 11)
                depth += noise

                let index = y * width + x
                if (x * 13 + y * 7 + Int(time * 10)) % 97 == 0 {
                    depths[index] = .nan
                    confidence[index] = 0
                } else {
                    depths[index] = max(depth, 0.12)
                    confidence[index] = v < 0.18 ? 1 : 2
                }
            }
        }

        return DepthFrame(width: width, height: height, depths: depths, confidence: confidence)
    }

    private func backgroundDepth(u: Float, v: Float) -> Float {
        // Sol plus proche en bas (hors bande utile), murs latéraux au-delà du seuil Ralentir.
        let floor = 0.55 + (1 - v) * 2.4
        let wallLeft = 2.25 + u * 0.3
        let wallRight = 2.35 + (1 - u) * 0.3
        let back = 3.3 - abs(u - 0.5) * 0.3
        if v > 0.82 {
            return floor
        }
        if u < 0.10 {
            return wallLeft
        }
        if u > 0.90 {
            return wallRight
        }
        return back
    }

    private func obstacleDistance(for cycle: TimeInterval) -> Float {
        switch cycle {
        case 0..<3:
            return 2.50
        case 3..<6:
            let t = Float((cycle - 3) / 3)
            return 2.50 - t * 1.20
        case 6..<9:
            let t = Float((cycle - 6) / 3)
            return 1.30 - t * 0.90
        default:
            let t = Float((cycle - 9) / 3)
            return 0.55 + t * 1.95
        }
    }

    private func obstacleCenterX(for cycle: TimeInterval) -> Float {
        0.50 + 0.06 * Float(sin(cycle * 0.7))
    }
}
