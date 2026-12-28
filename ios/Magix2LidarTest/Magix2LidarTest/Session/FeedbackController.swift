import AudioToolbox
import Foundation
import UIKit

final class FeedbackController {
    private var lastState: SafetyState?
    private var lastStopPulse: Date = .distantPast

    func handle(decision: SafetyDecision, enabled: Bool) {
        guard enabled else {
            lastState = decision.state
            return
        }

        if lastState != decision.state {
            switch decision.state {
            case .stop:
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                AudioServicesPlaySystemSound(1521)
            case .ralentir:
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                AudioServicesPlaySystemSound(1519)
            case .libre:
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            lastState = decision.state
        }

        if decision.state == .stop, Date().timeIntervalSince(lastStopPulse) > 1.4 {
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            lastStopPulse = Date()
        }
    }
}
