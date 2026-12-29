import XCTest
@testable import Magix2World
@testable import Magix2Perception

final class WorldTests: XCTestCase {
    func testSaveLoadAndDeleteRemovesTrajectories() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = MapLibrary(rootURL: root)
        var grid = OccupancyGrid(width: 16, height: 16)
        grid.markOccupied(GroundPoint(x: grid.originX + 0.1, z: grid.originZ + 0.1), time: 0)
        grid.markOccupied(GroundPoint(x: grid.originX + 0.1, z: grid.originZ + 0.1), time: 1)
        grid.markOccupied(GroundPoint(x: grid.originX + 0.1, z: grid.originZ + 0.1), time: 2)
        let document = MapDocument(
            name: "appart-synthese",
            kind: .snapshot2D,
            profile: .magixII,
            grid: grid,
            trajectory: [GroundPoint(x: 0, z: 0), GroundPoint(x: 0.2, z: 0.1)],
            places: [NamedPlace(name: "cuisine", point: GroundPoint(x: 1, z: 1))],
            paths: [SavedPath(name: "essai", points: [GroundPoint(x: 0, z: 0), GroundPoint(x: 1, z: 1)])]
        )
        _ = try library.save(document)
        let loaded = try library.load(id: document.id)
        XCTAssertEqual(loaded.name, "appart-synthese")
        XCTAssertEqual(loaded.trajectory.count, 2)
        XCTAssertEqual(loaded.places?.first?.name, "cuisine")
        try library.delete(id: document.id)
        XCTAssertTrue(try library.list().isEmpty)
        XCTAssertThrowsError(try library.load(id: document.id))
    }

    func testOlderSnapshotWithoutOptionalFieldsStillLoads() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = MapLibrary(rootURL: root)
        let document = MapDocument(
            formatVersion: 1,
            name: "v1",
            kind: .snapshot2D,
            profile: .magixII,
            grid: OccupancyGrid(width: 8, height: 8),
            trajectory: []
        )
        _ = try library.save(document)
        let loaded = try library.load(id: document.id)
        XCTAssertNil(loaded.mesh)
        XCTAssertEqual(loaded.formatVersion, 1)
    }

    func testDistanceAndPassageWidth() {
        var grid = OccupancyGrid(originX: 0, originZ: 0, width: 80, height: 40)
        for z in 0..<40 {
            for _ in 0..<3 {
                grid.markOccupied(grid.worldCenter(x: 10, z: z), time: 0)
                grid.markOccupied(grid.worldCenter(x: 10, z: z), time: 1)
                grid.markOccupied(grid.worldCenter(x: 10, z: z), time: 2)
                grid.markOccupied(grid.worldCenter(x: 30, z: z), time: 0)
                grid.markOccupied(grid.worldCenter(x: 30, z: z), time: 1)
                grid.markOccupied(grid.worldCenter(x: 30, z: z), time: 2)
            }
        }
        let measure = MapMeasure()
        XCTAssertEqual(measure.distance(GroundPoint(x: 0, z: 0), GroundPoint(x: 0.3, z: 0.4)), 0.5, accuracy: 0.001)
        let result = measure.passageWidth(
            grid: grid,
            center: grid.worldCenter(x: 20, z: 20),
            axisRadians: 0,
            profile: .magixII
        )
        switch result {
        case let .width(meters, fits, required):
            XCTAssertGreaterThan(meters, 0.8)
            XCTAssertEqual(required, WheelchairProfile.magixII.requiredPassageWidthMeters, accuracy: 0.001)
            XCTAssertTrue(fits)
        default:
            XCTFail("mesure attendue")
        }
    }

    func testUnknownPassageIsUncertain() {
        let grid = OccupancyGrid(width: 20, height: 20)
        let result = MapMeasure().passageWidth(
            grid: grid,
            center: GroundPoint(x: 0, z: 0),
            axisRadians: 0,
            profile: .whillC2
        )
        XCTAssertEqual(result, .uncertain)
    }

    func testHeightSliceDoesNotMutateSourceAndCapsHeight() {
        var mesh = ClassifiedMesh()
        mesh.appendBox(min: SIMD3(0, 0, 0), max: SIMD3(1, 2.4, 1), classification: .wall)
        mesh.appendBox(min: SIMD3(0, 2.4, 0), max: SIMD3(1, 2.5, 1), classification: .ceiling)
        let sliced = mesh.sliced(maxHeight: 1.0, hideCeiling: true)
        XCTAssertLessThanOrEqual(sliced.maxHeight, 1.01)
        XCTAssertEqual(mesh.maxHeight, 2.5, accuracy: 0.01)
        XCTAssertFalse(sliced.classes.contains(MeshClass.ceiling.rawValue))
    }

    func testRelocalizerTimeout() {
        let relocalizer = Relocalizer(timeoutSeconds: 20)
        XCTAssertEqual(relocalizer.evaluate(elapsed: 2, tracking: .limitedRelocalizing, mapped: true), .searching)
        XCTAssertEqual(relocalizer.evaluate(elapsed: 21, tracking: .limitedRelocalizing, mapped: true), .failed)
        XCTAssertEqual(relocalizer.evaluate(elapsed: 1, tracking: .normal, mapped: true), .found(.identity))
        XCTAssertEqual(relocalizer.evaluate(elapsed: 21, tracking: .normal, mapped: true), .failed)
    }
}
