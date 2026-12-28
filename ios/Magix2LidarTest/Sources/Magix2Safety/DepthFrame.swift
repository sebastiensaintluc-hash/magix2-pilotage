import Foundation

/// Carte de profondeur métrique, indépendante d’ARKit.
/// Les distances sont en mètres, rangées ligne par ligne.
public struct DepthFrame: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var depths: [Float]
    /// Carte de confiance optionnelle, même taille que `depths` (0, 1 ou 2).
    public var confidence: [UInt8]?

    public init(width: Int, height: Int, depths: [Float], confidence: [UInt8]? = nil) {
        self.width = width
        self.height = height
        self.depths = depths
        self.confidence = confidence
    }

    public var isValid: Bool {
        width > 0 && height > 0 && depths.count == width * height
            && (confidence == nil || confidence?.count == width * height)
    }

    public func depth(x: Int, y: Int) -> Float {
        depths[y * width + x]
    }

    public func confidenceValue(x: Int, y: Int) -> UInt8? {
        guard let confidence else { return nil }
        return confidence[y * width + x]
    }

    /// Rotation 90° horaire : capteur paysage → affichage portrait.
    public func rotatedClockwise90() -> DepthFrame {
        let newWidth = height
        let newHeight = width
        var newDepths = [Float](repeating: .nan, count: newWidth * newHeight)
        var newConfidence: [UInt8]? = confidence == nil ? nil : [UInt8](repeating: 0, count: newWidth * newHeight)

        for y in 0..<height {
            for x in 0..<width {
                let nx = height - 1 - y
                let ny = x
                let src = y * width + x
                let dst = ny * newWidth + nx
                newDepths[dst] = depths[src]
                if let confidence {
                    newConfidence?[dst] = confidence[src]
                }
            }
        }

        return DepthFrame(width: newWidth, height: newHeight, depths: newDepths, confidence: newConfidence)
    }

    /// Rotation 90° antihoraire : capteur paysage → portrait tête en bas.
    public func rotatedCounterClockwise90() -> DepthFrame {
        let newWidth = height
        let newHeight = width
        var newDepths = [Float](repeating: .nan, count: newWidth * newHeight)
        var newConfidence: [UInt8]? = confidence == nil ? nil : [UInt8](repeating: 0, count: newWidth * newHeight)

        for y in 0..<height {
            for x in 0..<width {
                let nx = y
                let ny = width - 1 - x
                let src = y * width + x
                let dst = ny * newWidth + nx
                newDepths[dst] = depths[src]
                if let confidence {
                    newConfidence?[dst] = confidence[src]
                }
            }
        }

        return DepthFrame(width: newWidth, height: newHeight, depths: newDepths, confidence: newConfidence)
    }

    /// Rotation 180° : capteur paysage → paysage inversé.
    public func rotated180() -> DepthFrame {
        var newDepths = [Float](repeating: .nan, count: width * height)
        var newConfidence: [UInt8]? = confidence == nil ? nil : [UInt8](repeating: 0, count: width * height)

        for y in 0..<height {
            for x in 0..<width {
                let nx = width - 1 - x
                let ny = height - 1 - y
                let src = y * width + x
                let dst = ny * width + nx
                newDepths[dst] = depths[src]
                if let confidence {
                    newConfidence?[dst] = confidence[src]
                }
            }
        }

        return DepthFrame(width: width, height: height, depths: newDepths, confidence: newConfidence)
    }

    /// Construit une carte uniforme, utile pour les tests et la simulation.
    public static func filled(
        width: Int,
        height: Int,
        depth: Float,
        confidence: UInt8 = 2
    ) -> DepthFrame {
        DepthFrame(
            width: width,
            height: height,
            depths: [Float](repeating: depth, count: width * height),
            confidence: [UInt8](repeating: confidence, count: width * height)
        )
    }
}
