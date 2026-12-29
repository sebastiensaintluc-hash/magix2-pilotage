import Foundation
#if canImport(Magix2Perception)
import Magix2Perception
#endif
#if canImport(Magix2Safety)
import Magix2Safety
#endif

public struct SessionManifest: Codable, Equatable, Sendable {
    public var formatVersion: Int
    public var device: String
    public var profile: String
    public var calibration: MountCalibration
    public var startedAt: Date
    public var notes: String

    public init(
        formatVersion: Int = 1,
        device: String,
        profile: String,
        calibration: MountCalibration,
        startedAt: Date = Date(),
        notes: String = "Session Magix2, aucune commande fauteuil."
    ) {
        self.formatVersion = formatVersion
        self.device = device
        self.profile = profile
        self.calibration = calibration
        self.startedAt = startedAt
        self.notes = notes
    }
}

public struct SessionFrameRecord: Codable, Equatable, Sendable {
    public var index: Int
    public var timestamp: Double
    public var pose: [Float]
    public var wheelchair: [Float]
    public var tracking: String
    public var safety: String
    public var fx: Float
    public var fy: Float
    public var cx: Float
    public var cy: Float
    public var width: Int
    public var height: Int
    public var detections: [String]
}

/// Journal de session local, exportable vers le Mac.
public final class SessionRecorder: @unchecked Sendable {
    public private(set) var directory: URL?
    public private(set) var isRecording = false
    public private(set) var frameCount = 0
    private var handle: FileHandle?
    private let encoder = JSONEncoder()

    public init() {
        encoder.dateEncodingStrategy = .iso8601
    }

    public func start(root: URL, manifest: SessionManifest) throws -> URL {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        let name = "session-" + formatter.string(from: manifest.startedAt).replacingOccurrences(of: ":", with: "")
        let dir = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("depth"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("confidence"), withIntermediateDirectories: true)
        let data = try encoder.encode(manifest)
        try data.write(to: dir.appendingPathComponent("manifest.json"))
        let framesURL = dir.appendingPathComponent("frames.jsonl")
        FileManager.default.createFile(atPath: framesURL.path, contents: nil)
        handle = try FileHandle(forWritingTo: framesURL)
        directory = dir
        isRecording = true
        frameCount = 0
        exclude(dir)
        return dir
    }

    public func append(
        frame: DepthFrame,
        timestamp: Double,
        cameraPose: RigidPose,
        wheelchairPose: RigidPose,
        tracking: TrackingQuality,
        safety: SafetyState,
        intrinsics: CameraIntrinsics,
        detections: [TrackedObject]
    ) throws {
        guard isRecording, let directory, let handle else { return }
        let index = frameCount
        try writeFloats(frame.depths, to: directory.appendingPathComponent("depth/\(index).f32"))
        if let confidence = frame.confidence {
            try Data(confidence).write(to: directory.appendingPathComponent("confidence/\(index).u8"))
        }
        let record = SessionFrameRecord(
            index: index,
            timestamp: timestamp,
            pose: poseArray(cameraPose),
            wheelchair: poseArray(wheelchairPose),
            tracking: tracking.rawValue,
            safety: safety.rawValue,
            fx: intrinsics.fx,
            fy: intrinsics.fy,
            cx: intrinsics.cx,
            cy: intrinsics.cy,
            width: frame.width,
            height: frame.height,
            detections: detections.map(\.label)
        )
        var line = try encoder.encode(record)
        line.append(contentsOf: [0x0A])
        try handle.write(contentsOf: line)
        frameCount += 1
    }

    public func stop() {
        try? handle?.close()
        handle = nil
        isRecording = false
    }

    private func poseArray(_ pose: RigidPose) -> [Float] {
        [pose.translation.x, pose.translation.y, pose.translation.z, pose.rotation.imag.x, pose.rotation.imag.y, pose.rotation.imag.z, pose.rotation.real]
    }

    private func writeFloats(_ values: [Float], to url: URL) throws {
        try values.withUnsafeBytes { buffer in
            try Data(buffer).write(to: url)
        }
    }

    private func exclude(_ url: URL) {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutable = url
        try? mutable.setResourceValues(values)
    }
}

public struct SessionReplay: Sendable {
    public init() {}

    public func loadFrames(from directory: URL) throws -> [(SessionFrameRecord, DepthFrame)] {
        let manifestURL = directory.appendingPathComponent("frames.jsonl")
        let text = try String(contentsOf: manifestURL, encoding: .utf8)
        let decoder = JSONDecoder()
        var result: [(SessionFrameRecord, DepthFrame)] = []
        for line in text.split(separator: "\n") where !line.isEmpty {
            let record = try decoder.decode(SessionFrameRecord.self, from: Data(line.utf8))
            let depthURL = directory.appendingPathComponent("depth/\(record.index).f32")
            let data = try Data(contentsOf: depthURL)
            let depths = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            var confidence: [UInt8]?
            let confURL = directory.appendingPathComponent("confidence/\(record.index).u8")
            if FileManager.default.fileExists(atPath: confURL.path) {
                confidence = Array(try Data(contentsOf: confURL))
            }
            let frame = DepthFrame(width: record.width, height: record.height, depths: depths, confidence: confidence)
            result.append((record, frame))
        }
        return result
    }
}
