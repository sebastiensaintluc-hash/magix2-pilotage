import Foundation

/// Filtre de sécurité découplé : LIBRE / RALENTIR / STOP + rampe de vitesse + hystérésis.
/// Aucune dépendance UI ni ARKit : réutilisable en Phase 2.
public final class SafetyFilter: @unchecked Sendable {
    public private(set) var lastDecision: SafetyDecision
    private var lastState: SafetyState

    public init() {
        self.lastState = .stop
        self.lastDecision = .initial
    }

    public func reset() {
        lastState = .stop
        lastDecision = .initial
    }

    @discardableResult
    public func evaluate(analysis: ZoneAnalysis, settings: SafetySettings) -> SafetyDecision {
        let settings = settings.sanitized()

        // Le couloir central sans mesure fiable est traité comme un STOP.
        if analysis.centre.distanceMeters == nil {
            lastState = .stop
            lastDecision = SafetyDecision(
                state: .stop,
                speedFactor: 0,
                analysis: analysis,
                reason: "Couloir centre sans distance fiable."
            )
            return lastDecision
        }

        guard let nearest = analysis.nearestMeters else {
            lastState = .stop
            lastDecision = SafetyDecision(
                state: .stop,
                speedFactor: 0,
                analysis: analysis,
                reason: "Aucune distance fiable."
            )
            return lastDecision
        }

        let nextState = transition(from: lastState, distance: nearest, settings: settings)
        lastState = nextState

        let factor = speedFactor(distance: nearest, settings: settings, state: nextState)
        let nearestCm = Int((nearest * 100).rounded())
        let corridorName = analysis.nearestCorridor?.rawValue ?? "inconnu"
        let reason: String
        switch nextState {
        case .stop:
            reason = "Obstacle à \(nearestCm) cm (\(corridorName))."
        case .ralentir:
            reason = "Ralentir : \(nearestCm) cm (\(corridorName))."
        case .libre:
            reason = "Voie libre, plus proche à \(nearestCm) cm (\(corridorName))."
        }

        lastDecision = SafetyDecision(
            state: nextState,
            speedFactor: factor,
            analysis: analysis,
            reason: reason
        )
        return lastDecision
    }

    /// Rampe linéaire entre STOP et Ralentir, saturée à 0 et 1.
    public func speedFactor(distance: Float, settings: SafetySettings, state: SafetyState) -> Float {
        let settings = settings.sanitized()
        switch state {
        case .stop:
            return 0
        case .libre:
            return 1
        case .ralentir:
            let span = max(settings.slowDistanceMeters - settings.stopDistanceMeters, 0.01)
            let raw = (distance - settings.stopDistanceMeters) / span
            return min(max(raw, 0), 1)
        }
    }

    private func transition(from current: SafetyState, distance: Float, settings: SafetySettings) -> SafetyState {
        let stop = settings.stopDistanceMeters
        let slow = settings.slowDistanceMeters
        let h = settings.hysteresisMeters

        switch current {
        case .stop:
            if distance > stop + h {
                return distance >= slow ? .libre : .ralentir
            }
            return .stop
        case .ralentir:
            if distance <= stop {
                return .stop
            }
            if distance >= slow + h {
                return .libre
            }
            return .ralentir
        case .libre:
            if distance <= stop {
                return .stop
            }
            if distance < slow {
                return .ralentir
            }
            return .libre
        }
    }
}
