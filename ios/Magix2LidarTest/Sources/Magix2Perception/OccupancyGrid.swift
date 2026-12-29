import Foundation
import simd

public enum CellState: UInt8, Equatable, Sendable, Codable {
    case unknown = 0
    case free = 1
    case occupied = 2
}

public struct OccupancyCell: Equatable, Sendable, Codable {
    public var occupiedHits: UInt16
    public var freeHits: UInt16
    public var state: CellState
    public var lastOccupiedTime: Float

    public init(occupiedHits: UInt16 = 0, freeHits: UInt16 = 0, state: CellState = .unknown, lastOccupiedTime: Float = 0) {
        self.occupiedHits = occupiedHits
        self.freeHits = freeHits
        self.state = state
        self.lastOccupiedTime = lastOccupiedTime
    }
}

/// Grille d’occupation 2D cumulée, cellules de 5 cm.
public struct OccupancyGrid: Equatable, Sendable, Codable {
    public var cellSizeMeters: Float
    public var originX: Float
    public var originZ: Float
    public var width: Int
    public var height: Int
    public var cells: [OccupancyCell]
    public var occupiedThreshold: UInt16
    public var freeThreshold: UInt16

    public init(
        cellSizeMeters: Float = 0.05,
        originX: Float = -8,
        originZ: Float = -8,
        width: Int = 320,
        height: Int = 320,
        occupiedThreshold: UInt16 = 3,
        freeThreshold: UInt16 = 2
    ) {
        self.cellSizeMeters = cellSizeMeters
        self.originX = originX
        self.originZ = originZ
        self.width = width
        self.height = height
        self.cells = [OccupancyCell](repeating: OccupancyCell(), count: width * height)
        self.occupiedThreshold = occupiedThreshold
        self.freeThreshold = freeThreshold
    }

    public var isValid: Bool {
        width > 0 && height > 0 && cells.count == width * height && cellSizeMeters > 0
    }

    public func index(x: Int, z: Int) -> Int? {
        guard x >= 0, z >= 0, x < width, z < height else { return nil }
        return z * width + x
    }

    public func cellCoord(for point: GroundPoint) -> (x: Int, z: Int) {
        let x = Int(floor((point.x - originX) / cellSizeMeters))
        let z = Int(floor((point.z - originZ) / cellSizeMeters))
        return (x, z)
    }

    public func worldCenter(x: Int, z: Int) -> GroundPoint {
        GroundPoint(
            x: originX + (Float(x) + 0.5) * cellSizeMeters,
            z: originZ + (Float(z) + 0.5) * cellSizeMeters
        )
    }

    public func state(at point: GroundPoint) -> CellState {
        let c = cellCoord(for: point)
        guard let i = index(x: c.x, z: c.z) else { return .unknown }
        return cells[i].state
    }

    public mutating func reset() {
        cells = [OccupancyCell](repeating: OccupancyCell(), count: width * height)
    }

    public mutating func integrate(
        samples: [ProjectedSample],
        cameraGround: GroundPoint,
        floorY: Float,
        classifier: FloorEstimator,
        time: Float
    ) {
        for sample in samples {
            let kind = classifier.classify(point: sample.world, floorY: floorY)
            let hit = GroundPoint(sample.world)
            switch kind {
            case .obstacle:
                markRay(from: cameraGround, to: hit, occupyEnd: true, time: time)
            case .floor, .above:
                markRay(from: cameraGround, to: hit, occupyEnd: false, time: time)
            case .below, .unknown:
                break
            }
        }
    }

    public mutating func markOccupied(_ point: GroundPoint, time: Float) {
        let c = cellCoord(for: point)
        guard let i = index(x: c.x, z: c.z) else { return }
        cells[i].occupiedHits = saturatingAdd(cells[i].occupiedHits, 1)
        cells[i].lastOccupiedTime = time
        refresh(i)
    }

    public mutating func markFree(_ point: GroundPoint) {
        let c = cellCoord(for: point)
        guard let i = index(x: c.x, z: c.z) else { return }
        cells[i].freeHits = saturatingAdd(cells[i].freeHits, 1)
        refresh(i)
    }

    private mutating func markRay(from start: GroundPoint, to end: GroundPoint, occupyEnd: Bool, time: Float) {
        let distance = start.distance(to: end)
        let steps = max(1, Int(ceil(distance / cellSizeMeters)))
        for step in 0..<steps {
            let t = Float(step) / Float(steps)
            let p = GroundPoint(x: start.x + (end.x - start.x) * t, z: start.z + (end.z - start.z) * t)
            markFree(p)
        }
        if occupyEnd {
            markOccupied(end, time: time)
        } else {
            markFree(end)
        }
    }

    private mutating func refresh(_ i: Int) {
        let occupied = cells[i].occupiedHits
        let free = cells[i].freeHits
        if occupied >= occupiedThreshold && occupied >= free {
            cells[i].state = .occupied
        } else if free >= freeThreshold && free > occupied {
            cells[i].state = .free
        } else if occupied == 0 && free == 0 {
            cells[i].state = .unknown
        }
    }

    private func saturatingAdd(_ value: UInt16, _ delta: UInt16) -> UInt16 {
        let sum = UInt32(value) + UInt32(delta)
        return sum > UInt32(UInt16.max) ? UInt16.max : UInt16(sum)
    }

    /// Image RGBA : inconnu gris, libre clair, occupé foncé, plus une texture.
    public func rasterRGBA(includeTexture: Bool = true) -> (width: Int, height: Int, pixels: [UInt8]) {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for z in 0..<height {
            for x in 0..<width {
                let cell = cells[z * width + x]
                let color = color(for: cell.state, x: x, z: z, textured: includeTexture)
                // Image : Z croissant vers le haut de l’écran (nord carte).
                let row = (height - 1 - z)
                let i = (row * width + x) * 4
                pixels[i] = color.0
                pixels[i + 1] = color.1
                pixels[i + 2] = color.2
                pixels[i + 3] = 255
            }
        }
        return (width, height, pixels)
    }

    private func color(for state: CellState, x: Int, z: Int, textured: Bool) -> (UInt8, UInt8, UInt8) {
        switch state {
        case .unknown:
            if textured && ((x + z) % 6 == 0) { return (92, 96, 104) }
            return (70, 74, 82)
        case .free:
            if textured && (x % 4 == 0) { return (214, 226, 206) }
            return (232, 236, 228)
        case .occupied:
            if textured && ((x * 3 + z) % 5 == 0) { return (28, 32, 40) }
            return (18, 20, 26)
        }
    }

    public func occupiedBounds() -> (minX: Int, minZ: Int, maxX: Int, maxZ: Int)? {
        var minX = width, minZ = height, maxX = -1, maxZ = -1
        for z in 0..<height {
            for x in 0..<width {
                if cells[z * width + x].state != .unknown {
                    minX = min(minX, x)
                    minZ = min(minZ, z)
                    maxX = max(maxX, x)
                    maxZ = max(maxZ, z)
                }
            }
        }
        guard maxX >= 0 else { return nil }
        return (minX, minZ, maxX, maxZ)
    }

    /// Distance entre deux murs le long d’un axe, pour les tests d’échelle.
    public func distanceBetweenOccupied(from: GroundPoint, to: GroundPoint) -> Float? {
        from.distance(to: to)
    }
}
