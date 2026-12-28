import Foundation

/// Découpe une carte de profondeur en trois couloirs et en extrait une distance robuste.
public struct DepthZoneAnalyzer: Sendable {
    public var settings: SafetySettings

    public init(settings: SafetySettings = .default) {
        self.settings = settings.sanitized()
    }

    public func analyze(_ frame: DepthFrame) -> ZoneAnalysis {
        let settings = settings.sanitized()
        guard frame.isValid else { return .empty }

        let yStart = clamp(Int((Float(frame.height) * settings.roiTopFraction).rounded(.down)), min: 0, max: frame.height)
        let yEnd = clamp(Int((Float(frame.height) * settings.roiBottomFraction).rounded(.up)), min: 0, max: frame.height)
        guard yEnd > yStart else { return .empty }

        let third = max(frame.width / 3, 1)
        let gauche = readCorridor(
            frame,
            corridor: .gauche,
            xStart: 0,
            xEnd: third,
            yStart: yStart,
            yEnd: yEnd,
            settings: settings
        )
        let centre = readCorridor(
            frame,
            corridor: .centre,
            xStart: third,
            xEnd: min(third * 2, frame.width),
            yStart: yStart,
            yEnd: yEnd,
            settings: settings
        )
        let droite = readCorridor(
            frame,
            corridor: .droite,
            xStart: min(third * 2, frame.width),
            xEnd: frame.width,
            yStart: yStart,
            yEnd: yEnd,
            settings: settings
        )

        let valid = [gauche, centre, droite].compactMap { reading -> (Corridor, Float)? in
            guard let distance = reading.distanceMeters else { return nil }
            return (reading.corridor, distance)
        }

        let nearest = valid.min(by: { $0.1 < $1.1 })
        let clearest = valid.max(by: { $0.1 < $1.1 })

        return ZoneAnalysis(
            gauche: gauche,
            centre: centre,
            droite: droite,
            nearestMeters: nearest?.1,
            nearestCorridor: nearest?.0,
            clearestCorridor: clearest?.0
        )
    }

    private func readCorridor(
        _ frame: DepthFrame,
        corridor: Corridor,
        xStart: Int,
        xEnd: Int,
        yStart: Int,
        yEnd: Int,
        settings: SafetySettings
    ) -> CorridorReading {
        var samples: [Float] = []
        samples.reserveCapacity(max((xEnd - xStart) * (yEnd - yStart) / 2, 8))

        for y in yStart..<yEnd {
            for x in xStart..<xEnd {
                let depth = frame.depth(x: x, y: y)
                guard depth.isFinite, depth > 0.05, depth < 8.0 else { continue }
                if let confidence = frame.confidenceValue(x: x, y: y), confidence < settings.minConfidence {
                    continue
                }
                samples.append(depth)
            }
        }

        guard samples.count >= settings.minValidSamples else {
            return CorridorReading(corridor: corridor, distanceMeters: nil, validSampleCount: samples.count)
        }

        let distance = percentile(samples, p: settings.percentile)
        return CorridorReading(corridor: corridor, distanceMeters: distance, validSampleCount: samples.count)
    }

    /// Percentile bas : un pixel bruité isolé ne tire pas la distance vers le bas.
    public func percentile(_ values: [Float], p: Float) -> Float {
        precondition(!values.isEmpty)
        let sorted = values.sorted()
        let clamped = min(max(p, 0), 1)
        let index = Int((Float(sorted.count - 1) * clamped).rounded(.down))
        return sorted[clamp(index, min: 0, max: sorted.count - 1)]
    }

    private func clamp(_ value: Int, min minValue: Int, max maxValue: Int) -> Int {
        Swift.min(Swift.max(value, minValue), maxValue)
    }
}
