import ARKit
import CoreVideo
import Foundation
import UIKit

enum DepthBufferConverter {
    static func makeFrame(from depthData: ARDepthData, orientation: UIInterfaceOrientation) -> DepthFrame? {
        let depthMap = depthData.depthMap
        guard let depths = copyFloat32(depthMap) else { return nil }
        let confidence = depthData.confidenceMap.flatMap { copyUInt8($0) }
        let frame = DepthFrame(
            width: CVPixelBufferGetWidth(depthMap),
            height: CVPixelBufferGetHeight(depthMap),
            depths: depths,
            confidence: confidence
        )
        guard frame.isValid else { return nil }
        // Le buffer ARKit arrive toujours en paysage capteur ; on l’aligne sur l’écran.
        return oriented(frame, for: orientation)
    }

    static func oriented(_ frame: DepthFrame, for orientation: UIInterfaceOrientation) -> DepthFrame {
        switch orientation {
        case .portrait:
            return frame.rotatedClockwise90()
        case .portraitUpsideDown:
            return frame.rotatedCounterClockwise90()
        case .landscapeLeft:
            return frame.rotated180()
        case .landscapeRight:
            return frame
        default:
            return frame.rotatedClockwise90()
        }
    }

    private static func copyFloat32(_ buffer: CVPixelBuffer) -> [Float]? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }

        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }

        var values = [Float](repeating: .nan, count: width * height)
        for y in 0..<height {
            let row = base.advanced(by: y * bytesPerRow).assumingMemoryBound(to: Float32.self)
            for x in 0..<width {
                values[y * width + x] = row[x]
            }
        }
        return values
    }

    private static func copyUInt8(_ buffer: CVPixelBuffer) -> [UInt8]? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }

        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }

        var values = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            let row = base.advanced(by: y * bytesPerRow).assumingMemoryBound(to: UInt8.self)
            for x in 0..<width {
                values[y * width + x] = row[x]
            }
        }
        return values
    }
}
