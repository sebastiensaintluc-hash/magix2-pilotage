import XCTest
@testable import Magix2Recording
@testable import Magix2Perception
@testable import Magix2Safety

final class RecordingTests: XCTestCase {
    func testRecordAndReplayKeepsIncreasingTimestamps() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let recorder = SessionRecorder()
        let manifest = SessionManifest(device: "simulateur", profile: "Magix II", calibration: .defaultMagix)
        let dir = try recorder.start(root: root, manifest: manifest)
        let simulator = ApartmentSimulator(width: 32, height: 32)
        for i in 0..<5 {
            let obs = simulator.observation(at: Double(i) * 0.1)
            try recorder.append(
                frame: obs.frame,
                timestamp: Double(i) * 0.1,
                cameraPose: obs.pose,
                wheelchairPose: obs.wheelchairPose,
                tracking: obs.tracking,
                safety: .libre,
                intrinsics: obs.intrinsics,
                detections: []
            )
        }
        recorder.stop()
        let frames = try SessionReplay().loadFrames(from: dir)
        XCTAssertEqual(frames.count, 5)
        XCTAssertTrue(frames[0].1.isValid)
        for i in 1..<frames.count {
            XCTAssertGreaterThan(frames[i].0.timestamp, frames[i - 1].0.timestamp)
        }
        let manifestData = try Data(contentsOf: dir.appendingPathComponent("manifest.json"))
        XCTAssertFalse(manifestData.isEmpty)
    }
}
