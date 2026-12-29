import SwiftUI

struct ContentView: View {
    @StateObject private var controller = LidarSessionController()
    @State private var showSettings = false

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            hud(isLandscape: isLandscape)
                .padding(.horizontal, 12)
                .padding(.top, isLandscape ? 6 : 8)
                .padding(.bottom, isLandscape ? 6 : 8)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                .onAppear { controller.refreshInterfaceOrientation() }
                .onChange(of: geo.size) { _, _ in
                    controller.refreshInterfaceOrientation()
                }
        }
        .background {
            screenLockedBackground
        }
        .background(Color.black.ignoresSafeArea())
        .onAppear { controller.start() }
        .onDisappear { controller.stop() }
        .sheet(isPresented: $showSettings) {
            SettingsPanelView(
                settings: settingsBinding,
                profileKind: .constant(.magixII),
                showCameraLabels: .constant(true),
                showGodLabels: .constant(true)
            )
        }
        .persistentSystemOverlays(.hidden)
    }

    /// Caméra + carte LiDAR ancrées à la taille de l’écran : le fond ne peut
    /// plus proposer une largeur supérieure et élargir le HUD.
    private var screenLockedBackground: some View {
        GeometryReader { geo in
            ZStack {
                cameraLayer
                overlayLayer
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func hud(isLandscape: Bool) -> some View {
        VStack(spacing: isLandscape ? 8 : 12) {
            StatusBannerView(decision: controller.decision, compact: isLandscape)
            CorridorReadoutView(
                analysis: controller.decision.analysis,
                stopMeters: controller.settings.stopDistanceMeters,
                slowMeters: controller.settings.slowDistanceMeters,
                compact: isLandscape
            )
            statusRow
            Spacer(minLength: 0)
            controlBar(compact: isLandscape)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var statusRow: some View {
        HStack(spacing: 8) {
            Text(controller.statusMessage)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.black.opacity(0.55))
                .clipShape(Capsule())
            Spacer(minLength: 8)
            if controller.isSimulation {
                Text("SIMULATION")
                    .font(.caption.weight(.black))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.blue.opacity(0.85))
                    .clipShape(Capsule())
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var cameraLayer: some View {
        if controller.isSimulation {
            simulationBackdrop
        } else {
            ARCameraView(session: controller.session)
        }
    }

    private var simulationBackdrop: some View {
        LinearGradient(
            colors: [Color(red: 0.08, green: 0.10, blue: 0.14), Color(red: 0.16, green: 0.18, blue: 0.22)],
            startPoint: .top,
            endPoint: .bottom
        )
        .overlay(alignment: .center) {
            if controller.overlayImage == nil {
                Text("Carte simulée")
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
    }

    @ViewBuilder
    private var overlayLayer: some View {
        if controller.showOverlay, let image = controller.overlayImage {
            Color.clear
                .overlay {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.none)
                        .scaledToFill()
                }
                .clipped()
                .opacity(controller.settings.overlayOpacity)
                .allowsHitTesting(false)
        }
    }

    private func controlBar(compact: Bool) -> some View {
        HStack(spacing: 10) {
            controlButton(
                title: controller.showOverlay ? "Masquer carte" : "Afficher carte",
                systemImage: controller.showOverlay ? "eye.slash" : "eye",
                compact: compact
            ) {
                controller.toggleOverlay()
            }
            controlButton(
                title: controller.isSimulation ? "LiDAR réel" : "Simulation",
                systemImage: "cube.transparent",
                compact: compact
            ) {
                controller.toggleSimulation()
            }
            .disabled(!controller.lidarAvailable && controller.isSimulation)
            controlButton(title: "Réglages", systemImage: "slider.horizontal.3", compact: compact) {
                showSettings = true
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func controlButton(title: String, systemImage: String, compact: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: compact ? 4 : 6) {
                Image(systemName: systemImage)
                    .font(compact ? .title3 : .title2)
                Text(title)
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, compact ? 8 : 12)
            .background(.black.opacity(0.62))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var settingsBinding: Binding<SafetySettings> {
        Binding(
            get: { controller.settings },
            set: { controller.updateSettings($0) }
        )
    }
}

#Preview("Portrait") {
    ContentView()
}

#Preview("Paysage", traits: .landscapeLeft) {
    ContentView()
}
