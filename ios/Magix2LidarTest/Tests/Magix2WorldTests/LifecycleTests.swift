import XCTest
@testable import Magix2World
@testable import Magix2Perception

final class LifecycleTests: XCTestCase {
    func testDriveWithoutWorldMapDoesNotRelocateOrLoadSavedGrid() {
        var life = MapLifecycle()
        life.startDrive(activeMapHasWorldMap: false)
        XCTAssertEqual(life.phase, .drivingFresh)
        XCTAssertFalse(life.shouldLoadWorldMap)
        XCTAssertFalse(life.shouldLoadSavedContents)
        XCTAssertTrue(life.shouldResetGridForNewSession)
    }

    func testDriveWithWorldMapWaitsForRelocalization() {
        var life = MapLifecycle()
        life.startDrive(activeMapHasWorldMap: true)
        XCTAssertEqual(life.phase, .relocating)
        XCTAssertTrue(life.shouldLoadWorldMap)
        XCTAssertFalse(life.shouldLoadSavedContents)
        life.markRelocated()
        XCTAssertTrue(life.shouldLoadSavedContents)
    }

    func testNewMappingDoesNotLoadPreviousMap() {
        var life = MapLifecycle()
        life.startDrive(activeMapHasWorldMap: true)
        life.markRelocated()
        life.startMapping()
        XCTAssertEqual(life.phase, .mapping)
        XCTAssertFalse(life.shouldLoadWorldMap)
        XCTAssertFalse(life.shouldLoadSavedContents)
    }

    func testTimeoutFreezesAndDoesNotReloadPlaces() {
        var life = MapLifecycle()
        life.startDrive(activeMapHasWorldMap: true)
        life.markRelocFailed()
        XCTAssertEqual(life.phase, .relocFailed)
        XCTAssertTrue(life.relocFrozen)
        XCTAssertFalse(life.placesAreReliable)
        life.markRelocated()
        XCTAssertEqual(life.phase, .relocFailed)
        let relocalizer = Relocalizer(timeoutSeconds: 20)
        XCTAssertEqual(relocalizer.evaluate(elapsed: 21, tracking: .normal, mapped: true), .failed)
    }

    func testCompactGridRoundTripAndReasonableSize() throws {
        var grid = OccupancyGrid()
        grid.markOccupied(GroundPoint(x: 0, z: 0), time: 1)
        grid.markOccupied(GroundPoint(x: 0, z: 0), time: 2)
        grid.markOccupied(GroundPoint(x: 0, z: 0), time: 3)
        let data = try JSONEncoder().encode(grid)
        XCTAssertLessThan(data.count, 2_000_000)
        let loaded = try JSONDecoder().decode(OccupancyGrid.self, from: data)
        XCTAssertEqual(loaded.state(at: GroundPoint(x: 0, z: 0)), .occupied)
        XCTAssertEqual(loaded.width, grid.width)
    }

    func testGridExpandsAroundOriginInEveryDirection() {
        var grid = OccupancyGrid()
        grid.ensureContains(GroundPoint(x: 12, z: 0))
        grid.ensureContains(GroundPoint(x: -12, z: 0))
        grid.ensureContains(GroundPoint(x: 0, z: 12))
        grid.ensureContains(GroundPoint(x: 0, z: -12))
        XCTAssertNotNil(grid.index(x: grid.cellCoord(for: GroundPoint(x: 12, z: 0)).x, z: grid.cellCoord(for: GroundPoint(x: 12, z: 0)).z))
        XCTAssertEqual(grid.state(at: GroundPoint(x: -12, z: 0)), .unknown)
        XCTAssertGreaterThan(grid.width, 320)
        XCTAssertGreaterThan(grid.height, 320)
    }
}
