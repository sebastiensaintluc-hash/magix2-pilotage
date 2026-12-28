import SwiftUI

struct ContentView: View {
    @StateObject private var controller = LidarSessionController()
    @State private var showSettings = false

    var body: some View {
        ZStack {
            cameraLayer
            overlayLayer
            VStack(spacing: 12) {
                StatusBannerView(decision: controller.decision)
                CorridorReadoutView(
                    analysis: controller.decision.analysis,
                    stopMeters: controller.settings.stopDistanceMeters,
                    slowMeters: controller.settings.slowDistanceMeters
                )
                HStack {
                    Text(controller.statusMessage)
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.55))
                        .clipShape(Capsule())
                    Spacer()
                    if controller.isSimulation {
                        Text("SIMULATION")
                            .font(.caption.weight(.black))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.blue.opacity(0.85))
                            .clipShape(Capsule())
                    }
                }
                .foregroundStyle(.white)
                Spacer()
                controlBar
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 18)
        }
        .background(Color.black)
        .ignoresSafeArea(edges: .bottom)
        .onAppear { controller.start() }
        .onDisappear { controller.stop() }
        .sheet(isPresented: $showSettings) {
            SettingsPanelView(settings: settingsBinding)
        }
        .statusBarHidden(true)
    }

    @ViewBuilder
    private var cameraLayer: some View {
        if controller.isSimulation {
            simulationBackdrop
        } else {
            ARCameraView(session: controller.session)
                .ignoresSafeArea()
        }
    }

    private var simulationBackdrop: some View {
        LinearGradient(
            colors: [Color(red: 0.08, green: 0.10, blue: 0.14), Color(red: 0.16, green: 0.18, blue: 0.22)],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
        .overlay(alignment: .center) {
            if controller.overlayImage == nil {
                Text("Carte simulée")
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
    }

    @ViewBuilder
    private var overlayLayer: some View {
        if controller.showOverlay, let image = controller.overlayImage {
            Image(uiImage: image)
                .resizable()
                .interpolation(.none)
                .scaledToFill()
                .opacity(controller.settings.overlayOpacity)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }

    private var controlBar: some View {
        HStack(spacing: 10) {
            controlButton(
                title: controller.showOverlay ? "Masquer carte" : "Afficher carte",
                systemImage: controller.showOverlay ? "eye.slash" : "eye"
            ) {
                controller.toggleOverlay()
            }
            controlButton(
                title: controller.isSimulation ? "LiDAR réel" : "Simulation",
                systemImage: "cube.transparent"
            ) {
                controller.toggleSimulation()
            }
            .disabled(!controller.lidarAvailable && controller.isSimulation)
            controlButton(title: "Réglages", systemImage: "slider.horizontal.3") {
                showSettings = true
            }
        }
    }

    private func controlButton(title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.title2)
                Text(title)
                    .font(.caption.weight(.bold))
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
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

#Preview {
    ContentView()
}
