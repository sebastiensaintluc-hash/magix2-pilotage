import XCTest
@testable import Magix2Safety

final class DepthZoneAnalyzerTests: XCTestCase {
    private let width = 90
    private let height = 60

    func testThreeCorridorsReportIndependentDistances() {
        var depths = [Float](repeating: 2.5, count: width * height)
        paintCorridor(&depths, corridor: 0, depth: 1.10)
        paintCorridor(&depths, corridor: 1, depth: 0.70)
        paintCorridor(&depths, corridor: 2, depth: 1.90)

        let frame = DepthFrame(
            width: width,
            height: height,
            depths: depths,
            confidence: [UInt8](repeating: 2, count: width * height)
        )
        let analysis = DepthZoneAnalyzer().analyze(frame)

        XCTAssertEqual(analysis.gauche.distanceMeters ?? -1, 1.10, accuracy: 0.001)
        XCTAssertEqual(analysis.centre.distanceMeters ?? -1, 0.70, accuracy: 0.001)
        XCTAssertEqual(analysis.droite.distanceMeters ?? -1, 1.90, accuracy: 0.001)
        XCTAssertEqual(analysis.nearestCorridor, .centre)
        XCTAssertEqual(analysis.clearestCorridor, .droite)
        XCTAssertEqual(analysis.centre.distanceCentimeters, 70)
    }

    func testNaNAndNonFiniteSamplesAreIgnored() {
        var depths = [Float](repeating: 1.50, count: width * height)
        for i in stride(from: 0, to: depths.count, by: 3) {
            depths[i] = .nan
        }
        depths[10] = .infinity
        depths[11] = -.infinity
        depths[12] = 0

        let frame = DepthFrame(width: width, height: height, depths: depths, confidence: nil)
        let analysis = DepthZoneAnalyzer().analyze(frame)

        XCTAssertEqual(analysis.centre.distanceMeters ?? -1, 1.50, accuracy: 0.001)
        XCTAssertGreaterThan(analysis.centre.validSampleCount, 24)
    }

    func testLowConfidenceSamplesAreRejected() {
        var depths = [Float](repeating: 2.00, count: width * height)
        var confidence = [UInt8](repeating: 2, count: width * height)

        // Tout le centre est à 0,40 m mais avec une confiance faible : il doit être ignoré.
        let third = width / 3
        let yStart = Int(Float(height) * SafetySettings.default.roiTopFraction)
        let yEnd = Int(Float(height) * SafetySettings.default.roiBottomFraction)
        for y in yStart..<yEnd {
            for x in third..<(third * 2) {
                depths[y * width + x] = 0.40
                confidence[y * width + x] = 0
            }
        }
        // Quelques pixels centraux fiables restent à 2,00 m.
        for y in yStart..<(yStart + 8) {
            for x in third..<(third + 8) {
                depths[y * width + x] = 2.00
                confidence[y * width + x] = 2
            }
        }

        let frame = DepthFrame(width: width, height: height, depths: depths, confidence: confidence)
        var settings = SafetySettings.default
        settings.minValidSamples = 16
        let analysis = DepthZoneAnalyzer(settings: settings).analyze(frame)

        XCTAssertEqual(analysis.centre.distanceMeters ?? -1, 2.00, accuracy: 0.001)
    }

    func testPercentileIgnoresASingleNoisyNearPixel() {
        var depths = [Float](repeating: 2.00, count: width * height)
        let third = width / 3
        let y = height / 2
        depths[y * width + third + 2] = 0.12

        let frame = DepthFrame(
            width: width,
            height: height,
            depths: depths,
            confidence: [UInt8](repeating: 2, count: width * height)
        )
        let analysis = DepthZoneAnalyzer().analyze(frame)

        XCTAssertEqual(analysis.centre.distanceMeters ?? -1, 2.00, accuracy: 0.001)
        XCTAssertGreaterThan(analysis.centre.distanceMeters ?? 0, 1.60)
    }

    func testInsufficientSamplesYieldNilDistance() {
        let depths = [Float](repeating: .nan, count: width * height)
        let frame = DepthFrame(width: width, height: height, depths: depths, confidence: nil)
        let analysis = DepthZoneAnalyzer().analyze(frame)

        XCTAssertNil(analysis.gauche.distanceMeters)
        XCTAssertNil(analysis.centre.distanceMeters)
        XCTAssertNil(analysis.droite.distanceMeters)
        XCTAssertNil(analysis.nearestMeters)
    }

    func testROIIgnoresSkyAndVeryNearFloor() {
        var depths = [Float](repeating: 2.20, count: width * height)
        // Ciel très proche (ne doit pas compter) et sol très proche.
        for y in 0..<Int(Float(height) * 0.20) {
            for x in 0..<width {
                depths[y * width + x] = 0.20
            }
        }
        for y in Int(Float(height) * 0.85)..<height {
            for x in 0..<width {
                depths[y * width + x] = 0.25
            }
        }

        let frame = DepthFrame(
            width: width,
            height: height,
            depths: depths,
            confidence: [UInt8](repeating: 2, count: width * height)
        )
        let analysis = DepthZoneAnalyzer().analyze(frame)
        XCTAssertEqual(analysis.centre.distanceMeters ?? -1, 2.20, accuracy: 0.001)
    }

    func testClockwiseRotationSwapsDimensions() {
        let frame = DepthFrame.filled(width: 4, height: 2, depth: 1.0)
        let rotated = frame.rotatedClockwise90()
        XCTAssertEqual(rotated.width, 2)
        XCTAssertEqual(rotated.height, 4)
        XCTAssertTrue(rotated.isValid)
    }

    func testCounterClockwiseAndHalfTurnRotationsPreserveSamples() {
        var depths = [Float](repeating: 1.0, count: 6)
        depths[0] = 0.42
        let frame = DepthFrame(width: 3, height: 2, depths: depths, confidence: [2, 2, 2, 2, 2, 2])

        let counterClockwise = frame.rotatedCounterClockwise90()
        XCTAssertEqual(counterClockwise.width, 2)
        XCTAssertEqual(counterClockwise.height, 3)
        XCTAssertEqual(counterClockwise.depth(x: 0, y: 2), 0.42, accuracy: 0.0001)
        XCTAssertTrue(counterClockwise.isValid)

        let halfTurn = frame.rotated180()
        XCTAssertEqual(halfTurn.width, 3)
        XCTAssertEqual(halfTurn.height, 2)
        XCTAssertEqual(halfTurn.depth(x: 2, y: 1), 0.42, accuracy: 0.0001)
        XCTAssertTrue(halfTurn.isValid)
    }

    private func paintCorridor(_ depths: inout [Float], corridor: Int, depth: Float) {
        let third = width / 3
        let xStart = corridor * third
        let xEnd = corridor == 2 ? width : (corridor + 1) * third
        for y in 0..<height {
            for x in xStart..<xEnd {
                depths[y * width + x] = depth
            }
        }
    }
}
