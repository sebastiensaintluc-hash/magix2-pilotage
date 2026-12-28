import Foundation

/// État du filtre de sécurité, destiné à un bandeau très lisible.
public enum SafetyState: String, Equatable, Sendable, CaseIterable {
    case libre = "LIBRE"
    case ralentir = "RALENTIR"
    case stop = "STOP"
}

/// Couloir d’analyse devant le fauteuil, dans le repère portrait de l’écran.
public enum Corridor: String, Equatable, Sendable, CaseIterable {
    case gauche = "Gauche"
    case centre = "Centre"
    case droite = "Droite"
}

/// Réglages du filtre et de l’analyse de profondeur.
public struct SafetySettings: Equatable, Sendable {
    /// Distance en dessous de laquelle l’état passe à STOP (mètres).
    public var stopDistanceMeters: Float
    /// Distance en dessous de laquelle l’état passe à RALENTIR (mètres).
    public var slowDistanceMeters: Float
    /// Marge anti-clignotement pour quitter STOP ou RALENTIR (mètres).
    public var hysteresisMeters: Float
    /// Opacité de la carte LiDAR superposée (0...1).
    public var overlayOpacity: Double
    /// Retour sonore et haptique lors des changements d’état.
    public var feedbackEnabled: Bool
    /// Fraction haute ignorée (ciel / plafond).
    public var roiTopFraction: Float
    /// Fraction basse à partir de laquelle on ignore le très proche (sol / genoux).
    public var roiBottomFraction: Float
    /// Percentile bas utilisé comme distance robuste (0.05 = P5, 0.10 = P10).
    public var percentile: Float
    /// Confiance ARKit minimale : 0 = faible, 1 = moyenne, 2 = haute.
    public var minConfidence: UInt8
    /// Nombre minimal d’échantillons valides dans un couloir.
    public var minValidSamples: Int

    public static let `default` = SafetySettings(
        stopDistanceMeters: 0.80,
        slowDistanceMeters: 1.60,
        hysteresisMeters: 0.08,
        overlayOpacity: 0.55,
        feedbackEnabled: true,
        roiTopFraction: 0.28,
        roiBottomFraction: 0.78,
        percentile: 0.10,
        minConfidence: 1,
        minValidSamples: 24
    )

    public init(
        stopDistanceMeters: Float,
        slowDistanceMeters: Float,
        hysteresisMeters: Float,
        overlayOpacity: Double,
        feedbackEnabled: Bool,
        roiTopFraction: Float,
        roiBottomFraction: Float,
        percentile: Float,
        minConfidence: UInt8,
        minValidSamples: Int
    ) {
        self.stopDistanceMeters = stopDistanceMeters
        self.slowDistanceMeters = slowDistanceMeters
        self.hysteresisMeters = hysteresisMeters
        self.overlayOpacity = overlayOpacity
        self.feedbackEnabled = feedbackEnabled
        self.roiTopFraction = roiTopFraction
        self.roiBottomFraction = roiBottomFraction
        self.percentile = percentile
        self.minConfidence = minConfidence
        self.minValidSamples = minValidSamples
    }

    /// Garantit des seuils cohérents (STOP < Ralentir, fractions dans ]0, 1[).
    public func sanitized() -> SafetySettings {
        var copy = self
        copy.stopDistanceMeters = min(max(stopDistanceMeters, 0.20), 3.00)
        copy.slowDistanceMeters = min(max(slowDistanceMeters, copy.stopDistanceMeters + 0.10), 6.00)
        copy.hysteresisMeters = min(max(hysteresisMeters, 0.02), 0.30)
        copy.overlayOpacity = min(max(overlayOpacity, 0.05), 1.0)
        copy.roiTopFraction = min(max(roiTopFraction, 0.05), 0.50)
        copy.roiBottomFraction = min(max(roiBottomFraction, copy.roiTopFraction + 0.20), 0.95)
        copy.percentile = min(max(percentile, 0.01), 0.25)
        copy.minValidSamples = max(minValidSamples, 4)
        return copy
    }
}

/// Lecture robuste d’un couloir.
public struct CorridorReading: Equatable, Sendable {
    public var corridor: Corridor
    /// Distance minimale robuste en mètres, ou `nil` si trop peu d’échantillons.
    public var distanceMeters: Float?
    public var validSampleCount: Int

    public var distanceCentimeters: Int? {
        guard let distanceMeters else { return nil }
        return Int((distanceMeters * 100).rounded())
    }

    public init(corridor: Corridor, distanceMeters: Float?, validSampleCount: Int) {
        self.corridor = corridor
        self.distanceMeters = distanceMeters
        self.validSampleCount = validSampleCount
    }
}

/// Résultat de l’analyse des trois couloirs.
public struct ZoneAnalysis: Equatable, Sendable {
    public var gauche: CorridorReading
    public var centre: CorridorReading
    public var droite: CorridorReading
    /// Plus petite distance robuste parmi les couloirs valides.
    public var nearestMeters: Float?
    public var nearestCorridor: Corridor?
    /// Couloir dont la distance robuste est la plus grande.
    public var clearestCorridor: Corridor?

    public var readings: [CorridorReading] { [gauche, centre, droite] }

    public init(
        gauche: CorridorReading,
        centre: CorridorReading,
        droite: CorridorReading,
        nearestMeters: Float?,
        nearestCorridor: Corridor?,
        clearestCorridor: Corridor?
    ) {
        self.gauche = gauche
        self.centre = centre
        self.droite = droite
        self.nearestMeters = nearestMeters
        self.nearestCorridor = nearestCorridor
        self.clearestCorridor = clearestCorridor
    }

    public static let empty = ZoneAnalysis(
        gauche: CorridorReading(corridor: .gauche, distanceMeters: nil, validSampleCount: 0),
        centre: CorridorReading(corridor: .centre, distanceMeters: nil, validSampleCount: 0),
        droite: CorridorReading(corridor: .droite, distanceMeters: nil, validSampleCount: 0),
        nearestMeters: nil,
        nearestCorridor: nil,
        clearestCorridor: nil
    )
}

/// Décision du filtre de sécurité, réutilisable en Phase 2.
public struct SafetyDecision: Equatable, Sendable {
    public var state: SafetyState
    /// Facteur de vitesse autorisé, de 0.0 (STOP) à 1.0 (LIBRE).
    public var speedFactor: Float
    public var analysis: ZoneAnalysis
    public var reason: String

    public init(state: SafetyState, speedFactor: Float, analysis: ZoneAnalysis, reason: String) {
        self.state = state
        self.speedFactor = speedFactor
        self.analysis = analysis
        self.reason = reason
    }

    public static let initial = SafetyDecision(
        state: .stop,
        speedFactor: 0,
        analysis: .empty,
        reason: "En attente d’une carte de distance."
    )
}
