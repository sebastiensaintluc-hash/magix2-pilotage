import XCTest
@testable import Magix2Safety

final class SafetyFilterTests: XCTestCase {
    func testStopWhenNearestIsBelowStopThreshold() {
        let filter = SafetyFilter()
        let decision = filter.evaluate(analysis: analysis(nearest: 0.50), settings: .default)
        XCTAssertEqual(decision.state, .stop)
        XCTAssertEqual(decision.speedFactor, 0, accuracy: 0.0001)
    }

    func testSlowWhenNearestIsBetweenThresholds() {
        let filter = SafetyFilter()
        // Sortir de l’état initial STOP exige de dépasser STOP + hystérésis.
        _ = filter.evaluate(analysis: analysis(nearest: 2.00), settings: .default)
        let decision = filter.evaluate(analysis: analysis(nearest: 1.20), settings: .default)
        XCTAssertEqual(decision.state, .ralentir)
        XCTAssertEqual(decision.speedFactor, 0.5, accuracy: 0.02)
    }

    func testFreeWhenNearestIsBeyondSlowThreshold() {
        let filter = SafetyFilter()
        let decision = filter.evaluate(analysis: analysis(nearest: 2.10), settings: .default)
        XCTAssertEqual(decision.state, .libre)
        XCTAssertEqual(decision.speedFactor, 1, accuracy: 0.0001)
    }

    func testSpeedRampIsProportionalInsideSlowBand() {
        let filter = SafetyFilter()
        let settings = SafetySettings.default
        XCTAssertEqual(filter.speedFactor(distance: 0.80, settings: settings, state: .ralentir), 0, accuracy: 0.001)
        XCTAssertEqual(filter.speedFactor(distance: 1.20, settings: settings, state: .ralentir), 0.5, accuracy: 0.001)
        XCTAssertEqual(filter.speedFactor(distance: 1.60, settings: settings, state: .ralentir), 1, accuracy: 0.001)
        XCTAssertEqual(filter.speedFactor(distance: 0.40, settings: settings, state: .stop), 0, accuracy: 0.001)
        XCTAssertEqual(filter.speedFactor(distance: 3.00, settings: settings, state: .libre), 1, accuracy: 0.001)
    }

    func testHysteresisPreventsFlickerAroundStop() {
        let filter = SafetyFilter()
        let settings = SafetySettings.default

        var decision = filter.evaluate(analysis: analysis(nearest: 0.70), settings: settings)
        XCTAssertEqual(decision.state, .stop)

        // 0,84 m est au-dessus de 0,80 m mais encore dans la marge de 8 cm.
        decision = filter.evaluate(analysis: analysis(nearest: 0.84), settings: settings)
        XCTAssertEqual(decision.state, .stop)

        decision = filter.evaluate(analysis: analysis(nearest: 0.90), settings: settings)
        XCTAssertEqual(decision.state, .ralentir)

        // Revenir sous 0,80 m repasse immédiatement en STOP.
        decision = filter.evaluate(analysis: analysis(nearest: 0.79), settings: settings)
        XCTAssertEqual(decision.state, .stop)
    }

    func testHysteresisAroundSlowThreshold() {
        let filter = SafetyFilter()
        let settings = SafetySettings.default

        _ = filter.evaluate(analysis: analysis(nearest: 2.00), settings: settings)
        var decision = filter.evaluate(analysis: analysis(nearest: 1.50), settings: settings)
        XCTAssertEqual(decision.state, .ralentir)

        // 1,64 m dépasse 1,60 m mais reste sous 1,60 + 0,08.
        decision = filter.evaluate(analysis: analysis(nearest: 1.64), settings: settings)
        XCTAssertEqual(decision.state, .ralentir)

        decision = filter.evaluate(analysis: analysis(nearest: 1.70), settings: settings)
        XCTAssertEqual(decision.state, .libre)
    }

    func testMissingCentreForcesStop() {
        let filter = SafetyFilter()
        let analysis = ZoneAnalysis(
            gauche: CorridorReading(corridor: .gauche, distanceMeters: 2.0, validSampleCount: 40),
            centre: CorridorReading(corridor: .centre, distanceMeters: nil, validSampleCount: 2),
            droite: CorridorReading(corridor: .droite, distanceMeters: 2.2, validSampleCount: 40),
            nearestMeters: 2.0,
            nearestCorridor: .gauche,
            clearestCorridor: .droite
        )
        let decision = filter.evaluate(analysis: analysis, settings: .default)
        XCTAssertEqual(decision.state, .stop)
        XCTAssertEqual(decision.speedFactor, 0, accuracy: 0.0001)
    }

    func testClearestCorridorIsExposed() {
        let filter = SafetyFilter()
        let analysis = ZoneAnalysis(
            gauche: CorridorReading(corridor: .gauche, distanceMeters: 2.4, validSampleCount: 40),
            centre: CorridorReading(corridor: .centre, distanceMeters: 1.1, validSampleCount: 40),
            droite: CorridorReading(corridor: .droite, distanceMeters: 1.8, validSampleCount: 40),
            nearestMeters: 1.1,
            nearestCorridor: .centre,
            clearestCorridor: .gauche
        )
        _ = filter.evaluate(analysis: analysis, settings: .default)
        let decision = filter.evaluate(analysis: analysis, settings: .default)
        XCTAssertEqual(decision.analysis.clearestCorridor, .gauche)
        XCTAssertEqual(decision.state, .ralentir)
    }

    private func analysis(nearest: Float) -> ZoneAnalysis {
        ZoneAnalysis(
            gauche: CorridorReading(corridor: .gauche, distanceMeters: nearest + 0.3, validSampleCount: 40),
            centre: CorridorReading(corridor: .centre, distanceMeters: nearest, validSampleCount: 40),
            droite: CorridorReading(corridor: .droite, distanceMeters: nearest + 0.4, validSampleCount: 40),
            nearestMeters: nearest,
            nearestCorridor: .centre,
            clearestCorridor: .droite
        )
    }
}
