import Foundation
#if canImport(Magix2Perception)
import Magix2Perception
#endif

public struct PlannedPath: Equatable, Sendable {
    public var points: [GroundPoint]
    public var lengthMeters: Float
    public var destination: GroundPoint
    public var exploredOnly: Bool

    public init(points: [GroundPoint], lengthMeters: Float, destination: GroundPoint, exploredOnly: Bool) {
        self.points = points
        self.lengthMeters = lengthMeters
        self.destination = destination
        self.exploredOnly = exploredOnly
    }
}

public enum PlanResult: Equatable, Sendable {
    case path(PlannedPath)
    case noPassage
    case unknownDestination
    case unexplored(PlannedPath)
}

public struct GuidanceHint: Equatable, Sendable {
    public var direction: String
    public var remainingMeters: Float
    public var crossTrackMeters: Float

    public init(direction: String, remainingMeters: Float, crossTrackMeters: Float) {
        self.direction = direction
        self.remainingMeters = remainingMeters
        self.crossTrackMeters = crossTrackMeters
    }
}

public enum Intent: Equatable, Sendable {
    case goToPlace(String)
    case goToPoint(GroundPoint)
    case cancel
    case stop
}

/// A* sur grille gonflée, rotation sur place autorisée.
public struct PathPlanner: Sendable {
    public var profile: WheelchairProfile
    public var allowUnexploredVisible: Bool

    public init(profile: WheelchairProfile = .magixII, allowUnexploredVisible: Bool = false) {
        self.profile = profile
        self.allowUnexploredVisible = allowUnexploredVisible
    }

    public func plan(grid: OccupancyGrid, start: GroundPoint, goal: GroundPoint, inflated cached: OccupancyGrid? = nil) -> PlanResult {
        if grid.state(at: goal) == .unknown && !allowUnexploredVisible {
            return .unknownDestination
        }
        let inflated = cached ?? inflate(grid)
        let safeStart = traversableStart(start, inflated: inflated) ?? start
        guard let cells = astar(grid: inflated, start: safeStart, goal: goal) else {
            return .noPassage
        }
        let smoothed = smooth(cells, grid: inflated)
        guard passageClear(smoothed, grid: grid) else { return .noPassage }
        let length = pathLength(smoothed)
        let path = PlannedPath(points: smoothed, lengthMeters: length, destination: goal, exploredOnly: grid.state(at: goal) != .unknown)
        if grid.state(at: goal) == .unknown {
            return .unexplored(path)
        }
        return .path(path)
    }

    public func inflate(_ grid: OccupancyGrid) -> OccupancyGrid {
        var copy = grid
        let radius = Int(ceil(profile.inflationRadiusMeters / grid.cellSizeMeters))
        var occupied: [(Int, Int)] = []
        for z in 0..<grid.height {
            for x in 0..<grid.width {
                if grid.cells[z * grid.width + x].state == .occupied {
                    occupied.append((x, z))
                }
            }
        }
        for (ox, oz) in occupied {
            for dz in -radius...radius {
                for dx in -radius...radius {
                    if dx * dx + dz * dz > radius * radius { continue }
                    let x = ox + dx
                    let z = oz + dz
                    if let i = copy.index(x: x, z: z) {
                        copy.cells[i].state = .occupied
                    }
                }
            }
        }
        return copy
    }

    /// Si le fauteuil est déjà dans la marge gonflée, on part de la cellule libre la plus proche.
    public func traversableStart(_ start: GroundPoint, inflated: OccupancyGrid) -> GroundPoint? {
        if inflated.state(at: start) != .occupied { return start }
        let origin = inflated.cellCoord(for: start)
        for radius in 1...12 {
            for dz in -radius...radius {
                for dx in -radius...radius {
                    if max(abs(dx), abs(dz)) != radius { continue }
                    let x = origin.x + dx
                    let z = origin.z + dz
                    guard let i = inflated.index(x: x, z: z) else { continue }
                    if inflated.cells[i].state != .occupied {
                        return inflated.worldCenter(x: x, z: z)
                    }
                }
            }
        }
        return nil
    }

    public func hint(path: PlannedPath, pose: RigidPose) -> GuidanceHint {
        let here = GroundPoint(pose.translation)
        guard path.points.count >= 2 else {
            return GuidanceHint(direction: "tout droit", remainingMeters: 0, crossTrackMeters: 0)
        }
        var remaining: Float = 0
        for i in 1..<path.points.count {
            remaining += path.points[i - 1].distance(to: path.points[i])
        }
        let next = path.points[min(1, path.points.count - 1)]
        let desired = atan2(next.x - here.x, -(next.z - here.z))
        var err = desired - pose.yawRadians
        while err > .pi { err -= 2 * .pi }
        while err < -.pi { err += 2 * .pi }
        let direction: String
        if err > 0.25 { direction = "droite" }
        else if err < -0.25 { direction = "gauche" }
        else { direction = "tout droit" }
        return GuidanceHint(direction: direction, remainingMeters: remaining, crossTrackMeters: 0)
    }

    private struct Node: Comparable {
        var x: Int
        var z: Int
        var g: Float
        var f: Float
        static func < (lhs: Node, rhs: Node) -> Bool { lhs.f < rhs.f }
    }

    private func astar(grid: OccupancyGrid, start: GroundPoint, goal: GroundPoint) -> [GroundPoint]? {
        let s = grid.cellCoord(for: start)
        let g = grid.cellCoord(for: goal)
        guard grid.index(x: s.x, z: s.z) != nil, grid.index(x: g.x, z: g.z) != nil else { return nil }

        var open: [Node] = [Node(x: s.x, z: s.z, g: 0, f: 0)]
        var came: [Int: Int] = [:]
        var cost: [Int: Float] = [s.z * grid.width + s.x: 0]
        let neighbors = [(-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (-1, 1), (1, -1), (1, 1)]

        while !open.isEmpty {
            open.sort()
            let current = open.removeFirst()
            if current.x == g.x && current.z == g.z {
                return reconstruct(came: came, grid: grid, end: current, start: s)
            }
            for (dx, dz) in neighbors {
                let nx = current.x + dx
                let nz = current.z + dz
                guard let ni = grid.index(x: nx, z: nz) else { continue }
                let state = grid.cells[ni].state
                if state == .occupied { continue }
                if state == .unknown && !allowUnexploredVisible { continue }
                let step: Float = (dx == 0 || dz == 0) ? 1 : 1.414
                let turnPenalty: Float = 0.05
                let tentative = current.g + step + turnPenalty
                let key = ni
                if tentative < (cost[key] ?? .greatestFiniteMagnitude) {
                    cost[key] = tentative
                    came[key] = current.z * grid.width + current.x
                    let h = hypot(Float(nx - g.x), Float(nz - g.z))
                    open.append(Node(x: nx, z: nz, g: tentative, f: tentative + h))
                }
            }
        }
        return nil
    }

    private func reconstruct(came: [Int: Int], grid: OccupancyGrid, end: Node, start: (x: Int, z: Int)) -> [GroundPoint] {
        var cells: [(Int, Int)] = [(end.x, end.z)]
        var key = end.z * grid.width + end.x
        let startKey = start.z * grid.width + start.x
        while key != startKey, let prev = came[key] {
            key = prev
            cells.append((key % grid.width, key / grid.width))
        }
        cells.reverse()
        return cells.map { grid.worldCenter(x: $0.0, z: $0.1) }
    }

    private func smooth(_ points: [GroundPoint], grid: OccupancyGrid) -> [GroundPoint] {
        guard points.count > 2 else { return points }
        var result: [GroundPoint] = [points[0]]
        var i = 0
        while i < points.count - 1 {
            var j = points.count - 1
            while j > i + 1 {
                if lineFree(points[i], points[j], grid: grid) { break }
                j -= 1
            }
            result.append(points[j])
            i = j
        }
        return result
    }

    private func lineFree(_ a: GroundPoint, _ b: GroundPoint, grid: OccupancyGrid) -> Bool {
        let dist = a.distance(to: b)
        let steps = max(1, Int(ceil(dist / grid.cellSizeMeters)))
        for s in 0...steps {
            let t = Float(s) / Float(steps)
            let p = GroundPoint(x: a.x + (b.x - a.x) * t, z: a.z + (b.z - a.z) * t)
            if grid.state(at: p) == .occupied { return false }
        }
        return true
    }

    private func passageClear(_ points: [GroundPoint], grid: OccupancyGrid) -> Bool {
        let measure = MapMeasureProxy()
        for i in 1..<points.count {
            let a = points[i - 1]
            let b = points[i]
            let yaw = atan2(b.x - a.x, -(b.z - a.z))
            let mid = GroundPoint(x: (a.x + b.x) * 0.5, z: (a.z + b.z) * 0.5)
            if !measure.wideEnough(grid: grid, center: mid, axis: yaw, required: profile.requiredPassageWidthMeters) {
                return false
            }
        }
        return true
    }

    private func pathLength(_ points: [GroundPoint]) -> Float {
        guard points.count > 1 else { return 0 }
        var sum: Float = 0
        for i in 1..<points.count {
            sum += points[i - 1].distance(to: points[i])
        }
        return sum
    }
}

/// Mesure locale pour éviter une dépendance circulaire World ↔ Planning.
private struct MapMeasureProxy {
    func wideEnough(grid: OccupancyGrid, center: GroundPoint, axis: Float, required: Float) -> Bool {
        let left = probe(grid, center, axis + .pi / 2)
        let right = probe(grid, center, axis - .pi / 2)
        guard let left, let right else { return true }
        return left + right + 0.001 >= required
    }

    private func probe(_ grid: OccupancyGrid, _ from: GroundPoint, _ yaw: Float) -> Float? {
        let dx = sin(yaw)
        let dz = -cos(yaw)
        for step in 1...40 {
            let dist = Float(step) * grid.cellSizeMeters
            let p = GroundPoint(x: from.x + dx * dist, z: from.z + dz * dist)
            if grid.state(at: p) == .occupied { return dist }
        }
        return 2.0
    }
}
