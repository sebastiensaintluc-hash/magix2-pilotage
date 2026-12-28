import SwiftUI

struct StatusBannerView: View {
    let decision: SafetyDecision

    var body: some View {
        VStack(spacing: 8) {
            Text(decision.state.rawValue)
                .font(.system(size: 56, weight: .black, design: .rounded))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text(decision.reason)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
            Text(String(format: "Vitesse autorisée  %.0f %%", decision.speedFactor * 100))
                .font(.title2.monospacedDigit().weight(.bold))
            if let clearest = decision.analysis.clearestCorridor {
                Text("Couloir le plus dégagé : \(clearest.rawValue)")
                    .font(.headline)
            }
        }
        .foregroundStyle(.white)
        .padding(.vertical, 18)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .background(bannerColor.gradient)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
        .accessibilityElement(children: .combine)
    }

    private var bannerColor: Color {
        switch decision.state {
        case .libre: return Color(red: 0.10, green: 0.62, blue: 0.28)
        case .ralentir: return Color(red: 0.90, green: 0.48, blue: 0.05)
        case .stop: return Color(red: 0.82, green: 0.12, blue: 0.12)
        }
    }
}

struct CorridorReadoutView: View {
    let analysis: ZoneAnalysis
    let stopMeters: Float
    let slowMeters: Float

    var body: some View {
        HStack(spacing: 10) {
            corridorChip(analysis.gauche)
            corridorChip(analysis.centre)
            corridorChip(analysis.droite)
        }
    }

    private func corridorChip(_ reading: CorridorReading) -> some View {
        VStack(spacing: 4) {
            Text(reading.corridor.rawValue.uppercased())
                .font(.caption.weight(.bold))
            Text(distanceLabel(reading))
                .font(.system(size: 28, weight: .heavy, design: .rounded).monospacedDigit())
                .minimumScaleFactor(0.6)
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(chipColor(reading).opacity(0.92))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func distanceLabel(_ reading: CorridorReading) -> String {
        if let cm = reading.distanceCentimeters {
            return "\(cm) cm"
        }
        return "— cm"
    }

    private func chipColor(_ reading: CorridorReading) -> Color {
        guard let meters = reading.distanceMeters else {
            return Color.gray
        }
        if meters <= stopMeters { return Color(red: 0.82, green: 0.12, blue: 0.12) }
        if meters < slowMeters { return Color(red: 0.90, green: 0.48, blue: 0.05) }
        return Color(red: 0.10, green: 0.62, blue: 0.28)
    }
}
