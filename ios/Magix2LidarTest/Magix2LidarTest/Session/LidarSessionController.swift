import ARKit
import Combine
import Foundation
import UIKit

@MainActor
final class LidarSessionController: NSObject, ObservableObject {
    @Published var settings: SafetySettings
    @Published var decision: SafetyDecision = .initial
    @Published var overlayImage: UIImage?
    @Published var showOverlay = true
    @Published var isSimulation = false
    @Published var statusMessage = "Démarrage…"
    @Published var lidarAvailable = false

    let session = ARSession()

    private let analyzer = DepthZoneAnalyzer()
    private let filter = SafetyFilter()
    private let simulator = DepthSimulator()
    private var interfaceOrientation: UIInterfaceOrientation = .portrait
    private let feedback = FeedbackController()
    private var analyzerSettings = SafetySettings.default
    private var simulationTimer: Timer?
    private var simulationStart = Date()
    private var lastProcess = Date.distantPast

    override init() {
        self.settings = Self.loadSettings()
        super.init()
        session.delegate = self
        session.delegateQueue = DispatchQueue(label: "fr.magix2.lidartest.session")
        analyzerSettings = settings
    }

    func start() {
        refreshInterfaceOrientation()
        persistSettings()
        #if targetEnvironment(simulator)
        lidarAvailable = false
        startSimulation(reason: "Simulateur Xcode : carte LiDAR simulée.")
        #else
        lidarAvailable = ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
            || ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth)
        if isSimulation || !lidarAvailable {
            startSimulation(reason: lidarAvailable
                ? "Mode simulation activé."
                : "LiDAR indisponible : passage en simulation.")
        } else {
            startLidar()
        }
        #endif
    }

    func stop() {
        simulationTimer?.invalidate()
        simulationTimer = nil
        session.pause()
    }

    func toggleSimulation() {
        isSimulation.toggle()
        filter.reset()
        if isSimulation {
            session.pause()
            startSimulation(reason: "Mode simulation activé.")
        } else {
            start()
        }
    }

    func toggleOverlay() {
        showOverlay.toggle()
    }

    func refreshInterfaceOrientation() {
        let orientation = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })?
            .interfaceOrientation
            ?? UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first?
                .interfaceOrientation
            ?? .portrait
        updateOrientation(orientation)
    }

    func updateOrientation(_ orientation: UIInterfaceOrientation) {
        guard orientation != .unknown, orientation != interfaceOrientation else { return }
        interfaceOrientation = orientation
        filter.reset()
    }

    func updateSettings(_ newValue: SafetySettings) {
        settings = newValue.sanitized()
        analyzerSettings = settings
        persistSettings()
    }

    private func startLidar() {
        simulationTimer?.invalidate()
        simulationTimer = nil
        isSimulation = false

        let configuration = ARWorldTrackingConfiguration()
        configuration.worldAlignment = .gravity
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth) {
            configuration.frameSemantics.insert(.smoothedSceneDepth)
            statusMessage = "LiDAR lissé actif."
        } else if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
            configuration.frameSemantics.insert(.sceneDepth)
            statusMessage = "LiDAR actif."
        } else {
            startSimulation(reason: "LiDAR indisponible : passage en simulation.")
            return
        }
        session.run(configuration, options: [.resetTracking, .removeExistingAnchors])
    }

    private func startSimulation(reason: String) {
        isSimulation = true
        statusMessage = reason
        simulationStart = Date()
        simulationTimer?.invalidate()
        simulationTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickSimulation()
            }
        }
        tickSimulation()
    }

    private func tickSimulation() {
        let time = Date().timeIntervalSince(simulationStart)
        process(frame: simulationFrame(at: time))
    }

    private func simulationFrame(at time: TimeInterval) -> DepthFrame {
        var generator = simulator
        if interfaceOrientation.isLandscape {
            generator.width = 256
            generator.height = 192
        }
        return generator.frame(at: time)
    }

    private func process(frame: DepthFrame) {
        var zoneAnalyzer = analyzer
        zoneAnalyzer.settings = analyzerSettings
        let analysis = zoneAnalyzer.analyze(frame)
        let decision = filter.evaluate(analysis: analysis, settings: analyzerSettings)
        let image = showOverlay ? DepthColorizer.makeImage(from: frame, settings: analyzerSettings) : overlayImage

        self.decision = decision
        if showOverlay {
            overlayImage = image
        }
        feedback.handle(decision: decision, enabled: analyzerSettings.feedbackEnabled)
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
}

extension LidarSessionController: ARSessionDelegate {
    nonisolated func session(_ session: ARSession, didUpdate frame: ARFrame) {
        let depthData = frame.smoothedSceneDepth ?? frame.sceneDepth
        guard let depthData else { return }

        Task { @MainActor in
            let now = Date()
            guard now.timeIntervalSince(self.lastProcess) >= 1.0 / 20.0 else { return }
            guard let depthFrame = DepthBufferConverter.makeFrame(
                from: depthData,
                orientation: self.interfaceOrientation
            ) else { return }
            self.lastProcess = now
            self.process(frame: depthFrame)
        }
    }

    nonisolated func session(_ session: ARSession, didFailWithError error: Error) {
        Task { @MainActor in
            self.statusMessage = "Session AR interrompue : \(error.localizedDescription)"
            self.startSimulation(reason: "Échec ARKit, simulation de secours.")
        }
    }
}
