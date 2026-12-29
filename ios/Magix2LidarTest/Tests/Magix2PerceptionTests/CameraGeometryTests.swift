import XCTest
import simd
@testable import Magix2Perception
@testable import Magix2Safety

final class CameraGeometryTests: XCTestCase {
    func testPortraitCenterPixelMatchesSensorCenterRay() {
        let sensor = CameraIntrinsics(fx: 100, fy: 120, cx: 96, cy: 64, width: 192, height: 128)
        // Centre capteur (96, 64) devient, après rotation horaire, (128-1-64, 96) = (63, 96)
        let camera = CameraGeometry.unprojectOriented(
            x: 63,
            y: 96,
            depth: 2,
            sensorIntrinsics: sensor,
            orientation: .portrait
        )
        XCTAssertEqual(camera.x, 0, accuracy: 0.02)
        XCTAssertEqual(camera.y, 0, accuracy: 0.02)
        XCTAssertEqual(camera.z, -2, accuracy: 0.001)
    }

    func testLandscapeLeftInvertsBothAxes() {
        let sensor = CameraIntrinsics(fx: 80, fy: 80, cx: 50, cy: 40, width: 100, height: 80)
        let mapped = CameraGeometry.sensorPixel(
            orientedX: 10,
            orientedY: 8,
            orientation: .landscapeLeft,
            sensorWidth: 100,
            sensorHeight: 80
        )
        XCTAssertEqual(mapped.x, 89, accuracy: 0.01)
        XCTAssertEqual(mapped.y, 71, accuracy: 0.01)
    }

    func testOrientedProjectionUsesSensorIntrinsicsNotSwappedOnes() {
        // Capteur 4×2, profondeur 1 m au pixel capteur (3, 0), coin haut-droit.
        var depths = [Float](repeating: 4, count: 8)
        depths[3] = 1
        let sensorFrame = DepthFrame(width: 4, height: 2, depths: depths, confidence: [UInt8](repeating: 2, count: 8))
        let oriented = sensorFrame.rotatedClockwise90()
        // (3,0) -> nx = 2-1-0 = 1, ny = 3. Image orientée 2×4, pixel (1, 3).
        XCTAssertEqual(oriented.depth(x: 1, y: 3), 1, accuracy: 0.001)

        let sensor = CameraIntrinsics(fx: 2, fy: 2, cx: 1.5, cy: 0.5, width: 4, height: 2)
        let pose = RigidPose.yaw(0, translation: .zero)
        let samples = DepthProjector().project(
            frame: oriented,
            pose: pose,
            intrinsics: sensor,
            sampleStride: 1,
            orientation: .portrait
        )
        let hit = samples.first { abs($0.depth - 1) < 0.01 }
        XCTAssertNotNil(hit)
        // Pixel capteur (3, 0) : X = (3-1.5)/2 = 0.75, Y = -(0-0.5)/2 = 0.25
        XCTAssertEqual(hit!.camera.x, 0.75, accuracy: 0.05)
        XCTAssertEqual(hit!.camera.y, 0.25, accuracy: 0.05)
        XCTAssertEqual(hit!.world.z, -1, accuracy: 0.05)
    }

    func testWheelchairPoseAppliesMountOffsets() {
        let camera = RigidPose.yaw(0, translation: SIMD3(1, 1.05, 2))
        var calibration = MountCalibration.defaultMagix
        calibration.forwardOffsetMeters = 0.20
        calibration.lateralOffsetMeters = 0.10
        calibration.yawOffsetRadians = 0
        let chair = CameraGeometry.wheelchairPose(camera: camera, calibration: calibration, floorY: 0)
        // yaw 0 regarde −Z, donc reculer de 0,20 m augmente Z.
        XCTAssertEqual(chair.translation.x, 0.90, accuracy: 0.001)
        XCTAssertEqual(chair.translation.z, 2.20, accuracy: 0.001)
        XCTAssertEqual(chair.translation.y, 0, accuracy: 0.001)
    }

    func testPortraitBoxMapsBackToSensor() {
        let box = ImageBox(x: 0.1, y: 0.2, width: 0.2, height: 0.3)
        let sensor = CameraGeometry.sensorBox(box, orientation: .portrait)
        XCTAssertGreaterThan(sensor.width, 0)
        XCTAssertGreaterThan(sensor.height, 0)
        XCTAssertEqual(sensor.x, 0.2, accuracy: 0.001)
        XCTAssertEqual(sensor.y, 0.7, accuracy: 0.001)
        XCTAssertEqual(sensor.width, 0.3, accuracy: 0.001)
        XCTAssertEqual(sensor.height, 0.2, accuracy: 0.001)
    }
}
