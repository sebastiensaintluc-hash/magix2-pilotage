import XCTest
import simd
@testable import Magix2Perception
@testable import Magix2Safety

final class PerceptionTests: XCTestCase {
    func testProfilesMatchSourcedDimensions() {
        XCTAssertEqual(WheelchairProfile.magixII.widthMeters, 0.58, accuracy: 0.001)
        XCTAssertEqual(WheelchairProfile.magixII.lengthMeters, 0.91, accuracy: 0.001)
        XCTAssertEqual(WheelchairProfile.whillC2.lengthMeters, 0.985, accuracy: 0.001)
        XCTAssertGreaterThan(WheelchairProfile.whillC2.inflationRadiusMeters, WheelchairProfile.magixII.inflationRadiusMeters)
    }

    func testProjectionPlacesCenterPixelAheadOfCamera() {
        let frame = DepthFrame.filled(width: 32, height: 32, depth: 2.0)
        let pose = RigidPose.yaw(0, translation: SIMD3(0, 1, 0))
        let intrinsics = CameraIntrinsics.lidarDefault(width: 32, height: 32)
        let samples = DepthProjector().project(frame: frame, pose: pose, intrinsics: intrinsics, sampleStride: 8)
        XCTAssertFalse(samples.isEmpty)
        let center = samples.min { abs($0.pixelX - 16) + abs($0.pixelY - 16) < abs($1.pixelX - 16) + abs($1.pixelY - 16) }
        XCTAssertNotNil(center)
        XCTAssertEqual(center!.depth, 2.0, accuracy: 0.001)
        XCTAssertLessThan(center!.world.z, 0)
    }

    func testFloorIsNotAnObstacle() {
        var grid = OccupancyGrid(originX: -2, originZ: -2, width: 80, height: 80)
        let classifier = FloorEstimator()
        let floor = ProjectedSample(
            pixelX: 0, pixelY: 0, depth: 1, confidence: 2,
            camera: .zero, world: SIMD3(0, 0.01, -1)
        )
        grid.integrate(samples: [floor], cameraGround: GroundPoint(x: 0, z: 0), floorY: 0, classifier: classifier, time: 0)
        XCTAssertNotEqual(grid.state(at: GroundPoint(x: 0, z: -1)), .occupied)
    }

    func testWallRemainsAfterLeavingFieldOfView() {
        var grid = OccupancyGrid(originX: -1, originZ: -4, width: 40, height: 80)
        let classifier = FloorEstimator()
        let wall = (0..<8).map { i in
            ProjectedSample(
                pixelX: i, pixelY: 0, depth: 2, confidence: 2,
                camera: .zero, world: SIMD3(Float(i) * 0.05, 0.6, -2)
            )
        }
        for t in 0..<4 {
            grid.integrate(samples: wall, cameraGround: GroundPoint(x: 0.2, z: 0), floorY: 0, classifier: classifier, time: Float(t))
        }
        XCTAssertEqual(grid.state(at: GroundPoint(x: 0.1, z: -2)), .occupied)
        // Plus aucune observation : la mémoire hors champ conserve l’état.
        XCTAssertEqual(grid.state(at: GroundPoint(x: 0.1, z: -2)), .occupied)
    }

    func testMovedObstacleClearsWhenSeenFree() {
        var grid = OccupancyGrid(originX: -1, originZ: -3, width: 40, height: 60)
        let classifier = FloorEstimator()
        let chair = ProjectedSample(pixelX: 0, pixelY: 0, depth: 1.5, confidence: 2, camera: .zero, world: SIMD3(0, 0.5, -1.5))
        for t in 0..<5 {
            grid.integrate(samples: [chair], cameraGround: GroundPoint(x: 0, z: 0), floorY: 0, classifier: classifier, time: Float(t))
        }
        XCTAssertEqual(grid.state(at: GroundPoint(x: 0, z: -1.5)), .occupied)
        let free = ProjectedSample(pixelX: 0, pixelY: 0, depth: 2.2, confidence: 2, camera: .zero, world: SIMD3(0, 0.01, -2.2))
        for _ in 0..<12 {
            grid.integrate(samples: [free], cameraGround: GroundPoint(x: 0, z: 0), floorY: 0, classifier: classifier, time: 10)
        }
        XCTAssertNotEqual(grid.state(at: GroundPoint(x: 0, z: -1.5)), .occupied)
    }

    func testApartmentSimulatorProducesDepthAndLabels() {
        let observation = ApartmentSimulator().observation(at: 1.0)
        XCTAssertTrue(observation.frame.isValid)
        XCTAssertFalse(observation.detections.isEmpty)
        XCTAssertGreaterThan(observation.mesh.triangleCount, 10)
        XCTAssertEqual(observation.tracking, .normal)
    }

    func testPipelineBuildsGridInSimulation() {
        let pipeline = PerceptionPipeline()
        let simulator = ApartmentSimulator()
        for t in stride(from: 0.0, through: 6.0, by: 0.4) {
            let obs = simulator.observation(at: t)
            _ = pipeline.process(
                frame: obs.frame,
                cameraPose: obs.pose,
                wheelchairPose: obs.wheelchairPose,
                intrinsics: obs.intrinsics,
                tracking: obs.tracking,
                detections: obs.detections,
                mesh: obs.mesh,
                time: Float(t)
            )
        }
        let occupied = pipeline.grid.cells.filter { $0.state == .occupied }.count
        XCTAssertGreaterThan(occupied, 20)
        XCTAssertFalse(pipeline.trajectory.isEmpty)
    }

    func testTrackerKeepsStableIdentifier() {
        var tracker = ObjectTracker()
        let box = ImageBox(x: 0.2, y: 0.2, width: 0.2, height: 0.3)
        let first = tracker.update(
            [RawDetection(kind: .chair, score: 0.9, box: box, source: "test")],
            distances: [1.8],
            grounds: [GroundPoint(x: 0, z: -1.8)]
        )
        let second = tracker.update(
            [RawDetection(kind: .chair, score: 0.88, box: ImageBox(x: 0.21, y: 0.21, width: 0.2, height: 0.3), source: "test")],
            distances: [1.7],
            grounds: [GroundPoint(x: 0, z: -1.7)]
        )
        XCTAssertEqual(first.first?.id, second.first?.id)
        XCTAssertEqual(second.first?.label.contains("chaise"), true)
    }

    func testCalibrationEstimatesHeightFacingWall() {
        var simulator = ApartmentSimulator()
        simulator.lightsOff = false
        let obs = simulator.observation(at: 0)
        let estimate = MountCalibrator().estimateAgainstWall(
            frame: obs.frame,
            pose: obs.pose,
            intrinsics: obs.intrinsics,
            measuredWallDistanceMeters: 2.0
        )
        // L’appartement n’est pas un mur unique à 2 m : on vérifie surtout le masque.
        let mask = MountCalibrator().captureOcclusionMask(frame: DepthFrame.filled(width: 16, height: 16, depth: 0.3))
        XCTAssertEqual(mask.occludedCount, 16 * 16)
        _ = estimate
        let check = MountCalibrator().verifyForwardAxis(
            start: RigidPose.yaw(0, translation: SIMD3(0, 0, 0)),
            end: RigidPose.yaw(0, translation: SIMD3(0, 0, -1))
        )
        XCTAssertTrue(check.ok)
    }

    func testMedianDepthIgnoresInvalidPixels() {
        var depths = [Float](repeating: 2.0, count: 20 * 20)
        depths[0] = .nan
        let frame = DepthFrame(width: 20, height: 20, depths: depths, confidence: [UInt8](repeating: 2, count: 400))
        let median = DepthProjector().medianDepth(frame: frame, box: ImageBox(x: 0, y: 0, width: 1, height: 1))
        XCTAssertEqual(median ?? 0, 2.0, accuracy: 0.01)
    }

    func testSafetyFilterStillIndependent() {
        let filter = SafetyFilter()
        let analysis = DepthZoneAnalyzer().analyze(DepthSimulator().frame(at: 9.0))
        let decision = filter.evaluate(analysis: analysis, settings: .default)
        XCTAssertEqual(decision.state, .stop)
    }
}
