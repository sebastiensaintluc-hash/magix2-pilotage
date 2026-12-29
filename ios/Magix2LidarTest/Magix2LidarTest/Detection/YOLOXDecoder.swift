import Foundation
#if canImport(Magix2Perception)
import Magix2Perception
#endif

enum YOLOXDecoder {
    static let coco: [String] = [
        "person", "bicycle", "car", "motorcycle", "airplane", "bus", "train", "truck", "boat",
        "traffic light", "fire hydrant", "stop sign", "parking meter", "bench", "bird", "cat",
        "dog", "horse", "sheep", "cow", "elephant", "bear", "zebra", "giraffe", "backpack",
        "umbrella", "handbag", "tie", "suitcase", "frisbee", "skis", "snowboard", "sports ball",
        "kite", "baseball bat", "baseball glove", "skateboard", "surfboard", "tennis racket",
        "bottle", "wine glass", "cup", "fork", "knife", "spoon", "bowl", "banana", "apple",
        "sandwich", "orange", "broccoli", "carrot", "hot dog", "pizza", "donut", "cake", "chair",
        "couch", "potted plant", "bed", "dining table", "toilet", "tv", "laptop", "mouse",
        "remote", "keyboard", "cell phone", "microwave", "oven", "toaster", "sink",
        "refrigerator", "book", "clock", "vase", "scissors", "teddy bear", "hair drier", "toothbrush"
    ]

    static func decode(
        values: [Float],
        rows: Int,
        scoreThreshold: Float = 0.35,
        iouThreshold: Float = 0.45,
        inputSize: Float = 416
    ) -> [RawDetection] {
        guard rows > 0, values.count >= rows * 85 else { return [] }
        var candidates: [(RawDetection, Float)] = []
        for row in 0..<rows {
            let base = row * 85
            let objectness = values[base + 4]
            var bestClass = 0
            var bestScore: Float = 0
            for c in 0..<80 {
                let score = objectness * values[base + 5 + c]
                if score > bestScore {
                    bestScore = score
                    bestClass = c
                }
            }
            guard bestScore >= scoreThreshold else { continue }
            guard let kind = ObjectKind.fromCOCO(coco[bestClass]) else { continue }
            let cx = values[base]
            let cy = values[base + 1]
            let w = values[base + 2]
            let h = values[base + 3]
            let box = ImageBox(
                x: max(0, (cx - w * 0.5) / inputSize),
                y: max(0, (cy - h * 0.5) / inputSize),
                width: min(1, w / inputSize),
                height: min(1, h / inputSize)
            )
            candidates.append((RawDetection(kind: kind, score: bestScore, box: box, source: "yolox-nano"), bestScore))
        }
        candidates.sort { $0.1 > $1.1 }
        var kept: [RawDetection] = []
        for candidate in candidates {
            if kept.contains(where: { $0.kind == candidate.0.kind && $0.box.iou(with: candidate.0.box) > iouThreshold }) {
                continue
            }
            kept.append(candidate.0)
            if kept.count >= 20 { break }
        }
        return kept
    }
}
