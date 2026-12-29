import Foundation
#if canImport(Magix2Safety)
import Magix2Safety
#endif
import simd

public struct SimulatedObject: Equatable, Sendable {
    public var kind: ObjectKind
    public var box: ImageBox
    public var distanceMeters: Float
    public var ground: GroundPoint
}

public struct SimulatedObservation: Sendable {
    public var time: TimeInterval
    public var frame: DepthFrame
    public var pose: RigidPose
    public var wheelchairPose: RigidPose
    public var intrinsics: CameraIntrinsics
    public var tracking: TrackingQuality
    public var detections: [RawDetection]
    public var objects: [SimulatedObject]
    public var mesh: ClassifiedMesh
    public var floorY: Float
}

/// Appartement synthétique : murs, porte, table, chaise, personne qui traverse.
public struct ApartmentSimulator: Sendable {
    public var width: Int
    public var height: Int
    public var chairShifted: Bool
    public var lightsOff: Bool
    public var relocateFromUnknown: Bool

    public init(width: Int = 192, height: Int = 256) {
        self.width = width
        self.height = height
        self.chairShifted = false
        self.lightsOff = false
        self.relocateFromUnknown = false
    }

    public static let wallNorthZ: Float = 5.4
    public static let wallSouthZ: Float = 0.0
    public static let wallWestX: Float = 0.0
    public static let wallEastX: Float = 7.2
    public static let doorCenterX: Float = 3.6
    public static let doorWidth: Float = 0.90
    public static let narrowDoorWidth: Float = 0.62

    public func observation(at time: TimeInterval) -> SimulatedObservation {
        let pose2D = wheelchairPose(at: time)
        let camera = cameraPose(wheelchair: pose2D)
        let intrinsics = CameraIntrinsics.lidarDefault(width: width, height: height)
        var depths = [Float](repeating: .nan, count: width * height)
        var confidence = [UInt8](repeating: 0, count: width * height)

        for y in 0..<height {
            for x in 0..<width {
                let ray = rayDirection(x: x, y: y, intrinsics: intrinsics, pose: camera)
                if let hit = cast(origin: camera.translation, direction: ray.direction, camera: camera, time: time) {
                    depths[y * width + x] = hit.depth
                    confidence[y * width + x] = lightsOff ? 0 : 2
                }
            }
        }

        if lightsOff {
            depths = depths.map { _ in Float.nan }
        }

        let frame = DepthFrame(width: width, height: height, depths: depths, confidence: confidence)
        let objects = visibleObjects(camera: camera, wheelchair: pose2D, time: time, intrinsics: intrinsics)
        let detections = objects.map {
            RawDetection(kind: $0.kind, score: 0.92, box: $0.box, source: "simulation")
        }
        let tracking: TrackingQuality = lightsOff ? .limitedInsufficientFeatures : .normal
        return SimulatedObservation(
            time: time,
            frame: frame,
            pose: camera,
            wheelchairPose: pose2D,
            intrinsics: intrinsics,
            tracking: tracking,
            detections: detections,
            objects: objects,
            mesh: classifiedMesh(),
            floorY: 0
        )
    }

    public func wheelchairPose(at time: TimeInterval) -> RigidPose {
        // Parcours : avance dans le salon, demi-tour, passage de porte vers la cuisine.
        let t = time.truncatingRemainder(dividingBy: 48)
        var x: Float = 2.2
        var z: Float = 1.4
        // yaw 0 = regard vers −Z. Départ face au nord de l’appartement (+Z) : yaw = π.
        var yaw: Float = .pi
        if t < 8 {
            z = 1.4 + Float(t) * 0.18
            yaw = .pi
        } else if t < 14 {
            z = 1.4 + 8 * 0.18
            yaw = .pi + Float((t - 8) / 6) * .pi
        } else if t < 22 {
            z = 2.84 - Float(t - 14) * 0.12
            yaw = 0
        } else if t < 28 {
            z = 1.88
            yaw = Float((t - 22) / 6) * (.pi / 2)
        } else if t < 40 {
            x = 2.2 + Float(t - 28) * 0.16
            z = 1.88
            yaw = .pi / 2
        } else {
            x = 2.2 + 12 * 0.16
            z = 1.88
            yaw = .pi / 2
        }
        return RigidPose.yaw(yaw, translation: SIMD3(x, 0, z))
    }

    public func cameraPose(wheelchair: RigidPose) -> RigidPose {
        let height: Float = 1.05
        let pitch: Float = -0.35
        let forward = wheelchair.rotation.act(SIMD3<Float>(0, 0, -1))
        let translation = wheelchair.translation + SIMD3(forward.x * 0.12, height, forward.z * 0.12)
        let yaw = simd_quatf(angle: wheelchair.yawRadians, axis: SIMD3(0, 1, 0))
        let pitchQ = simd_quatf(angle: pitch, axis: SIMD3(1, 0, 0))
        return RigidPose(rotation: yaw * pitchQ, translation: translation)
    }

    public func classifiedMesh() -> ClassifiedMesh {
        var mesh = ClassifiedMesh()
        mesh.appendBox(min: SIMD3(0, 0, 0), max: SIMD3(7.2, 0.02, 5.4), classification: .floor)
        mesh.appendBox(min: SIMD3(0, 2.4, 0), max: SIMD3(7.2, 2.45, 5.4), classification: .ceiling)
        mesh.appendWall(from: SIMD2(0, 0), to: SIMD2(7.2, 0), height: 2.4)
        mesh.appendWall(from: SIMD2(7.2, 0), to: SIMD2(7.2, 5.4), height: 2.4)
        mesh.appendWall(from: SIMD2(7.2, 5.4), to: SIMD2(0, 5.4), height: 2.4)
        mesh.appendWall(from: SIMD2(0, 5.4), to: SIMD2(0, 0), height: 2.4)
        // Cloison avec porte
        mesh.appendWall(from: SIMD2(4.4, 0), to: SIMD2(4.4, 2.15), height: 2.4)
        mesh.appendWall(from: SIMD2(4.4, 3.55), to: SIMD2(4.4, 5.4), height: 2.4)
        mesh.appendBox(min: SIMD3(4.35, 0, 2.15), max: SIMD3(4.45, 2.1, 3.55), classification: .door)
        let table = tableBounds()
        mesh.appendBox(min: table.min, max: table.max, classification: .table)
        let chair = chairBounds()
        mesh.appendBox(min: chair.min, max: chair.max, classification: .seat)
        return mesh
    }

    /// Grille de démonstration : intérieur libre, murs et meubles occupés.
    public func seededGrid() -> OccupancyGrid {
        var grid = OccupancyGrid()
        for z in 0..<grid.height {
            for x in 0..<grid.width {
                let p = grid.worldCenter(x: x, z: z)
                if p.x > 0.08, p.x < 7.12, p.z > 0.08, p.z < 5.32 {
                    grid.markFree(p)
                    grid.markFree(p)
                }
            }
        }
        func occupyRect(x0: Float, z0: Float, x1: Float, z1: Float) {
            for z in 0..<grid.height {
                for x in 0..<grid.width {
                    let p = grid.worldCenter(x: x, z: z)
                    if p.x >= x0, p.x <= x1, p.z >= z0, p.z <= z1 {
                        grid.markOccupied(p, time: 0)
                        grid.markOccupied(p, time: 1)
                        grid.markOccupied(p, time: 2)
                    }
                }
            }
        }
        occupyRect(x0: 0, z0: 0, x1: 7.2, z1: 0.08)
        occupyRect(x0: 0, z0: 5.32, x1: 7.2, z1: 5.4)
        occupyRect(x0: 0, z0: 0, x1: 0.08, z1: 5.4)
        occupyRect(x0: 7.12, z0: 0, x1: 7.2, z1: 5.4)
        occupyRect(x0: 4.32, z0: 0, x1: 4.48, z1: 2.10)
        occupyRect(x0: 4.32, z0: 3.60, x1: 4.48, z1: 5.4)
        occupyRect(x0: 1.3, z0: 3.3, x1: 2.3, z1: 4.1)
        occupyRect(x0: 1.5, z0: 2.7, x1: 2.0, z1: 3.2)
        return grid
    }

    public func namedPlaces() -> [(String, GroundPoint)] {
        [
            ("salon", GroundPoint(x: 2.2, z: 2.4)),
            ("cuisine", GroundPoint(x: 5.8, z: 2.6)),
            ("porte", GroundPoint(x: 4.4, z: 2.85)),
            ("fenêtre", GroundPoint(x: 2.0, z: 5.2))
        ]
    }

    private func tableBounds() -> (min: SIMD3<Float>, max: SIMD3<Float>) {
        (SIMD3(1.3, 0, 3.3), SIMD3(2.3, 0.75, 4.1))
    }

    private func chairBounds() -> (min: SIMD3<Float>, max: SIMD3<Float>) {
        if chairShifted {
            return (SIMD3(2.6, 0, 3.5), SIMD3(3.1, 0.90, 4.0))
        }
        return (SIMD3(1.5, 0, 2.7), SIMD3(2.0, 0.90, 3.2))
    }

    private func personPosition(at time: TimeInterval) -> SIMD3<Float> {
        let u = Float((sin(time * 0.35) + 1) * 0.5)
        return SIMD3(2.8 + u * 1.2, 0, 2.2)
    }

    private struct Ray {
        var direction: SIMD3<Float>
    }

    private func rayDirection(x: Int, y: Int, intrinsics: CameraIntrinsics, pose: RigidPose) -> Ray {
        let camera = SIMD3<Float>(
            (Float(x) - intrinsics.cx) / intrinsics.fx,
            -(Float(y) - intrinsics.cy) / intrinsics.fy,
            -1
        )
        let world = simd_normalize(pose.rotation.act(camera))
        return Ray(direction: world)
    }

    private struct Hit {
        var depth: Float
        var point: SIMD3<Float>
    }

    private func cast(origin: SIMD3<Float>, direction: SIMD3<Float>, camera: RigidPose, time: TimeInterval) -> Hit? {
        var best: Float = 8
        var hitPoint: SIMD3<Float>?

        func consider(_ t: Float?) {
            guard let t, t > 0.05, t < best else { return }
            best = t
            hitPoint = origin + direction * t
        }

        consider(hitAABB(origin, direction, min: SIMD3(0, -0.02, 0), max: SIMD3(7.2, 0.0, 5.4)))
        consider(hitAABB(origin, direction, min: SIMD3(-0.08, 0, -0.08), max: SIMD3(7.28, 2.4, 0.0)))
        consider(hitAABB(origin, direction, min: SIMD3(-0.08, 0, 5.4), max: SIMD3(7.28, 2.4, 5.48)))
        consider(hitAABB(origin, direction, min: SIMD3(-0.08, 0, 0), max: SIMD3(0.0, 2.4, 5.4)))
        consider(hitAABB(origin, direction, min: SIMD3(7.2, 0, 0), max: SIMD3(7.28, 2.4, 5.4)))
        consider(hitAABB(origin, direction, min: SIMD3(4.32, 0, 0), max: SIMD3(4.48, 2.4, 2.15)))
        consider(hitAABB(origin, direction, min: SIMD3(4.32, 0, 3.55), max: SIMD3(4.48, 2.4, 5.4)))
        let table = tableBounds()
        consider(hitAABB(origin, direction, min: table.min, max: table.max))
        let chair = chairBounds()
        consider(hitAABB(origin, direction, min: chair.min, max: chair.max))
        let person = personPosition(at: time)
        consider(hitAABB(origin, direction, min: person + SIMD3(-0.18, 0, -0.18), max: person + SIMD3(0.18, 1.7, 0.18)))
        consider(hitAABB(origin, direction, min: SIMD3(0.4, 0, 5.28), max: SIMD3(1.6, 1.4, 5.40))) // fenêtre / mur

        guard let hitPoint else { return nil }
        // ARKit sceneDepth : distance selon l’axe optique, pas la distance euclidienne.
        let local = camera.inverseTransformPoint(hitPoint)
        return Hit(depth: max(0.08, -local.z), point: hitPoint)
    }

    private func hitAABB(_ origin: SIMD3<Float>, _ dir: SIMD3<Float>, min bmin: SIMD3<Float>, max bmax: SIMD3<Float>) -> Float? {
        var tmin: Float = 0
        var tmax: Float = 20
        for i in 0..<3 {
            let o = origin[i]
            let d = dir[i]
            let mn = bmin[i]
            let mx = bmax[i]
            if abs(d) < 1e-6 {
                if o < mn || o > mx { return nil }
            } else {
                var t1 = (mn - o) / d
                var t2 = (mx - o) / d
                if t1 > t2 { swap(&t1, &t2) }
                tmin = max(tmin, t1)
                tmax = min(tmax, t2)
                if tmin > tmax { return nil }
            }
        }
        return tmin > 0.05 ? tmin : (tmax > 0.05 ? tmax : nil)
    }

    private func visibleObjects(
        camera: RigidPose,
        wheelchair: RigidPose,
        time: TimeInterval,
        intrinsics: CameraIntrinsics
    ) -> [SimulatedObject] {
        var result: [SimulatedObject] = []
        let candidates: [(ObjectKind, SIMD3<Float>, Float)] = [
            (.table, SIMD3(1.8, 0.4, 3.7), 1.0),
            (.chair, chairShifted ? SIMD3(2.85, 0.45, 3.75) : SIMD3(1.75, 0.45, 2.95), 0.5),
            (.person, personPosition(at: time) + SIMD3(0, 0.85, 0), 0.4),
            (.door, SIMD3(4.4, 1.0, 2.85), 1.4)
        ]
        for (kind, world, _) in candidates {
            let cam = camera.inverseTransformPoint(world)
            guard cam.z < -0.2 else { continue }
            let depth = -cam.z
            let u = (cam.x / depth) * intrinsics.fx + intrinsics.cx
            let v = (-cam.y / depth) * intrinsics.fy + intrinsics.cy
            let nx = u / Float(width)
            let ny = v / Float(height)
            guard nx > -0.1, nx < 1.1, ny > -0.1, ny < 1.1 else { continue }
            let bw: Float = kind == .person ? 0.16 : 0.18
            let bh: Float = kind == .person ? 0.38 : 0.22
            let box = ImageBox(x: nx - bw / 2, y: ny - bh / 2, width: bw, height: bh)
            let ground = GroundPoint(x: world.x, z: world.z)
            let distance = GroundPoint(wheelchair.translation).distance(to: ground)
            result.append(SimulatedObject(kind: kind, box: box, distanceMeters: distance, ground: ground))
        }
        return result
    }
}

/// Maillage classé simplifié, indépendant d’ARKit.
public struct ClassifiedMesh: Equatable, Sendable, Codable {
    public var vertices: [SIMD3<Float>]
    public var indices: [UInt32]
    public var classes: [UInt8]

    public init(vertices: [SIMD3<Float>] = [], indices: [UInt32] = [], classes: [UInt8] = []) {
        self.vertices = vertices
        self.indices = indices
        self.classes = classes
    }

    public var triangleCount: Int { indices.count / 3 }

    public mutating func appendBox(min bmin: SIMD3<Float>, max bmax: SIMD3<Float>, classification: MeshClass) {
        let v: [SIMD3<Float>] = [
            SIMD3(bmin.x, bmin.y, bmin.z), SIMD3(bmax.x, bmin.y, bmin.z),
            SIMD3(bmax.x, bmin.y, bmax.z), SIMD3(bmin.x, bmin.y, bmax.z),
            SIMD3(bmin.x, bmax.y, bmin.z), SIMD3(bmax.x, bmax.y, bmin.z),
            SIMD3(bmax.x, bmax.y, bmax.z), SIMD3(bmin.x, bmax.y, bmax.z)
        ]
        let faces: [UInt32] = [
            0, 1, 2, 0, 2, 3,
            4, 6, 5, 4, 7, 6,
            0, 4, 5, 0, 5, 1,
            1, 5, 6, 1, 6, 2,
            2, 6, 7, 2, 7, 3,
            3, 7, 4, 3, 4, 0
        ]
        let base = UInt32(vertices.count)
        vertices.append(contentsOf: v)
        for idx in faces {
            indices.append(base + idx)
        }
        classes.append(contentsOf: [UInt8](repeating: classification.rawValue, count: 12))
    }

    public mutating func appendWall(from: SIMD2<Float>, to: SIMD2<Float>, height: Float) {
        appendBox(
            min: SIMD3(min(from.x, to.x) - 0.04, 0, min(from.y, to.y) - 0.04),
            max: SIMD3(max(from.x, to.x) + 0.04, height, max(from.y, to.y) + 0.04),
            classification: .wall
        )
    }

    public func sliced(maxHeight: Float, hideCeiling: Bool) -> ClassifiedMesh {
        var out = ClassifiedMesh()
        var remap: [UInt32: UInt32] = [:]
        for t in 0..<triangleCount {
            let cls = classes[t]
            if hideCeiling && cls == MeshClass.ceiling.rawValue { continue }
            let i0 = indices[t * 3]
            let i1 = indices[t * 3 + 1]
            let i2 = indices[t * 3 + 2]
            let v0 = vertices[Int(i0)]
            let v1 = vertices[Int(i1)]
            let v2 = vertices[Int(i2)]
            if v0.y > maxHeight && v1.y > maxHeight && v2.y > maxHeight { continue }
            func mapped(_ i: UInt32) -> UInt32 {
                if let m = remap[i] { return m }
                let m = UInt32(out.vertices.count)
                remap[i] = m
                var v = vertices[Int(i)]
                if v.y > maxHeight { v.y = maxHeight }
                out.vertices.append(v)
                return m
            }
            out.indices.append(contentsOf: [mapped(i0), mapped(i1), mapped(i2)])
            out.classes.append(cls)
        }
        return out
    }

    public var maxHeight: Float {
        vertices.map(\.y).max() ?? 0
    }

    public var minHeight: Float {
        vertices.map(\.y).min() ?? 0
    }

    public var boundsCenter: SIMD3<Float> {
        guard let first = vertices.first else { return .zero }
        var minV = first
        var maxV = first
        for v in vertices {
            minV = simd_min(minV, v)
            maxV = simd_max(maxV, v)
        }
        return (minV + maxV) * 0.5
    }

    public var boundsExtent: Float {
        guard let first = vertices.first else { return 1 }
        var minV = first
        var maxV = first
        for v in vertices {
            minV = simd_min(minV, v)
            maxV = simd_max(maxV, v)
        }
        return max(max(maxV.x - minV.x, maxV.y - minV.y), maxV.z - minV.z)
    }

    public func sliced(aboveFloor height: Float, hideCeiling: Bool) -> ClassifiedMesh {
        sliced(maxHeight: minHeight + height, hideCeiling: hideCeiling)
    }
}

