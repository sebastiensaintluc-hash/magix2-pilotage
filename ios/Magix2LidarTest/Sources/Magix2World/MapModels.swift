import Foundation
#if canImport(Magix2Perception)
import Magix2Perception
#endif
import simd

public enum MapKind: String, Codable, Sendable {
    case snapshot2D
    case full3D
}

public struct NamedPlace: Equatable, Sendable, Codable, Identifiable {
    public var id: UUID
    public var name: String
    public var point: GroundPoint

    public init(id: UUID = UUID(), name: String, point: GroundPoint) {
        self.id = id
        self.name = name
        self.point = point
    }
}

public struct SavedPath: Equatable, Sendable, Codable, Identifiable {
    public var id: UUID
    public var name: String
    public var points: [GroundPoint]
    public var createdAt: Date

    public init(id: UUID = UUID(), name: String, points: [GroundPoint], createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.points = points
        self.createdAt = createdAt
    }
}

/// Instantané versionné. Les champs des lots suivants sont optionnels.
public struct MapDocument: Equatable, Sendable, Codable {
    public var formatVersion: Int
    public var id: UUID
    public var name: String
    public var createdAt: Date
    public var kind: MapKind
    public var profile: WheelchairProfile
    public var grid: OccupancyGrid
    public var trajectory: [GroundPoint]
    public var classes2D: [UInt8]?
    public var objects: [TrackedObject]?
    public var mesh: ClassifiedMesh?
    public var places: [NamedPlace]?
    public var paths: [SavedPath]?
    public var worldMapData: Data?
    public var sessionToMap: PlanarTransform?

    public static let currentVersion = 3

    public init(
        formatVersion: Int = MapDocument.currentVersion,
        id: UUID = UUID(),
        name: String,
        createdAt: Date = Date(),
        kind: MapKind,
        profile: WheelchairProfile,
        grid: OccupancyGrid,
        trajectory: [GroundPoint],
        classes2D: [UInt8]? = nil,
        objects: [TrackedObject]? = nil,
        mesh: ClassifiedMesh? = nil,
        places: [NamedPlace]? = nil,
        paths: [SavedPath]? = nil,
        worldMapData: Data? = nil,
        sessionToMap: PlanarTransform? = nil
    ) {
        self.formatVersion = formatVersion
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.kind = kind
        self.profile = profile
        self.grid = grid
        self.trajectory = trajectory
        self.classes2D = classes2D
        self.objects = objects
        self.mesh = mesh
        self.places = places
        self.paths = paths
        self.worldMapData = worldMapData
        self.sessionToMap = sessionToMap
    }

    public var fileSizeHint: Int {
        grid.cells.count * 8 + (mesh?.vertices.count ?? 0) * 12
    }
}

public struct MapLibraryItem: Equatable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var createdAt: Date
    public var kind: MapKind
    public var profileName: String
    public var byteCount: Int
    public var url: URL
}
