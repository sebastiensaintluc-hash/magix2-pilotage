import CoreML
import CoreVideo
import Foundation
#if canImport(Magix2Perception)
import Magix2Perception
#endif
import Vision

/// Détecteur YOLOX-Nano embarqué + personnes Vision. Aucun téléchargement.
final class ObjectDetectionService {
    private var model: VNCoreMLModel?
    private(set) var isReady = false
    private(set) var status = "Détecteur en cours de chargement"

    init() {
        loadModel()
    }

    func detect(pixelBuffer: CVPixelBuffer) -> [RawDetection] {
        var results: [RawDetection] = []
        results.append(contentsOf: detectPeople(pixelBuffer: pixelBuffer))
        results.append(contentsOf: detectObjects(pixelBuffer: pixelBuffer))
        return results
    }

    private func loadModel() {
        let bundles = [
            Bundle.main.url(forResource: "YOLOXNano", withExtension: "mlmodelc"),
            Bundle.main.url(forResource: "YOLOXNano", withExtension: "mlpackage")
        ].compactMap { $0 }
        guard let url = bundles.first else {
            status = "Modèle YOLOX absent du bundle"
            return
        }
        do {
            let compiled: URL
            if url.pathExtension == "mlmodelc" {
                compiled = url
            } else {
                compiled = try MLModel.compileModel(at: url)
            }
            let configuration = MLModelConfiguration()
            configuration.computeUnits = .all
            let ml = try MLModel(contentsOf: compiled, configuration: configuration)
            model = try VNCoreMLModel(for: ml)
            isReady = true
            status = "YOLOX-Nano prêt (Apache 2.0)"
        } catch {
            status = "Détecteur indisponible : \(error.localizedDescription)"
        }
    }

    private func detectObjects(pixelBuffer: CVPixelBuffer) -> [RawDetection] {
        guard let model else { return [] }
        let request = VNCoreMLRequest(model: model)
        request.imageCropAndScaleOption = .scaleFill
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }
        guard let observation = request.results?.first as? VNCoreMLFeatureValueObservation,
              let array = observation.featureValue.multiArrayValue else {
            return []
        }
        let rows = array.shape.count >= 2 ? array.shape[array.shape.count - 2].intValue : 3549
        var values = [Float](repeating: 0, count: array.count)
        for i in 0..<array.count {
            values[i] = array[i].floatValue
        }
        return YOLOXDecoder.decode(values: values, rows: rows)
    }

    private func detectPeople(pixelBuffer: CVPixelBuffer) -> [RawDetection] {
        let request = VNDetectHumanRectanglesRequest()
        request.upperBodyOnly = false
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        try? handler.perform([request])
        let observations = request.results ?? []
        return observations.map { obs in
            let box = obs.boundingBox
            // Vision : origine en bas à gauche. On convertit vers origine haut-gauche.
            let imageBox = ImageBox(
                x: Float(box.origin.x),
                y: Float(1 - box.origin.y - box.height),
                width: Float(box.width),
                height: Float(box.height)
            )
            return RawDetection(kind: .person, score: obs.confidence, box: imageBox, source: "vision-person")
        }
    }
}
