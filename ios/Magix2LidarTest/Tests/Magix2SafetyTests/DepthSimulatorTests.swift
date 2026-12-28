import XCTest
@testable import Magix2Safety

final class DepthSimulatorTests: XCTestCase {
    func testSimulatorProducesValidPortraitFrame() {
        let frame = DepthSimulator().frame(at: 0)
        XCTAssertTrue(frame.isValid)
        XCTAssertEqual(frame.width, 192)
        XCTAssertEqual(frame.height, 256)
        XCTAssertEqual(frame.confidence?.count, 192 * 256)
    }

    func testSimulatorCycleCrossesSafetyStates() {
        let simulator = DepthSimulator()
        let analyzer = DepthZoneAnalyzer()
        let filter = SafetyFilter()
        let settings = SafetySettings.default

        let far = filter.evaluate(analysis: analyzer.analyze(simulator.frame(at: 1.0)), settings: settings)
        let mid = filter.evaluate(analysis: analyzer.analyze(simulator.frame(at: 6.5)), settings: settings)
        let near = filter.evaluate(analysis: analyzer.analyze(simulator.frame(at: 9.0)), settings: settings)

        XCTAssertEqual(far.state, .libre)
        XCTAssertTrue(mid.state == .ralentir || mid.state == .libre)
        XCTAssertEqual(near.state, .stop)
        XCTAssertNotNil(far.analysis.centre.distanceMeters)
    }
}
