import Foundation

public enum ObjectKind: String, Codable, Sendable, CaseIterable {
    case person = "personne"
    case chair = "chaise"
    case couch = "canapé"
    case table = "table"
    case bed = "lit"
    case plant = "plante"
    case bag = "sac"
    case suitcase = "valise"
    case animal = "animal"
    case door = "porte"
    case wall = "mur"
    case window = "fenêtre"
    case seat = "siège"
    case unknown = "objet"

    public var frenchLabel: String { rawValue }

    public static func fromCOCO(_ name: String) -> ObjectKind? {
        switch name {
        case "person": return .person
        case "chair": return .chair
        case "couch": return .couch
        case "dining table": return .table
        case "bed": return .bed
        case "potted plant": return .plant
        case "backpack", "handbag": return .bag
        case "suitcase": return .suitcase
        case "cat", "dog", "bird", "horse", "sheep", "cow": return .animal
        default: return nil
        }
    }
}

public struct RawDetection: Equatable, Sendable {
    public var kind: ObjectKind
    public var score: Float
    public var box: ImageBox
    public var source: String

    public init(kind: ObjectKind, score: Float, box: ImageBox, source: String) {
        self.kind = kind
        self.score = score
        self.box = box
        self.source = source
    }
}

public struct TrackedObject: Equatable, Sendable, Identifiable, Codable {
    public var id: Int
    public var kind: ObjectKind
    public var score: Float
    public var box: ImageBox
    public var distanceMeters: Float?
    public var ground: GroundPoint?
    public var missedFrames: Int

    public init(
        id: Int,
        kind: ObjectKind,
        score: Float,
        box: ImageBox,
        distanceMeters: Float?,
        ground: GroundPoint?,
        missedFrames: Int = 0
    ) {
        self.id = id
        self.kind = kind
        self.score = score
        self.box = box
        self.distanceMeters = distanceMeters
        self.ground = ground
        self.missedFrames = missedFrames
    }

    public var label: String {
        if let distanceMeters {
            return String(format: "%@, %.1f m", kind.frenchLabel, distanceMeters)
        }
        return kind.frenchLabel
    }
}

public enum MeshClass: UInt8, Codable, Sendable, CaseIterable {
    case none = 0
    case wall = 1
    case floor = 2
    case ceiling = 3
    case table = 4
    case seat = 5
    case window = 6
    case door = 7

    public var frenchLabel: String {
        switch self {
        case .none: return "non classé"
        case .wall: return "mur"
        case .floor: return "sol"
        case .ceiling: return "plafond"
        case .table: return "table"
        case .seat: return "siège"
        case .window: return "fenêtre"
        case .door: return "porte"
        }
    }
}

/// Suivi simple par IoU pour limiter le clignotement des étiquettes.
public struct ObjectTracker: Sendable {
    public var iouThreshold: Float
    public var maxMissed: Int
    private var nextID: Int
    public private(set) var tracks: [TrackedObject]

    public init(iouThreshold: Float = 0.3, maxMissed: Int = 6) {
        self.iouThreshold = iouThreshold
        self.maxMissed = maxMissed
        self.nextID = 1
        self.tracks = []
    }

    public mutating func update(_ detections: [RawDetection], distances: [Float?], grounds: [GroundPoint?]) -> [TrackedObject] {
        var unmatched = Array(detections.indices)
        var updated: [TrackedObject] = []

        for track in tracks {
            var bestIndex: Int?
            var bestIoU: Float = iouThreshold
            for i in unmatched {
                guard detections[i].kind == track.kind else { continue }
                let iou = detections[i].box.iou(with: track.box)
                if iou > bestIoU {
                    bestIoU = iou
                    bestIndex = i
                }
            }
            if let bestIndex {
                unmatched.removeAll { $0 == bestIndex }
                updated.append(
                    TrackedObject(
                        id: track.id,
                        kind: detections[bestIndex].kind,
                        score: detections[bestIndex].score,
                        box: detections[bestIndex].box,
                        distanceMeters: distances[bestIndex] ?? track.distanceMeters,
                        ground: grounds[bestIndex] ?? track.ground,
                        missedFrames: 0
                    )
                )
            } else if track.missedFrames + 1 <= maxMissed {
                var kept = track
                kept.missedFrames += 1
                updated.append(kept)
            }
        }

        for i in unmatched {
            updated.append(
                TrackedObject(
                    id: nextID,
                    kind: detections[i].kind,
                    score: detections[i].score,
                    box: detections[i].box,
                    distanceMeters: distances[i],
                    ground: grounds[i]
                )
            )
            nextID += 1
        }
        tracks = updated
        return tracks
    }

    public func nearest(limit: Int = 3) -> [TrackedObject] {
        tracks
            .filter { $0.distanceMeters != nil && $0.missedFrames == 0 }
            .sorted { ($0.distanceMeters ?? 99) < ($1.distanceMeters ?? 99) }
            .prefix(limit)
            .map { $0 }
    }
}
