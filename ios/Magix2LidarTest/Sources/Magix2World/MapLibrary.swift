import Foundation
#if canImport(Magix2Perception)
import Magix2Perception
#endif

public enum MapLibraryError: Error, Equatable {
    case unreadable
    case unsupportedVersion(Int)
    case notFound
}

/// Bibliothèque locale des cartes. Aucune donnée n’entre dans le dépôt.
public final class MapLibrary: @unchecked Sendable {
    public let rootURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let fileManager: FileManager

    public init(rootURL: URL, fileManager: FileManager = .default) {
        self.rootURL = rootURL
        self.fileManager = fileManager
        self.encoder = JSONEncoder()
        self.decoder = JSONDecoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
        try? fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        excludeFromBackup(rootURL)
    }

    public static func applicationSupportLibrary(fileManager: FileManager = .default) -> MapLibrary {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let root = base.appendingPathComponent("Magix2Cartes", isDirectory: true)
        return MapLibrary(rootURL: root, fileManager: fileManager)
    }

    public func list() throws -> [MapLibraryItem] {
        let urls = (try? fileManager.contentsOfDirectory(at: rootURL, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles])) ?? []
        var items: [MapLibraryItem] = []
        for url in urls where url.pathExtension == "magixmap" {
            guard let document = try? load(url: url) else { continue }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? document.fileSizeHint
            items.append(
                MapLibraryItem(
                    id: document.id,
                    name: document.name,
                    createdAt: document.createdAt,
                    kind: document.kind,
                    profileName: document.profile.displayName,
                    byteCount: size,
                    url: url
                )
            )
        }
        return items.sorted { $0.createdAt > $1.createdAt }
    }

    public func save(_ document: MapDocument) throws -> URL {
        let url = rootURL.appendingPathComponent("\(document.id.uuidString).magixmap")
        let data = try encoder.encode(document)
        try data.write(to: url, options: .atomic)
        excludeFromBackup(url)
        return url
    }

    public func load(id: UUID) throws -> MapDocument {
        try load(url: rootURL.appendingPathComponent("\(id.uuidString).magixmap"))
    }

    public func load(url: URL) throws -> MapDocument {
        guard fileManager.fileExists(atPath: url.path) else { throw MapLibraryError.notFound }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw MapLibraryError.unreadable
        }
        do {
            let document = try decoder.decode(MapDocument.self, from: data)
            if document.formatVersion > MapDocument.currentVersion {
                throw MapLibraryError.unsupportedVersion(document.formatVersion)
            }
            return document
        } catch let error as MapLibraryError {
            throw error
        } catch {
            throw MapLibraryError.unreadable
        }
    }

    public func rename(id: UUID, to name: String) throws {
        var document = try load(id: id)
        document.name = name
        _ = try save(document)
    }

    public func delete(id: UUID) throws {
        let url = rootURL.appendingPathComponent("\(id.uuidString).magixmap")
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
    }

    public func deleteAll() throws {
        for item in try list() {
            try delete(id: item.id)
        }
    }

    private func excludeFromBackup(_ url: URL) {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutable = url
        try? mutable.setResourceValues(values)
    }
}

public struct MapMeasure: Sendable {
    public init() {}

    public func distance(_ a: GroundPoint, _ b: GroundPoint) -> Float {
        a.distance(to: b)
    }

    public func heightDifference(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        abs(a.y - b.y)
    }

    public enum PassageResult: Equatable, Sendable {
        case width(meters: Float, fits: Bool, required: Float)
        case uncertain
    }

    /// Largeur libre de part et d’autre d’un point, selon l’axe du passage.
    public func passageWidth(
        grid: OccupancyGrid,
        center: GroundPoint,
        axisRadians: Float,
        profile: WheelchairProfile,
        maxSearchMeters: Float = 2.0
    ) -> PassageResult {
        let left = firstObstacle(grid: grid, from: center, yaw: axisRadians + .pi / 2, maxSearch: maxSearchMeters)
        let right = firstObstacle(grid: grid, from: center, yaw: axisRadians - .pi / 2, maxSearch: maxSearchMeters)
        switch (left, right) {
        case (.unknown, _), (_, .unknown):
            return .uncertain
        case let (.hit(dl), .hit(dr)):
            let width = dl + dr
            return .width(meters: width, fits: width + 0.001 >= profile.requiredPassageWidthMeters, required: profile.requiredPassageWidthMeters)
        default:
            return .uncertain
        }
    }

    private enum Probe {
        case hit(Float)
        case unknown
        case open
    }

    private func firstObstacle(grid: OccupancyGrid, from: GroundPoint, yaw: Float, maxSearch: Float) -> Probe {
        let steps = Int(ceil(maxSearch / grid.cellSizeMeters))
        let dx = sin(yaw)
        let dz = -cos(yaw)
        var sawUnknown = false
        for step in 1...max(steps, 1) {
            let dist = Float(step) * grid.cellSizeMeters
            let p = GroundPoint(x: from.x + dx * dist, z: from.z + dz * dist)
            switch grid.state(at: p) {
            case .occupied:
                return .hit(dist)
            case .unknown:
                sawUnknown = true
            case .free:
                if sawUnknown { return .unknown }
            }
        }
        return sawUnknown ? .unknown : .open
    }
}

public struct Relocalizer: Sendable {
    public var timeoutSeconds: Float
    public init(timeoutSeconds: Float = 20) {
        self.timeoutSeconds = timeoutSeconds
    }

    public enum Status: Equatable, Sendable {
        case searching
        case found(PlanarTransform)
        case failed
        case unavailable
    }

    /// Recalage : trouvé seulement si le suivi redevient normal avant le délai.
    /// Après le délai, l’échec reste figé même si le suivi redevient normal.
    public func evaluate(elapsed: Float, tracking: TrackingQuality, mapped: Bool) -> Status {
        if !mapped { return .unavailable }
        if elapsed >= timeoutSeconds { return .failed }
        if tracking == .normal { return .found(.identity) }
        return .searching
    }
}
