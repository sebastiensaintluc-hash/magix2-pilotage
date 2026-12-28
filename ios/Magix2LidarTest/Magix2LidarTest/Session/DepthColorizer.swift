import CoreGraphics
import Foundation
import UIKit

enum DepthColorizer {
    static func makeImage(from frame: DepthFrame, settings: SafetySettings) -> UIImage? {
        guard frame.isValid else { return nil }
        let settings = settings.sanitized()
        let width = frame.width
        let height = frame.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)

        for y in 0..<height {
            for x in 0..<width {
                let depth = frame.depth(x: x, y: y)
                let color = color(for: depth, settings: settings)
                let i = (y * width + x) * 4
                pixels[i] = color.r
                pixels[i + 1] = color.g
                pixels[i + 2] = color.b
                pixels[i + 3] = color.a
            }
        }

        let data = Data(pixels)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        guard let cgImage = CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        ) else { return nil }

        return UIImage(cgImage: cgImage)
    }

    private static func color(for depth: Float, settings: SafetySettings) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        guard depth.isFinite, depth > 0.05, depth < 8 else {
            return (0, 0, 0, 0)
        }
        if depth < settings.stopDistanceMeters {
            return (220, 32, 32, 210)
        }
        if depth < settings.slowDistanceMeters {
            return (235, 140, 20, 200)
        }
        return (36, 170, 72, 180)
    }
}
