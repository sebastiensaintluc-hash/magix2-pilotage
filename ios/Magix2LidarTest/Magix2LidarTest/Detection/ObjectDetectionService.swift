import CoreML
import CoreVideo
import Foundation
import ImageIO
#if canImport(Magix2Perception)
import Magix2Perception
#endif
import UIKit
import Vision

/// Détecteur YOLOX-Nano embarqué + personnes Vision. Aucun téléchargement.
final class ObjectDetectionService: @unchecked Sendable {
    private var model: MLModel?
    private(set) var isReady = false
    private(set) var status = "Détecteur en cours de chargement"
    private let queue = DispatchQueue(label: "fr.magix2.lidartest.detection")

    init() {
        loadModel()
    }

    func detect(
        pixelBuffer: CVPixelBuffer,
        orientation: CGImagePropertyOrientation,
        completion: @escaping ([RawDetection]) -> Void
    ) {
        queue.async {
            let results = self.detectSync(pixelBuffer: pixelBuffer, orientation: orientation)
            completion(results)
        }
    }

    func detectSync(pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation) -> [RawDetection] {
        var results = detectPeople(pixelBuffer: pixelBuffer, orientation: orientation)
        results.append(contentsOf: detectObjects(pixelBuffer: pixelBuffer, orientation: orientation))
        return results
    }

    private func loadModel() {
        guard let url = Bundle.main.url(forResource: "YOLOXNano", withExtension: "mlmodelc")
                ?? Bundle.main.url(forResource: "YOLOXNano", withExtension: "mlpackage") else {
            status = "Modèle YOLOX absent du bundle"
            return
        }
        do {
            let compiled = url.pathExtension == "mlmodelc" ? url : try MLModel.compileModel(at: url)
            let configuration = MLModelConfiguration()
            configuration.computeUnits = .all
            model = try MLModel(contentsOf: compiled, configuration: configuration)
            isReady = model != nil
            status = "YOLOX-Nano prêt (Apache 2.0)"
        } catch {
            status = "Détecteur indisponible : \(error.localizedDescription)"
        }
    }

    private func detectObjects(pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation) -> [RawDetection] {
        guard let model else { return [] }
        guard let upright = uprightImage(pixelBuffer: pixelBuffer, orientation: orientation) else { return [] }
        guard let letterboxed = letterbox(upright, size: 416) else { return [] }
        do {
            let input = try MLFeatureProviderImage(pixelBuffer: letterboxed.buffer)
            let output = try model.prediction(from: input)
            guard let array = output.featureValue(for: "detections")?.multiArrayValue else { return [] }
            let values = floats(from: array)
            let rows = array.shape.count >= 2 ? array.shape[array.shape.count - 2].intValue : 3549
            let decoded = YOLOXDecoder.decode(values: values, rows: rows)
            return decoded.map { detection in
                var copy = detection
                copy.box = letterboxed.unmap(detection.box)
                return copy
            }
        } catch {
            return []
        }
    }

    private func detectPeople(pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation) -> [RawDetection] {
        let request = VNDetectHumanRectanglesRequest()
        request.upperBodyOnly = false
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation, options: [:])
        try? handler.perform([request])
        return (request.results ?? []).map { obs in
            let box = obs.boundingBox
            let imageBox = ImageBox(
                x: Float(box.origin.x),
                y: Float(1 - box.origin.y - box.height),
                width: Float(box.width),
                height: Float(box.height)
            )
            return RawDetection(kind: .person, score: obs.confidence, box: imageBox, source: "vision-person")
        }
    }

    private func floats(from array: MLMultiArray) -> [Float] {
        let count = array.count
        var values = [Float](repeating: 0, count: count)
        if array.dataType == .float32 {
            let pointer = array.dataPointer.bindMemory(to: Float32.self, capacity: count)
            for i in 0..<count { values[i] = pointer[i] }
        } else {
            for i in 0..<count { values[i] = array[i].floatValue }
        }
        return values
    }

    private func uprightImage(pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation) -> CGImage? {
        let ci = CIImage(cvPixelBuffer: pixelBuffer).oriented(orientation)
        return CIContext(options: [.useSoftwareRenderer: false]).createCGImage(ci, from: ci.extent)
    }

    private struct Letterbox {
        var buffer: CVPixelBuffer
        var scale: Float
        var padX: Float
        var padY: Float
        var sourceWidth: Float
        var sourceHeight: Float

        func unmap(_ box: ImageBox) -> ImageBox {
            let x = (box.x * 416 - padX) / scale / sourceWidth
            let y = (box.y * 416 - padY) / scale / sourceHeight
            let w = (box.width * 416) / scale / sourceWidth
            let h = (box.height * 416) / scale / sourceHeight
            return ImageBox(
                x: min(max(x, 0), 1),
                y: min(max(y, 0), 1),
                width: min(max(w, 0), 1),
                height: min(max(h, 0), 1)
            )
        }
    }

    private func letterbox(_ image: CGImage, size: Int) -> Letterbox? {
        let sourceWidth = Float(image.width)
        let sourceHeight = Float(image.height)
        let scale = min(Float(size) / sourceWidth, Float(size) / sourceHeight)
        let drawnW = sourceWidth * scale
        let drawnH = sourceHeight * scale
        let padX = (Float(size) - drawnW) * 0.5
        let padY = (Float(size) - drawnH) * 0.5

        var buffer: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true
        ]
        CVPixelBufferCreate(kCFAllocatorDefault, size, size, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &buffer)
        guard let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        context.setFillColor(CGColor(red: 114 / 255, green: 114 / 255, blue: 114 / 255, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        context.draw(image, in: CGRect(x: CGFloat(padX), y: CGFloat(padY), width: CGFloat(drawnW), height: CGFloat(drawnH)))
        return Letterbox(
            buffer: buffer,
            scale: scale,
            padX: padX,
            padY: padY,
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight
        )
    }
}

private final class MLFeatureProviderImage: MLFeatureProvider {
    let pixelBuffer: CVPixelBuffer
    init(pixelBuffer: CVPixelBuffer) { self.pixelBuffer = pixelBuffer }
    var featureNames: Set<String> { ["image"] }
    func featureValue(for featureName: String) -> MLFeatureValue? {
        MLFeatureValue(pixelBuffer: pixelBuffer)
    }
}
