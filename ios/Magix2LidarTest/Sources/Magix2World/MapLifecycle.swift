import Foundation

/// Cycle de vie d’une carte sur l’appareil. Aucune dépendance ARKit.
public struct MapLifecycle: Equatable, Sendable {
    public enum Phase: String, Equatable, Sendable {
        case idle
        case mapping
        case drivingFresh
        case relocating
        case relocated
        case relocFailed
    }

    public var phase: Phase
    public var relocFrozen: Bool

    public init(phase: Phase = .idle, relocFrozen: Bool = false) {
        self.phase = phase
        self.relocFrozen = relocFrozen
    }

    public var shouldLoadWorldMap: Bool { phase == .relocating }
    public var shouldLoadSavedContents: Bool { phase == .relocated }
    public var placesAreReliable: Bool { phase == .relocated || phase == .mapping || phase == .drivingFresh }
    public var shouldResetGridForNewSession: Bool {
        phase == .mapping || phase == .drivingFresh || phase == .relocating || phase == .relocFailed
    }

    public mutating func startMapping() {
        phase = .mapping
        relocFrozen = false
    }

    /// Une carte sans `ARWorldMap` ne doit pas être rechargée : le repère ARKit serait arbitraire.
    public mutating func startDrive(activeMapHasWorldMap: Bool) {
        relocFrozen = false
        phase = activeMapHasWorldMap ? .relocating : .drivingFresh
    }

    public mutating func markRelocated() {
        guard phase == .relocating, !relocFrozen else { return }
        phase = .relocated
    }

    public mutating func markRelocFailed() {
        guard phase == .relocating else { return }
        phase = .relocFailed
        relocFrozen = true
    }

    public mutating func leaveSession() {
        if phase != .relocFailed {
            phase = .idle
        }
    }
}
