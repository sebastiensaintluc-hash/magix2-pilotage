#if canImport(Magix2Perception)
import Magix2Perception
#endif
#if canImport(Magix2Safety)
import Magix2Safety
#endif
#if canImport(Magix2World)
import Magix2World
#endif
import SwiftUI
import UIKit

struct RootView: View {
    @StateObject private var controller = NavigationController()

    var body: some View {
        Group {
            switch controller.screen {
            case .home:
                HomeView(controller: controller)
            case .drive, .mapping:
                DriveView(controller: controller)
            case .maps:
                MapLibraryView(controller: controller)
            case .viewer:
                MapViewerScreen(controller: controller)
            case .calibration:
                CalibrationView(controller: controller)
            }
        }
        .onAppear {
            controller.start()
            controller.prepareViewerIfNeeded()
            controller.prepareDemoPathIfNeeded()
            if ProcessInfo.processInfo.arguments.contains("-Magix2Landscape") {
                requestLandscape()
            }
        }
        .onDisappear { controller.stop() }
        .persistentSystemOverlays(.hidden)
    }

    private func requestLandscape() {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeLeft)) { _ in }
    }
}

struct HomeView: View {
    @ObservedObject var controller: NavigationController

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            VStack(spacing: landscape ? 10 : 16) {
                Text("Magix2")
                    .font(.system(size: landscape ? 32 : 42, weight: .black, design: .rounded))
                Text("Aide à la conduite. Aucune commande n’est envoyée au fauteuil.")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.75)
                Text("Le joystick reste la seule commande. Le filtre STOP / RALENTIR / LIBRE garde la priorité.")
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                bigButton("Conduire", systemImage: "steeringwheel") { controller.openDrive() }
                bigButton("Mes cartes", systemImage: "map") { controller.openMaps() }
                bigButton("Cartographier", systemImage: "cube.transparent") { controller.startMapping() }
                bigButton("Calibrer le support", systemImage: "ruler") { controller.startCalibration() }
            }
            .padding(16)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background(Color.black.ignoresSafeArea())
        .foregroundStyle(.white)
    }
}

struct DriveView: View {
    @ObservedObject var controller: NavigationController
    @State private var showSettings = false
    @State private var showPlaces = false
    @State private var showSession = false

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            ZStack {
                background
                VStack(spacing: landscape ? 6 : 8) {
                    StatusBannerView(decision: controller.decision, compact: landscape)
                    if !landscape {
                        CorridorReadoutView(
                            analysis: controller.decision.analysis,
                            stopMeters: controller.settings.stopDistanceMeters,
                            slowMeters: controller.settings.slowDistanceMeters,
                            compact: true
                        )
                    }
                    statusLine
                    content(landscape: landscape)
                    if !controller.aroundMe.isEmpty {
                        Text(controller.aroundMe.map(\.label).joined(separator: " · "))
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .accessibilityLabel("Autour de moi : \(controller.aroundMe.map(\.label).joined(separator: ", "))")
                    }
                    if !controller.pathMessage.isEmpty {
                        Text(controller.pathMessage)
                            .font(.footnote.weight(.bold))
                            .lineLimit(2)
                            .minimumScaleFactor(0.75)
                    }
                    if !controller.saveError.isEmpty {
                        Text(controller.saveError)
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(.yellow)
                    }
                    controls(compact: landscape)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, landscape ? 4 : 8)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .background(Color.black.ignoresSafeArea())
        .sheet(isPresented: $showSettings) {
            SettingsPanelView(
                settings: settingsBinding,
                profileKind: profileBinding,
                showCameraLabels: $controller.showCameraLabels,
                showGodLabels: $controller.showGodLabels
            )
        }
        .sheet(isPresented: $showPlaces) {
            PlaceListView(controller: controller)
        }
        .sheet(isPresented: $showSession) {
            SessionSheet(controller: controller)
        }
        .onAppear { controller.prepareDemoPathIfNeeded() }
    }

    @ViewBuilder
    private var background: some View {
        if controller.viewMode == .god {
            Color.black
        } else {
            Color.black
        }
    }

    @ViewBuilder
    private func content(landscape: Bool) -> some View {
        let showCamera = controller.viewMode != .god
        // « Sans carte » masque aussi la vue de dessus, pas seulement la carte de profondeur.
        let showGod = controller.viewMode != .camera && controller.showOverlay
        let splitPortrait = controller.viewMode == .split && !landscape && showGod
        Group {
            if landscape {
                HStack(spacing: 8) {
                    cameraPane
                        .frame(maxWidth: showCamera ? .infinity : 0)
                        .opacity(showCamera ? 1 : 0)
                        .allowsHitTesting(showCamera)
                        .accessibilityHidden(!showCamera)
                    if showGod {
                        godPane
                    } else if controller.viewMode == .god {
                        Text("Carte masquée")
                            .font(.headline)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            } else {
                VStack(spacing: 8) {
                    // Garder ARSCNView dans la hiérarchie : le recréer au bouton Vue fait planter la session ARKit.
                    cameraPane
                        .frame(maxHeight: splitPortrait ? 180 : (showCamera ? .infinity : 0))
                        .opacity(showCamera ? 1 : 0)
                        .allowsHitTesting(showCamera)
                        .accessibilityHidden(!showCamera)
                    if showGod {
                        godPane
                    } else if controller.viewMode == .god {
                        Text("Carte masquée")
                            .font(.headline)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
    }

    private var cameraPane: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                if controller.isSimulation {
                    LinearGradient(colors: [Color(red: 0.08, green: 0.10, blue: 0.14), Color(red: 0.16, green: 0.18, blue: 0.22)], startPoint: .top, endPoint: .bottom)
                } else {
                    ARCameraView(
                        session: controller.session,
                        path: controller.plannedPath?.points ?? [],
                        floorY: controller.snapshot?.floorY ?? 0
                    )
                }
                if controller.showOverlay, let image = controller.overlayImage {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.none)
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .opacity(controller.settings.overlayOpacity)
                }
                if controller.showCameraLabels {
                    let imageSize = controller.overlayImage?.size ?? CGSize(width: 3, height: 4)
                    ForEach(controller.snapshot?.objects.filter { $0.missedFrames == 0 } ?? []) { object in
                        Text(object.label)
                            .font(.caption.bold())
                            .padding(6)
                            .background(.black.opacity(0.65))
                            .clipShape(Capsule())
                            .position(aspectFillPoint(
                                nx: CGFloat(object.box.midX),
                                ny: CGFloat(object.box.midY),
                                imageSize: imageSize,
                                viewSize: geo.size
                            ))
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var godPane: some View {
        GodViewCanvas(
            grid: controller.snapshot?.grid ?? OccupancyGrid(),
            wheelchair: controller.snapshot?.wheelchairPose ?? .yaw(0),
            profile: controller.profile,
            objects: controller.snapshot?.objects ?? [],
            places: controller.places,
            path: controller.plannedPath?.points ?? [],
            trajectory: controller.snapshot?.trajectory ?? [],
            showObjects: controller.showGodLabels,
            followHeading: true,
            onTapGround: { controller.plan(to: $0) }
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var statusLine: some View {
        HStack {
            Text(controller.statusMessage)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer()
            if controller.isSimulation {
                Text("SIMULATION")
                    .font(.caption.weight(.black))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.blue.opacity(0.85))
                    .clipShape(Capsule())
            }
            if !controller.relocStatus.isEmpty {
                Text(controller.relocStatus)
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .foregroundStyle(.white)
    }

    private func controls(compact: Bool) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                hudButton("Vue", "square.split.2x1", compact: compact) { controller.cycleViewMode() }
                hudButton("Destination", "flag", compact: compact) { showPlaces = true }
                hudButton("Effacer", "trash", compact: compact) { controller.clearView() }
                hudButton("Réglages", "slider.horizontal.3", compact: compact) { showSettings = true }
            }
            HStack(spacing: 8) {
                hudButton("Cartes", "map", compact: compact) { controller.openMaps() }
                hudButton(controller.isSimulation ? "LiDAR" : "Simulation", "cube", compact: compact) { controller.toggleSimulation() }
                    .disabled(!controller.lidarAvailable && controller.isSimulation)
                hudButton(controller.showOverlay ? "Carte" : "Sans carte", "eye", compact: compact) { controller.toggleOverlay() }
                hudButton("Session", "square.and.arrow.up", compact: compact) { showSession = true }
                hudButton("Accueil", "house", compact: compact) { controller.openHome() }
            }
            if controller.screen == .mapping {
                hudButton("Terminer la carte", "checkmark.circle", compact: compact) { controller.finishMapping() }
            }
        }
    }

    private var settingsBinding: Binding<SafetySettings> {
        Binding(get: { controller.settings }, set: { controller.updateSettings($0) })
    }

    private var profileBinding: Binding<WheelchairKind> {
        Binding(get: { controller.profile.kind }, set: { controller.selectProfile($0) })
    }
}

struct PlaceListView: View {
    @ObservedObject var controller: NavigationController
    @Environment(\.dismiss) private var dismiss
    @State private var customName = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(controller.places) { place in
                    HStack {
                        Button(place.name.capitalized) {
                            controller.plan(to: place.point)
                            dismiss()
                        }
                        .font(.title2.bold())
                        Spacer()
                        Button("Supprimer", role: .destructive) {
                            controller.removePlace(place)
                        }
                    }
                    .frame(minHeight: 60)
                }
                Section("Nommer ce lieu") {
                    ForEach(["cuisine", "salon", "bureau", "fenêtre", "porte"], id: \.self) { name in
                        Button("Ici c’est \(name)") {
                            controller.addPlace(named: name)
                        }
                        .frame(minHeight: 52)
                    }
                    TextField("Autre nom", text: $customName)
                        .textInputAutocapitalization(.never)
                    Button("Enregistrer ce nom") {
                        let name = customName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty else { return }
                        controller.addPlace(named: name)
                        customName = ""
                    }
                    .frame(minHeight: 52)
                }
            }
            .navigationTitle("Destination")
            .toolbar { Button("Fermer") { dismiss() } }
        }
    }
}

struct MapLibraryView: View {
    @ObservedObject var controller: NavigationController

    var body: some View {
        NavigationStack {
            List {
                if controller.maps.isEmpty {
                    Text("Aucune carte enregistrée.")
                }
                ForEach(controller.maps) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.name).font(.title3.bold())
                        Text("\(item.kind == .full3D ? "3D" : "2D") · \(item.profileName) · \(item.byteCount / 1024) ko")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        HStack {
                            Button("Ouvrir") { controller.openMap(item) }
                            Button("Active") { controller.setActiveMap(item) }
                            Button("Supprimer", role: .destructive) { controller.deleteMap(item) }
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                    }
                    .padding(.vertical, 6)
                }
            }
            .navigationTitle("Mes cartes")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Accueil") { controller.openHome() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Conduire") { controller.openDrive() }
                }
            }
        }
        .onAppear { controller.prepareViewerIfNeeded() }
    }
}

struct MapViewerScreen: View {
    @ObservedObject var controller: NavigationController
    @State private var measureA: GroundPoint?
    @State private var showLayers = false
    @State private var showGrid = true
    @State private var showTrajectory = true

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            VStack(spacing: 8) {
                Text(banner)
                    .font(.footnote.weight(.bold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                    .padding(8)
                    .frame(maxWidth: .infinity)
                    .background(Color.orange.opacity(0.9))
                if controller.viewer3D, let mesh = controller.openedMap?.mesh {
                    MapViewer3D(
                        mesh: mesh,
                        hideCeiling: controller.hideCeiling,
                        sliceHeight: controller.sliceHeight,
                        yaw: controller.viewerYaw,
                        pitch: controller.viewerPitch,
                        distance: controller.viewerDistance,
                        places: controller.openedMap?.places ?? [],
                        path: controller.openedMap?.paths?.first?.points ?? [],
                        floorY: mesh.minHeight
                    )
                } else if let map = controller.openedMap {
                    GodViewCanvas(
                        grid: map.grid,
                        wheelchair: .yaw(0, translation: SIMD3(map.trajectory.last?.x ?? 2, 0, map.trajectory.last?.z ?? 2)),
                        profile: map.profile,
                        objects: map.objects ?? [],
                        places: map.places ?? [],
                        path: map.paths?.first?.points ?? [],
                        trajectory: showTrajectory ? map.trajectory : [],
                        showObjects: true,
                        followHeading: false,
                        onTapGround: { point in
                            handleMeasure(point, map: map)
                        }
                    )
                    .opacity(showGrid ? 1 : 0.15)
                }
                if !controller.measureText.isEmpty {
                    Text(controller.measureText).font(.headline).minimumScaleFactor(0.75)
                }
                viewerButtons(compact: landscape)
            }
            .padding(8)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background(Color.black.ignoresSafeArea())
        .foregroundStyle(.white)
        .onDisappear { controller.voice.stop() }
    }

    private var banner: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        let date = controller.openedMap.map { formatter.string(from: $0.createdAt) } ?? "—"
        return "Carte enregistrée le \(date) — consultation"
    }

    private func handleMeasure(_ point: GroundPoint, map: MapDocument) {
        if let measureA {
            let distance = MapMeasure().distance(measureA, point)
            let text = String(format: "Distance %.2f m (indicative)", distance)
            controller.measureText = text
            controller.voice.speak(text)
            self.measureA = nil
        } else {
            measureA = point
            let passage = MapMeasure().passageWidth(grid: map.grid, center: point, axisRadians: 0, profile: map.profile)
            switch passage {
            case .uncertain:
                controller.measureText = "Point A posé. Largeur : mesure incertaine."
            case let .width(meters, fits, required):
                controller.measureText = String(format: "Point A. Passage %.2f m, requis %.2f m : %@.", meters, required, fits ? "assez large" : "trop étroit")
            }
        }
    }

    private func viewerButtons(compact: Bool) -> some View {
        VStack(spacing: 6) {
            HStack {
                hudButton("Zoom +", "plus.magnifyingglass", compact: compact) { controller.viewerDistance = max(2, controller.viewerDistance - 1) }
                hudButton("Zoom −", "minus.magnifyingglass", compact: compact) { controller.viewerDistance += 1 }
                hudButton("Gauche", "arrow.left", compact: compact) { controller.viewerYaw -= 0.2 }
                hudButton("Droite", "arrow.right", compact: compact) { controller.viewerYaw += 0.2 }
            }
            HStack {
                hudButton(controller.viewer3D ? "2D" : "3D", "cube", compact: compact) { controller.viewer3D.toggle() }
                hudButton(controller.hideCeiling ? "Plafond" : "Sans plafond", "square.split.1x2", compact: compact) { controller.hideCeiling.toggle() }
                hudButton("Plus bas", "arrow.down", compact: compact) { controller.sliceHeight = max(0.2, controller.sliceHeight - 0.1) }
                hudButton("Pleine hauteur", "arrow.up.to.line", compact: compact) {
                    if let mesh = controller.openedMap?.mesh {
                        controller.sliceHeight = max(0.2, mesh.maxHeight - mesh.minHeight)
                    }
                }
            }
            HStack {
                hudButton("Voix", "mic", compact: compact) { controller.voice.start() }
                hudButton("Recadrer", "arrow.up.left.and.arrow.down.right", compact: compact) {
                    controller.viewerDistance = 8
                    controller.viewerYaw = 0.6
                }
                hudButton("Conduire", "steeringwheel", compact: compact) { controller.openDrive() }
                hudButton("Retour", "chevron.backward", compact: compact) { controller.screen = .maps }
            }
        }
    }
}

struct SessionSheet: View {
    @ObservedObject var controller: NavigationController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text(controller.recording ? "Enregistrement en cours." : "Aucune commande n’est envoyée au fauteuil.")
                bigButton(controller.showOverlay ? "Masquer la carte" : "Afficher la carte", systemImage: "eye") {
                    controller.toggleOverlay()
                }
                bigButton(controller.recording ? "Arrêter l’enregistrement" : "Enregistrer la session", systemImage: "record.circle") {
                    controller.toggleRecording()
                }
                bigButton("Sauver la carte", systemImage: "square.and.arrow.down") {
                    controller.saveSnapshot(kind: controller.screen == .mapping ? .full3D : .snapshot2D)
                }
                if let url = controller.exportURL {
                    ShareLink(item: url) {
                        Label("Exporter l’enregistrement", systemImage: "square.and.arrow.up")
                            .font(.title2.bold())
                            .frame(maxWidth: .infinity, minHeight: 60)
                    }
                }
                Spacer()
            }
            .padding()
            .navigationTitle("Session")
            .toolbar { Button("Fermer") { dismiss() } }
        }
    }
}

struct CalibrationView: View {
    @ObservedObject var controller: NavigationController
    @State private var distance: Float = 1.5

    var body: some View {
        VStack(spacing: 16) {
            Text("Calibration du support")
                .font(.largeTitle.bold())
            Text(controller.statusMessage)
                .multilineTextAlignment(.center)
            Stepper(value: $distance, in: 0.5...4, step: 0.1) {
                Text(String(format: "Distance au mur : %.1f m", distance))
            }
            .frame(minHeight: 60)
            bigButton("Valider le mur", systemImage: "square.split.bottomrightquarter") {
                controller.captureCalibrationWall(measuredDistance: distance)
            }
            bigButton("Masque fauteuil", systemImage: "person.crop.rectangle") {
                controller.captureOcclusion()
            }
            bigButton("Retour", systemImage: "house") { controller.openHome() }
        }
        .padding()
        .foregroundStyle(.white)
        .background(Color.black.ignoresSafeArea())
    }
}

func bigButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Label(title, systemImage: systemImage)
            .font(.title2.bold())
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(Color.white.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

func aspectFillPoint(nx: CGFloat, ny: CGFloat, imageSize: CGSize, viewSize: CGSize) -> CGPoint {
    let imageAspect = max(imageSize.width, 1) / max(imageSize.height, 1)
    let viewAspect = max(viewSize.width, 1) / max(viewSize.height, 1)
    let drawn: CGSize
    if imageAspect > viewAspect {
        drawn = CGSize(width: viewSize.height * imageAspect, height: viewSize.height)
    } else {
        drawn = CGSize(width: viewSize.width, height: viewSize.width / imageAspect)
    }
    let origin = CGPoint(x: (viewSize.width - drawn.width) / 2, y: (viewSize.height - drawn.height) / 2)
    return CGPoint(x: origin.x + nx * drawn.width, y: origin.y + ny * drawn.height)
}

func hudButton(_ title: String, _ systemImage: String, compact: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        VStack(spacing: 4) {
            Image(systemName: systemImage)
            Text(title)
                .font(.caption.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: compact ? 52 : 60)
        .background(.black.opacity(0.62))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
