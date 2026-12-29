import ARKit
import Combine
import CoreVideo
import Foundation
#if canImport(Magix2Perception)
import Magix2Perception
#endif
#if canImport(Magix2Planning)
import Magix2Planning
#endif
#if canImport(Magix2Recording)
import Magix2Recording
#endif
#if canImport(Magix2Safety)
import Magix2Safety
#endif
#if canImport(Magix2World)
import Magix2World
#endif
import UIKit

enum DriveViewMode: String, CaseIterable {
    case camera
    case god
    case split
}

enum AppScreen: Equatable {
    case home
    case drive
    case maps
    case viewer
    case calibration
    case mapping
}

@MainActor
final class NavigationController: NSObject, ObservableObject {
    @Published var settings: SafetySettings
    @Published var decision: SafetyDecision = .initial
    @Published var overlayImage: UIImage?
    @Published var showOverlay = true
    @Published var isSimulation = false
    @Published var statusMessage = "Démarrage…"
    @Published var lidarAvailable = false
    @Published var screen: AppScreen = .home
    @Published var viewMode: DriveViewMode = .split
    @Published var profile: WheelchairProfile
    @Published var snapshot: PerceptionSnapshot?
    @Published var places: [NamedPlace] = []
    @Published var plannedPath: PlannedPath?
    @Published var pathMessage = ""
    @Published var maps: [MapLibraryItem] = []
    @Published var openedMap: MapDocument?
    @Published var showCameraLabels = true
    @Published var showGodLabels = true
    @Published var mappingActive = false
    @Published var relocStatus = ""
    @Published var aroundMe: [TrackedObject] = []
    @Published var recording = false
    @Published var viewer3D = false
    @Published var hideCeiling = true
    @Published var sliceHeight: Float = 3
    @Published var viewerYaw: Float = 0.6
    @Published var viewerPitch: Float = 0.7
    @Published var viewerDistance: Float = 8
    @Published var measureText = ""
    @Published var allowUnexplored = false

    let session = ARSession()
    let voice = VoiceCommandController()
    nonisolated(unsafe) let detector = ObjectDetectionService()

    private let analyzer = DepthZoneAnalyzer()
    private let filter = SafetyFilter()
    private let apartment = ApartmentSimulator()
    private var pipeline: PerceptionPipeline
    private let library = MapLibrary.applicationSupportLibrary()
    private let recorder: SessionRecorder
    nonisolated(unsafe) private let worker: PerceptionWorker
    private var planner: PathPlanner
    private let inflationCache = InflationCache()
    private var lifecycle = MapLifecycle()
    private let workQueue = DispatchQueue(label: "fr.magix2.lidartest.work")
    nonisolated(unsafe) private let workLock = NSLock()
    nonisolated(unsafe) private var workBusy = false
    private var lastDepthAt = Date.distantPast
    private var watchdog: Timer?
    private var interfaceOrientation: UIInterfaceOrientation = .portrait
    private let feedback = FeedbackController()
    private var analyzerSettings = SafetySettings.default
    private var simulationTimer: Timer?
    private var simulationStart = Date()
    private var lastProcess = Date.distantPast
    private var lastDetect = Date.distantPast
    private var lastMesh = Date.distantPast
    private var lastReplan = Date.distantPast
    private var lastDetections: [RawDetection] = []
    private var latestMesh: ClassifiedMesh?
    private var calibrationStart: RigidPose?
    private var activeMapID: UUID?
    private var relocStarted: Date?
    private var relocResolved = false
    private var sessionClock = Date()
    private var demoMapSaved = false
    private var detectionBusy = false
    @Published var exportURL: URL?
    @Published var saveError = ""

    override init() {
        let loadedProfile = Self.loadProfile()
        self.settings = Self.loadSettings()
        self.profile = loadedProfile
        self.pipeline = PerceptionPipeline(profile: loadedProfile)
        self.planner = PathPlanner(profile: loadedProfile)
        let recorder = SessionRecorder()
        self.recorder = recorder
        self.worker = PerceptionWorker(profile: loadedProfile, recorder: recorder)
        super.init()
        session.delegate = self
        session.delegateQueue = DispatchQueue(label: "fr.magix2.lidartest.session")
        analyzerSettings = settings
        voice.onCommand = { [weak self] command in
            self?.handle(command)
        }
        if let raw = UserDefaults.standard.string(forKey: "activeMapID") {
            activeMapID = UUID(uuidString: raw)
        }
        refreshMaps()
        applyLaunchScreen()
        startWatchdog()
    }

    func start() {
        refreshInterfaceOrientation()
        persistSettings()
        if screen == .drive || screen == .mapping || screen == .calibration {
            startSensors()
        }
    }

    func stop() {
        simulationTimer?.invalidate()
        simulationTimer = nil
        session.pause()
        voice.stop()
        recorder.stop()
        recording = false
    }

    func openDrive() {
        screen = .drive
        let hasWorldMap = activeMapHasWorldMap()
        lifecycle.startDrive(activeMapHasWorldMap: hasWorldMap)
        resetSessionGeometry()
        startSensors()
        if hasWorldMap {
            relocStarted = Date()
            relocStatus = "Recherche de ma position…"
        } else {
            relocStarted = nil
            relocStatus = activeMapID == nil ? "" : "Carte sans localisation : nouvelle session."
        }
    }

    func openMaps() {
        stopSensorsKeepingState()
        lifecycle.leaveSession()
        refreshMaps()
        screen = .maps
        voice.stop()
    }

    func openHome() {
        stopSensorsKeepingState()
        screen = .home
        voice.stop()
    }

    func toggleSimulation() {
        isSimulation.toggle()
        filter.reset()
        startSensors()
    }

    func toggleOverlay() { showOverlay.toggle() }

    func cycleViewMode() {
        switch viewMode {
        case .camera: viewMode = .god
        case .god: viewMode = .split
        case .split: viewMode = .camera
        }
    }

    func clearView() {
        pipeline.resetGrid()
        plannedPath = nil
        pathMessage = ""
        snapshot = pipeline.process(
            frame: .filled(width: 8, height: 8, depth: 2),
            cameraPose: .yaw(0),
            wheelchairPose: .yaw(0),
            intrinsics: .lidarDefault(width: 8, height: 8),
            tracking: .normal,
            detections: [],
            mesh: nil,
            time: 0
        )
        pipeline.resetGrid()
    }

    func saveSnapshot(kind: MapKind = .snapshot2D) {
        guard let snapshot else {
            saveError = "Aucune donnée à enregistrer."
            statusMessage = saveError
            return
        }
        if kind == .full3D, !isSimulation {
            saveFullMap()
            return
        }
        var document = MapDocument(
            name: kind == .full3D ? "Carte appartement" : "Instantané \(formattedNow())",
            kind: kind,
            profile: profile,
            grid: snapshot.grid,
            trajectory: snapshot.trajectory,
            classes2D: snapshot.classes2D,
            objects: snapshot.objects,
            mesh: kind == .full3D ? snapshot.mesh : snapshot.mesh,
            places: places,
            paths: plannedPath.map { [SavedPath(name: "chemin", points: $0.points)] }
        )
        if kind == .full3D {
            document.kind = .full3D
        }
        do {
            _ = try library.save(document)
            saveError = ""
            refreshMaps()
            statusMessage = "Carte enregistrée."
            voice.speak("Carte enregistrée")
        } catch {
            saveError = "Enregistrement de la carte impossible."
            statusMessage = saveError
        }
    }

    func saveFullMap(completion: ((UUID?) -> Void)? = nil) {
        guard let snapshot else {
            saveError = "Aucune donnée à enregistrer."
            statusMessage = saveError
            completion?(nil)
            return
        }
        session.getCurrentWorldMap { [weak self] worldMap, error in
            Task { @MainActor in
                guard let self else { return }
                var data: Data?
                if let worldMap {
                    data = try? NSKeyedArchiver.archivedData(withRootObject: worldMap, requiringSecureCoding: true)
                } else if let error {
                    self.statusMessage = "Carte de localisation incomplète : \(error.localizedDescription)"
                }
                let id = self.persistMap(snapshot: snapshot, worldMapData: data, kind: .full3D)
                completion?(id)
            }
        }
    }

    @discardableResult
    private func persistMap(snapshot: PerceptionSnapshot, worldMapData: Data?, kind: MapKind) -> UUID? {
        let document = MapDocument(
            name: kind == .full3D ? "Carte \(formattedNow())" : "Instantané \(formattedNow())",
            kind: kind,
            profile: profile,
            grid: snapshot.grid,
            trajectory: snapshot.trajectory,
            classes2D: snapshot.classes2D,
            objects: snapshot.objects,
            mesh: snapshot.mesh,
            places: places,
            paths: plannedPath.map { [SavedPath(name: "chemin", points: $0.points)] },
            worldMapData: worldMapData
        )
        do {
            _ = try library.save(document)
            saveError = ""
            refreshMaps()
            statusMessage = worldMapData == nil && !isSimulation
                ? "Carte enregistrée sans relocalisation ARKit."
                : "Carte enregistrée."
            return document.id
        } catch {
            saveError = "Enregistrement de la carte impossible."
            statusMessage = saveError
            return nil
        }
    }

    private func activate(_ id: UUID) {
        activeMapID = id
        UserDefaults.standard.set(id.uuidString, forKey: "activeMapID")
    }

    private func activeMapHasWorldMap() -> Bool {
        guard let activeMapID, let document = try? library.load(id: activeMapID) else { return false }
        return document.worldMapData != nil
    }

    private func resetSessionGeometry() {
        pipeline.resetGrid()
        pipeline.mesh = ClassifiedMesh()
        worker.resetGrid()
        snapshot = nil
        plannedPath = nil
        inflationCache.invalidate()
        latestMesh = nil
    }

    private func startWatchdog() {
        watchdog?.invalidate()
        watchdog = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkSafetyFreshness() }
        }
    }

    private func checkSafetyFreshness() {
        guard screen == .drive || screen == .mapping || screen == .calibration else { return }
        if isSimulation { return }
        if Date().timeIntervalSince(lastDepthAt) > 0.5 {
            decision = SafetyDecision(
                state: .stop,
                speedFactor: 0,
                analysis: decision.analysis,
                reason: "Plus d’image de profondeur. STOP."
            )
        }
    }

    func selectProfile(_ kind: WheelchairKind) {
        profile = WheelchairProfile.profile(for: kind)
        profile.calibration = Self.loadCalibration(for: kind) ?? profile.calibration
        pipeline.profile = profile
        planner.profile = profile
        persistProfile()
    }

    func updateSettings(_ newValue: SafetySettings) {
        settings = newValue.sanitized()
        analyzerSettings = settings
        persistSettings()
    }

    func refreshInterfaceOrientation() {
        let orientation = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })?
            .interfaceOrientation
            ?? .portrait
        if orientation != .unknown { interfaceOrientation = orientation }
    }

    func plan(to point: GroundPoint, announce: Bool = true) {
        guard let snapshot else { return }
        planner.allowUnexploredVisible = allowUnexplored
        let start = GroundPoint(snapshot.wheelchairPose.translation)
        let inflated = inflationCache.inflated(grid: snapshot.grid, planner: planner)
        switch planner.plan(grid: snapshot.grid, start: start, goal: point, inflated: inflated) {
        case .path(let path), .unexplored(let path):
            plannedPath = path
            pathMessage = String(format: "Chemin proposé, %.1f m. Le joystick reste la commande.", path.lengthMeters)
            if announce { voice.speak(pathMessage) }
        case .noPassage:
            plannedPath = nil
            pathMessage = "Pas de passage"
            if announce { voice.speak("Pas de passage") }
        case .unknownDestination:
            plannedPath = nil
            pathMessage = "Destination inconnue ou non cartographiée"
            if announce { voice.speak(pathMessage) }
        }
    }

    func plan(toPlace name: String) {
        guard let place = VoiceCommandParser().matchPlace(name, in: places) else {
            pathMessage = "Lieu inconnu"
            voice.speak("Lieu inconnu")
            return
        }
        plan(to: place.point)
    }

    func addPlace(named name: String) {
        guard let snapshot else { return }
        let place = NamedPlace(name: name, point: GroundPoint(snapshot.wheelchairPose.translation))
        places.removeAll { $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        places.append(place)
        voice.speak("Lieu \(name) enregistré")
    }

    func removePlace(_ place: NamedPlace) {
        places.removeAll { $0.id == place.id }
    }

    func openMap(_ item: MapLibraryItem) {
        do {
            openedMap = try library.load(id: item.id)
            if let mesh = openedMap?.mesh {
                sliceHeight = max(0.2, mesh.maxHeight - mesh.minHeight)
            } else {
                sliceHeight = 3
            }
            viewer3D = false
            screen = .viewer
        } catch MapLibraryError.unsupportedVersion {
            statusMessage = "Carte trop récente pour cette version."
        } catch {
            statusMessage = "Fichier de carte illisible."
        }
    }

    func deleteMap(_ item: MapLibraryItem) {
        try? library.delete(id: item.id)
        if activeMapID == item.id { activeMapID = nil }
        refreshMaps()
    }

    func renameMap(_ item: MapLibraryItem, to name: String) {
        try? library.rename(id: item.id, to: name)
        refreshMaps()
    }

    func setActiveMap(_ item: MapLibraryItem) {
        activeMapID = item.id
        UserDefaults.standard.set(item.id.uuidString, forKey: "activeMapID")
    }

    func startMapping() {
        mappingActive = true
        lifecycle.startMapping()
        resetSessionGeometry()
        places = []
        latestMesh = nil
        relocStatus = ""
        relocStarted = nil
        screen = .mapping
        startSensors()
        if isSimulation {
            places = apartment.namedPlaces().map { NamedPlace(name: $0.0, point: $0.1) }
        }
    }

    func finishMapping() {
        mappingActive = false
        statusMessage = "Enregistrement de la carte…"
        if isSimulation {
            if let snapshot, let id = persistMap(snapshot: snapshot, worldMapData: nil, kind: .full3D) {
                activate(id)
            }
            openMaps()
            return
        }
        saveFullMap { [weak self] id in
            guard let self else { return }
            if let id { self.activate(id) }
            self.openMaps()
        }
    }

    func startCalibration() {
        screen = .calibration
        startSensors()
        calibrationStart = snapshot?.cameraPose
        statusMessage = "Placez le fauteuil face à un mur, puis validez."
    }

    func captureCalibrationWall(measuredDistance: Float) {
        guard let snapshot else { return }
        if let estimate = MountCalibrator().estimateAgainstWall(
            frame: lastFrame ?? .filled(width: 16, height: 16, depth: measuredDistance),
            pose: snapshot.cameraPose,
            intrinsics: lastIntrinsics,
            measuredWallDistanceMeters: measuredDistance
        ) {
            profile.calibration = MountCalibrator().apply(
                estimate: estimate,
                yawOffsetRadians: 0,
                mask: profile.calibration.occlusionMask,
                onto: profile.calibration
            )
            persistProfile()
            statusMessage = String(format: "Hauteur %.2f m, inclinaison %.0f°.", estimate.heightMeters, estimate.pitchRadians * 180 / .pi)
        } else {
            statusMessage = "Mur non reconnu. Réessayez face au mur."
        }
    }

    func captureOcclusion() {
        guard let frame = lastFrame else { return }
        profile.calibration.occlusionMask = MountCalibrator().captureOcclusionMask(frame: frame)
        profile.calibration.isCalibrated = true
        persistProfile()
        statusMessage = "Masque d’auto-occlusion enregistré."
    }

    func toggleRecording() {
        if recording {
            recorder.stop()
            recording = false
            statusMessage = "Enregistrement arrêté. Export par câble ou AirDrop."
            return
        }
        let root = library.rootURL.appendingPathComponent("Sessions", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let manifest = SessionManifest(device: isSimulation ? "simulateur" : "iPhone", profile: profile.displayName, calibration: profile.calibration)
        do {
            let directory = try recorder.start(root: root, manifest: manifest)
            recording = recorder.isRecording
            exportURL = directory
            statusMessage = "Enregistrement en cours."
        } catch {
            recording = false
            statusMessage = "Impossible de démarrer l’enregistrement."
        }
    }

    func sessionsDirectory() -> URL {
        library.rootURL.appendingPathComponent("Sessions", isDirectory: true)
    }

    func exportHint() -> String {
        recorder.directory?.path ?? "Aucun enregistrement"
    }

    func handle(_ command: VoiceCommand) {
        switch command {
        case .openMaps: openMaps()
        case .openMap(let name):
            if let item = maps.first(where: { $0.name.localizedCaseInsensitiveContains(name) }) {
                openMap(item)
            }
        case .zoomIn: viewerDistance = max(2, viewerDistance - 1)
        case .zoomOut: viewerDistance = min(20, viewerDistance + 1)
        case .panLeft: viewerYaw -= 0.2
        case .panRight: viewerYaw += 0.2
        case .view3D: viewer3D = true
        case .view2D: viewer3D = false
        case .showObjects: showGodLabels = true
        case .hideTrajectories: break
        case .measure: measureText = "Touchez deux points pour mesurer."
        case .centerOn(let name):
            if let place = VoiceCommandParser().matchPlace(name, in: openedMap?.places ?? places) {
                voice.speak("Centre sur \(place.name)")
            }
        case .goTo(let name): plan(toPlace: name)
        case .stopGuidance:
            plannedPath = nil
            pathMessage = ""
        case .whereIs(let name):
            if let place = VoiceCommandParser().matchPlace(name, in: places) {
                voice.speak("\(place.name) est mémorisé")
            } else {
                voice.speak("Lieu inconnu")
            }
        case .clearView: clearView()
        case .unknown:
            voice.speak("Commande non reconnue")
        default:
            break
        }
    }

    private var lastFrame: DepthFrame?
    private var lastIntrinsics = CameraIntrinsics.lidarDefault(width: 192, height: 256)

    private func startSensors() {
        refreshInterfaceOrientation()
        sessionClock = Date()
        #if targetEnvironment(simulator)
        lidarAvailable = false
        startSimulation(reason: "Simulateur Xcode : appartement synthétique.")
        #else
        lidarAvailable = ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
            || ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth)
        if isSimulation {
            startSimulation(reason: "Mode simulation activé.")
        } else if !lidarAvailable {
            isSimulation = false
            statusMessage = "LiDAR indisponible. Aucune simulation de secours en conduite réelle."
            decision = .initial
        } else {
            startLidar()
        }
        #endif
    }

    private func stopSensorsKeepingState() {
        simulationTimer?.invalidate()
        simulationTimer = nil
        session.pause()
    }

    private func persistSnapshotIfNeeded() {
        // Aucune sauvegarde automatique cachée. L’utilisateur enregistre explicitement.
    }

    private func startLidar() {
        simulationTimer?.invalidate()
        simulationTimer = nil
        isSimulation = false
        let configuration = ARWorldTrackingConfiguration()
        configuration.worldAlignment = .gravity
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification) {
            configuration.sceneReconstruction = .meshWithClassification
        } else if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            configuration.sceneReconstruction = .mesh
        }
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth) {
            configuration.frameSemantics.insert(.smoothedSceneDepth)
        } else if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
            configuration.frameSemantics.insert(.sceneDepth)
        } else {
            statusMessage = "LiDAR indisponible. La simulation n’est pas lancée automatiquement."
            return
        }
        // personSegmentationWithDepth n’est pas activé : la spec demande de vérifier
        // la coexistence avec sceneDepth et le maillage, et les personnes passent par Vision.
        relocResolved = false
        if !mappingActive, lifecycle.shouldLoadWorldMap,
           let activeMapID, let document = try? library.load(id: activeMapID), let data = document.worldMapData,
           let worldMap = try? NSKeyedUnarchiver.unarchivedObject(ofClass: ARWorldMap.self, from: data) {
            configuration.initialWorldMap = worldMap
            relocStatus = "Recherche de ma position…"
            relocStarted = Date()
        } else if mappingActive {
            relocStarted = nil
            relocStatus = ""
        }
        session.run(configuration, options: [.resetTracking, .removeExistingAnchors])
        statusMessage = "LiDAR actif. Aide à la conduite, aucune commande fauteuil."
    }

    private func startSimulation(reason: String) {
        isSimulation = true
        statusMessage = reason
        simulationStart = Date()
        simulationTimer?.invalidate()
        simulationTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 12.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tickSimulation() }
        }
        if places.isEmpty {
            places = apartment.namedPlaces().map { NamedPlace(name: $0.0, point: $0.1) }
        }
        if pipeline.trajectory.isEmpty {
            pipeline.grid = apartment.seededGrid()
        }
        tickSimulation()
    }

    private func tickSimulation() {
        let time = Date().timeIntervalSince(simulationStart)
        var generator = apartment
        if interfaceOrientation.isLandscape {
            generator.width = 256
            generator.height = 192
        }
        let observation = generator.observation(at: time)
        lastFrame = observation.frame
        lastIntrinsics = observation.intrinsics
        lastDetections = observation.detections
        process(
            frame: observation.frame,
            cameraPose: observation.pose,
            wheelchairPose: observation.wheelchairPose,
            intrinsics: observation.intrinsics,
            tracking: observation.tracking,
            detections: observation.detections,
            mesh: observation.mesh,
            time: Float(time)
        )
        updateRelocalization(tracking: observation.tracking)
    }

    private func process(
        frame: DepthFrame,
        cameraPose: RigidPose,
        wheelchairPose: RigidPose,
        intrinsics: CameraIntrinsics,
        tracking: TrackingQuality,
        detections: [RawDetection],
        mesh: ClassifiedMesh?,
        time: Float,
        orientation: CaptureOrientation = .aligned
    ) {
        var zoneAnalyzer = analyzer
        zoneAnalyzer.settings = analyzerSettings
        let analysis = zoneAnalyzer.analyze(frame)
        let decision = filter.evaluate(analysis: analysis, settings: analyzerSettings)
        let image = showOverlay ? DepthColorizer.makeImage(from: frame, settings: analyzerSettings) : overlayImage
        lastDepthAt = Date()
        if !isSimulation && !tracking.allowsMapping {
            self.decision = SafetyDecision(
                state: .stop,
                speedFactor: 0,
                analysis: decision.analysis,
                reason: "Suivi perdu. STOP."
            )
        } else {
            self.decision = decision
        }
        if showOverlay { overlayImage = image }
        feedback.handle(decision: decision, enabled: analyzerSettings.feedbackEnabled)

        pipeline.accumulateEnabled = tracking.allowsMapping
        pipeline.profile = profile
        let snap = pipeline.process(
            frame: frame,
            cameraPose: cameraPose,
            wheelchairPose: wheelchairPose,
            intrinsics: intrinsics,
            tracking: tracking,
            detections: detections,
            mesh: mesh,
            time: time,
            orientation: orientation
        )
        snapshot = snap
        aroundMe = pipeline.tracker.nearest(limit: 3)
        if !tracking.allowsMapping {
            statusMessage = snap.statusMessage
            plannedPath = nil
        }
        if recording {
            try? recorder.append(
                frame: frame,
                timestamp: Double(time),
                cameraPose: cameraPose,
                wheelchairPose: wheelchairPose,
                tracking: tracking,
                safety: decision.state,
                intrinsics: intrinsics,
                detections: snap.objects
            )
        }
        if let plannedPath, let snapshot = self.snapshot {
            let inflated = inflationCache.inflated(grid: snapshot.grid, planner: planner)
            let blocked = plannedPath.points.contains { inflated.state(at: $0) == .occupied }
            if blocked, Date().timeIntervalSince(lastReplan) > 0.6 {
                lastReplan = Date()
                plan(to: plannedPath.destination, announce: false)
            }
        }
    }

    private func updateRelocalization(tracking: TrackingQuality) {
        guard lifecycle.phase == .relocating, !lifecycle.relocFrozen, let relocStarted else { return }
        let elapsed = Float(Date().timeIntervalSince(relocStarted))
        switch Relocalizer().evaluate(elapsed: elapsed, tracking: tracking, mapped: true) {
        case .searching:
            relocStatus = "Recherche de ma position…"
        case .found:
            lifecycle.markRelocated()
            relocStatus = "Position retrouvée"
            if !relocResolved {
                relocResolved = true
                loadActiveMapContents()
            }
        case .failed:
            lifecycle.markRelocFailed()
            relocResolved = true
            relocStatus = "Position non retrouvée"
            places = []
            statusMessage = "Mode sans carte : lieux indisponibles."
            resetSessionGeometry()
            startLidarWithoutMap()
        case .unavailable:
            relocStatus = ""
        }
    }

    private func startLidarWithoutMap() {
        let configuration = ARWorldTrackingConfiguration()
        configuration.worldAlignment = .gravity
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification) {
            configuration.sceneReconstruction = .meshWithClassification
        }
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth) {
            configuration.frameSemantics.insert(.smoothedSceneDepth)
        } else if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
            configuration.frameSemantics.insert(.sceneDepth)
        }
        session.run(configuration, options: [.resetTracking, .removeExistingAnchors])
    }

    private func refreshMaps() {
        maps = (try? library.list()) ?? []
        #if targetEnvironment(simulator)
        if maps.isEmpty {
            seedDemoMapIfNeeded()
        }
        #endif
    }

    private func loadActiveMapContents() {
        guard let activeMapID, let document = try? library.load(id: activeMapID) else { return }
        pipeline.grid = document.grid
        pipeline.trajectory = document.trajectory
        if let mesh = document.mesh { pipeline.mesh = mesh }
        worker.replaceGrid(document.grid, trajectory: document.trajectory, mesh: document.mesh)
        places = document.places ?? []
        statusMessage = "Carte rechargée après relocalisation."
    }

    private func seedDemoMapIfNeeded() {
        guard maps.isEmpty else { return }
        let pipeline = PerceptionPipeline()
        let simulator = ApartmentSimulator()
        var last: PerceptionSnapshot?
        for t in stride(from: 0.0, through: 20.0, by: 0.5) {
            let obs = simulator.observation(at: t)
            last = pipeline.process(
                frame: obs.frame,
                cameraPose: obs.pose,
                wheelchairPose: obs.wheelchairPose,
                intrinsics: obs.intrinsics,
                tracking: .normal,
                detections: obs.detections,
                mesh: obs.mesh,
                time: Float(t)
            )
        }
        guard let last else { return }
        let places = simulator.namedPlaces().map { NamedPlace(name: $0.0, point: $0.1) }
        let document = MapDocument(
            name: "Appartement synthétique",
            kind: .full3D,
            profile: .magixII,
            grid: simulator.seededGrid(),
            trajectory: last.trajectory,
            classes2D: last.classes2D,
            objects: last.objects,
            mesh: last.mesh,
            places: places
        )
        _ = try? library.save(document)
        maps = (try? library.list()) ?? []
    }

    private func applyLaunchScreen() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-Magix2Drive") { screen = .drive }
        if args.contains("-Magix2God") { screen = .drive; viewMode = .god }
        if args.contains("-Magix2Maps") { screen = .maps }
        if args.contains("-Magix2Viewer2D") { screen = .maps }
        if args.contains("-Magix2Viewer3D") { screen = .maps; viewer3D = true }
        if args.contains("-Magix2Path") { screen = .drive; viewMode = .god }
    }

    func prepareDemoPathIfNeeded() {
        guard ProcessInfo.processInfo.arguments.contains("-Magix2Path") else { return }
        if places.isEmpty {
            places = apartment.namedPlaces().map { NamedPlace(name: $0.0, point: $0.1) }
        }
        if pipeline.grid.occupiedBounds() == nil {
            pipeline.grid = apartment.seededGrid()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, let cuisine = self.places.first(where: { $0.name == "cuisine" }) else { return }
            self.plan(to: cuisine.point)
        }
    }

    func prepareViewerIfNeeded() {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-Magix2Viewer2D") || args.contains("-Magix2Viewer3D") || args.contains("-Magix2Viewer3DOffcenter") else { return }
        seedDemoMapIfNeeded()
        if args.contains("-Magix2Viewer3DOffcenter") {
            seedOffcenterMap()
        }
        refreshMaps()
        let preferred = args.contains("-Magix2Viewer3DOffcenter")
            ? maps.first(where: { $0.name.contains("décentrée") })
            : maps.first(where: { $0.name.contains("synthétique") })
        if let item = preferred ?? maps.first {
            openMap(item)
            viewer3D = args.contains("-Magix2Viewer3D") || args.contains("-Magix2Viewer3DOffcenter")
            viewerDistance = max(viewerDistance, (openedMap?.mesh?.boundsExtent ?? 8) * 1.2)
        }
    }

    private func seedOffcenterMap() {
        if maps.contains(where: { $0.name.contains("décentrée") }) { return }
        var mesh = ClassifiedMesh()
        mesh.appendBox(min: SIMD3(18, 0, -14), max: SIMD3(22, 2.4, -10), classification: .wall)
        mesh.appendBox(min: SIMD3(18, 0, -14), max: SIMD3(24, 0.05, -8), classification: .floor)
        mesh.appendBox(min: SIMD3(22, 0, -14), max: SIMD3(24, 1.1, -12), classification: .table)
        let document = MapDocument(
            name: "Carte décentrée",
            kind: .full3D,
            profile: .magixII,
            grid: OccupancyGrid(),
            trajectory: [GroundPoint(x: 19, z: -13)],
            mesh: mesh,
            places: [NamedPlace(name: "atelier", point: GroundPoint(x: 20, z: -12))],
            paths: [SavedPath(name: "essai", points: [GroundPoint(x: 19, z: -13), GroundPoint(x: 23, z: -9)])]
        )
        _ = try? library.save(document)
    }

    private func persistSettings() {
        let defaults = UserDefaults.standard
        defaults.set(settings.stopDistanceMeters, forKey: "stopDistanceMeters")
        defaults.set(settings.slowDistanceMeters, forKey: "slowDistanceMeters")
        defaults.set(settings.overlayOpacity, forKey: "overlayOpacity")
        defaults.set(settings.feedbackEnabled, forKey: "feedbackEnabled")
        defaults.set(settings.roiTopFraction, forKey: "roiTopFraction")
        defaults.set(settings.roiBottomFraction, forKey: "roiBottomFraction")
    }

    private func persistProfile() {
        UserDefaults.standard.set(profile.kind.rawValue, forKey: "wheelchairKind")
        if let data = try? JSONEncoder().encode(profile.calibration) {
            UserDefaults.standard.set(data, forKey: "calibration-\(profile.kind.rawValue)")
        }
    }

    private static func loadProfile() -> WheelchairProfile {
        let raw = UserDefaults.standard.string(forKey: "wheelchairKind") ?? WheelchairKind.magixII.rawValue
        let kind = WheelchairKind(rawValue: raw) ?? .magixII
        var profile = WheelchairProfile.profile(for: kind)
        if let calibration = loadCalibration(for: kind) {
            profile.calibration = calibration
        }
        return profile
    }

    private static func loadCalibration(for kind: WheelchairKind) -> MountCalibration? {
        guard let data = UserDefaults.standard.data(forKey: "calibration-\(kind.rawValue)") else { return nil }
        return try? JSONDecoder().decode(MountCalibration.self, from: data)
    }

    private static func loadSettings() -> SafetySettings {
        let defaults = UserDefaults.standard
        var settings = SafetySettings.default
        if defaults.object(forKey: "stopDistanceMeters") != nil {
            settings.stopDistanceMeters = defaults.float(forKey: "stopDistanceMeters")
            settings.slowDistanceMeters = defaults.float(forKey: "slowDistanceMeters")
            settings.overlayOpacity = defaults.double(forKey: "overlayOpacity")
            settings.feedbackEnabled = defaults.bool(forKey: "feedbackEnabled")
            if defaults.object(forKey: "roiTopFraction") != nil {
                settings.roiTopFraction = defaults.float(forKey: "roiTopFraction")
                settings.roiBottomFraction = defaults.float(forKey: "roiBottomFraction")
            }
        }
        return settings.sanitized()
    }

    private func formattedNow() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.dateFormat = "dd/MM HH:mm"
        return formatter.string(from: Date())
    }
}

extension NavigationController: ARSessionDelegate {
    nonisolated func session(_ session: ARSession, didUpdate frame: ARFrame) {
        let depthData = frame.smoothedSceneDepth ?? frame.sceneDepth
        guard let depthData else { return }
        workLock.lock()
        if workBusy {
            workLock.unlock()
            return
        }
        workBusy = true
        workLock.unlock()

        let transform = frame.camera.transform
        let tracking = Self.mapTracking(frame.camera.trackingState)
        let pixelBuffer = frame.capturedImage
        let intrinsics = frame.camera.intrinsics
        let imageResolution = frame.camera.imageResolution
        let anchors = frame.anchors.compactMap { $0 as? ARMeshAnchor }

        workQueue.async { [weak self] in
            guard let self else { return }
            let snapshotState = self.captureWorkerState()
            let extractMesh = Date().timeIntervalSince(snapshotState.lastMesh) >= 0.5
            if Date().timeIntervalSince(snapshotState.lastDetect) >= 0.2, !snapshotState.detectionBusy {
                let capture = CaptureOrientation.from(snapshotState.orientation)
                self.detector.detect(pixelBuffer: pixelBuffer, orientation: capture.visionOrientation) { detections in
                    Task { @MainActor in
                        self.lastDetections = detections
                        self.detectionBusy = false
                    }
                }
                Task { @MainActor in
                    self.lastDetect = Date()
                    self.detectionBusy = true
                }
            }
            let output = self.worker.process(
                WorkerInput(
                    depthData: depthData,
                    orientation: snapshotState.orientation,
                    transform: transform,
                    tracking: tracking,
                    imageResolution: imageResolution,
                    intrinsics: intrinsics,
                    anchors: anchors,
                    detections: snapshotState.detections,
                    profile: snapshotState.profile,
                    settings: snapshotState.settings,
                    showOverlay: snapshotState.showOverlay,
                    recording: snapshotState.recording,
                    extractMesh: extractMesh,
                    time: Float(Date().timeIntervalSince(snapshotState.sessionClock))
                )
            )
            Task { @MainActor in
                defer {
                    self.finishWork()
                }
                guard let output else { return }
                if extractMesh { self.lastMesh = Date() }
                self.lastFrame = output.frame
                self.lastIntrinsics = output.intrinsics
                self.lastDepthAt = Date()
                self.decision = output.decision
                if let overlay = output.overlay { self.overlayImage = overlay }
                self.feedback.handle(decision: output.decision, enabled: self.settings.feedbackEnabled)
                self.snapshot = output.snapshot
                self.aroundMe = self.worker.nearestObjects
                if let mesh = output.mesh { self.latestMesh = mesh }
                if !tracking.allowsMapping {
                    self.statusMessage = output.snapshot.statusMessage
                    self.plannedPath = nil
                }
                self.replanIfBlocked()
                self.updateRelocalization(tracking: tracking)
            }
        }
    }

    nonisolated private func captureWorkerState() -> (
        orientation: UIInterfaceOrientation,
        detections: [RawDetection],
        profile: WheelchairProfile,
        settings: SafetySettings,
        showOverlay: Bool,
        recording: Bool,
        lastMesh: Date,
        lastDetect: Date,
        detectionBusy: Bool,
        sessionClock: Date
    ) {
        if Thread.isMainThread {
            return MainActor.assumeIsolated { self.workerState() }
        }
        return DispatchQueue.main.sync { self.workerState() }
    }

    private func workerState() -> (
        orientation: UIInterfaceOrientation,
        detections: [RawDetection],
        profile: WheelchairProfile,
        settings: SafetySettings,
        showOverlay: Bool,
        recording: Bool,
        lastMesh: Date,
        lastDetect: Date,
        detectionBusy: Bool,
        sessionClock: Date
    ) {
        (
            interfaceOrientation,
            lastDetections,
            profile,
            analyzerSettings,
            showOverlay,
            recording,
            lastMesh,
            lastDetect,
            detectionBusy,
            sessionClock
        )
    }

    nonisolated private func finishWork() {
        workLock.lock()
        workBusy = false
        workLock.unlock()
    }

    private func replanIfBlocked() {
        guard let plannedPath, let snapshot else { return }
        let inflated = inflationCache.inflated(grid: snapshot.grid, planner: planner)
        let blocked = plannedPath.points.contains { inflated.state(at: $0) == .occupied }
        if blocked, Date().timeIntervalSince(lastReplan) > 0.6 {
            lastReplan = Date()
            plan(to: plannedPath.destination, announce: false)
        }
    }

    nonisolated func session(_ session: ARSession, didFailWithError error: Error) {
        Task { @MainActor in
            self.statusMessage = "Session AR interrompue : \(error.localizedDescription)"
            self.decision = SafetyDecision(
                state: .stop,
                speedFactor: 0,
                analysis: self.decision.analysis,
                reason: "Suivi interrompu. Aucune simulation de secours."
            )
        }
    }

    nonisolated private static func mapTracking(_ state: ARCamera.TrackingState) -> TrackingQuality {
        switch state {
        case .normal: return .normal
        case .notAvailable: return .notAvailable
        case .limited(let reason):
            switch reason {
            case .initializing: return .limitedInitializing
            case .relocalizing: return .limitedRelocalizing
            case .excessiveMotion: return .limitedExcessiveMotion
            case .insufficientFeatures: return .limitedInsufficientFeatures
            @unknown default: return .notAvailable
            }
        }
    }
}
