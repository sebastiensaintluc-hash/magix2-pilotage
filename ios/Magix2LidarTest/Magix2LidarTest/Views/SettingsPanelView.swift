#if canImport(Magix2Perception)
import Magix2Perception
#endif
import SwiftUI

struct SettingsPanelView: View {
    @Binding var settings: SafetySettings
    @Binding var profileKind: WheelchairKind
    @Binding var showCameraLabels: Bool
    @Binding var showGodLabels: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Fauteuil") {
                    Picker("Profil", selection: $profileKind) {
                        ForEach(WheelchairKind.allCases) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }
                    Text("Chaque profil a sa propre calibration. L’appli n’envoie aucune commande au fauteuil.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Étiquettes") {
                    Toggle("Sur la caméra", isOn: $showCameraLabels)
                    Toggle("Sur la vue de dessus", isOn: $showGodLabels)
                }

                Section("Seuils de sécurité") {
                    stepperMeters(
                        title: "STOP",
                        value: $settings.stopDistanceMeters,
                        range: 0.30...2.00
                    )
                    stepperMeters(
                        title: "Ralentir",
                        value: $settings.slowDistanceMeters,
                        range: 0.50...4.00
                    )
                    Text("Défaut : STOP 0,80 m · Ralentir 1,60 m.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Carte LiDAR") {
                    VStack(alignment: .leading) {
                        Text("Opacité  \(Int(settings.overlayOpacity * 100)) %")
                        Slider(value: $settings.overlayOpacity, in: 0.10...1.0)
                    }
                }

                Section("Retour") {
                    Toggle("Son et vibration", isOn: $settings.feedbackEnabled)
                }

                Section("Bande analysée") {
                    VStack(alignment: .leading) {
                        Text("Ignorer le haut  \(Int(settings.roiTopFraction * 100)) %")
                        Slider(value: roiTopBinding, in: 0.10...0.45)
                    }
                    VStack(alignment: .leading) {
                        Text("Couper le bas à  \(Int(settings.roiBottomFraction * 100)) %")
                        Slider(value: roiBottomBinding, in: 0.60...0.92)
                    }
                    Text("Le haut (ciel) et le bas très proche sont exclus pour limiter les faux positifs.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") {
                        settings = settings.sanitized()
                        dismiss()
                    }
                }
            }
            .onChange(of: settings.stopDistanceMeters) { _, _ in
                settings = settings.sanitized()
            }
            .onChange(of: settings.slowDistanceMeters) { _, _ in
                settings = settings.sanitized()
            }
        }
    }

    private var roiTopBinding: Binding<Double> {
        Binding(
            get: { Double(settings.roiTopFraction) },
            set: { settings.roiTopFraction = Float($0) }
        )
    }

    private var roiBottomBinding: Binding<Double> {
        Binding(
            get: { Double(settings.roiBottomFraction) },
            set: { settings.roiBottomFraction = Float($0) }
        )
    }

    private func stepperMeters(title: String, value: Binding<Float>, range: ClosedRange<Float>) -> some View {
        Stepper(value: value, in: range, step: Float(0.05)) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: "%.2f m", value.wrappedValue))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }
}
