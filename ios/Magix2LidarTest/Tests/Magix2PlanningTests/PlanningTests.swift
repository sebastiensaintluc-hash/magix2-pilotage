import XCTest
@testable import Magix2Planning
@testable import Magix2Perception

final class PlanningTests: XCTestCase {
    func testPathStaysAwayFromInflatedObstacles() {
        var grid = OccupancyGrid(originX: 0, originZ: 0, width: 80, height: 80)
        fillFree(&grid)
        for z in 20..<60 {
            occupy(&grid, x: 40, z: z)
        }
        // Porte dans le mur
        for z in 36..<46 {
            clear(&grid, x: 40, z: z)
        }
        let planner = PathPlanner(profile: .magixII)
        let result = planner.plan(
            grid: grid,
            start: grid.worldCenter(x: 20, z: 40),
            goal: grid.worldCenter(x: 60, z: 40)
        )
        guard case let .path(path) = result else {
            return XCTFail("chemin attendu, obtenu \(result)")
        }
        XCTAssertGreaterThan(path.points.count, 1)
        let inflated = planner.inflate(grid)
        for point in path.points {
            XCTAssertNotEqual(inflated.state(at: point), .occupied)
        }
    }

    func testNarrowDoorIsRejected() {
        var grid = OccupancyGrid(originX: 0, originZ: 0, width: 80, height: 80)
        fillFree(&grid)
        for z in 0..<80 {
            occupy(&grid, x: 40, z: z)
        }
        // Ouverture de 40 cm, trop étroite pour Magix II + marges (78 cm).
        for z in 38..<46 {
            clear(&grid, x: 40, z: z)
        }
        let planner = PathPlanner(profile: .magixII)
        let result = planner.plan(
            grid: grid,
            start: grid.worldCenter(x: 20, z: 42),
            goal: grid.worldCenter(x: 60, z: 42)
        )
        XCTAssertEqual(result, .noPassage)
    }

    func testUnknownGoalIsRefused() {
        let grid = OccupancyGrid(width: 20, height: 20)
        let result = PathPlanner().plan(
            grid: grid,
            start: GroundPoint(x: -7, z: -7),
            goal: GroundPoint(x: 0, z: 0)
        )
        XCTAssertEqual(result, .unknownDestination)
    }

    func testApartmentSeededGridHasPathToKitchen() {
        let grid = ApartmentSimulator().seededGrid()
        XCTAssertEqual(grid.state(at: GroundPoint(x: 2.2, z: 1.4)), .free)
        XCTAssertEqual(grid.state(at: GroundPoint(x: 5.8, z: 2.6)), .free)
        let planner = PathPlanner(profile: .magixII)
        let inflated = planner.inflate(grid)
        XCTAssertEqual(inflated.state(at: GroundPoint(x: 4.4, z: 2.85)), .free, "la porte doit rester libre après gonflement")
        XCTAssertEqual(inflated.state(at: GroundPoint(x: 2.2, z: 1.4)), .free)
        XCTAssertEqual(inflated.state(at: GroundPoint(x: 5.8, z: 2.6)), .free)
        let result = planner.plan(
            grid: grid,
            start: GroundPoint(x: 2.2, z: 1.4),
            goal: GroundPoint(x: 5.8, z: 2.6)
        )
        guard case let .path(path) = result else {
            return XCTFail("chemin cuisine attendu, obtenu \(result)")
        }
        XCTAssertGreaterThan(path.lengthMeters, 1)
    }

    func testHintAndIntentExist() {
        let path = PlannedPath(
            points: [GroundPoint(x: 0, z: 0), GroundPoint(x: 0, z: -1)],
            lengthMeters: 1,
            destination: GroundPoint(x: 0, z: -1),
            exploredOnly: true
        )
        let hint = PathPlanner().hint(path: path, pose: .yaw(0, translation: SIMD3(0, 0, 0)))
        XCTAssertEqual(hint.direction, "tout droit")
        XCTAssertEqual(Intent.cancel, .cancel)
    }

    private func fillFree(_ grid: inout OccupancyGrid) {
        for z in 0..<grid.height {
            for x in 0..<grid.width {
                let p = grid.worldCenter(x: x, z: z)
                grid.markFree(p)
                grid.markFree(p)
            }
        }
    }

    func testStartInsideInflationStillPlansAndCacheHits() {
        var grid = OccupancyGrid(originX: 0, originZ: 0, width: 80, height: 80)
        fillFree(&grid)
        occupy(&grid, x: 40, z: 40)
        let planner = PathPlanner(profile: .magixII)
        let start = grid.worldCenter(x: 40, z: 40)
        let goal = grid.worldCenter(x: 60, z: 40)
        let result = planner.plan(grid: grid, start: start, goal: goal)
        switch result {
        case .path, .unexplored:
            break
        default:
            XCTFail("un départ dans la marge gonflée doit pouvoir sortir")
        }
        let cache = InflationCache()
        let first = cache.inflated(grid: grid, planner: planner)
        let second = cache.inflated(grid: grid, planner: planner)
        XCTAssertEqual(first.revision, second.revision)
        XCTAssertEqual(first.cells.map(\.state), second.cells.map(\.state))
        var big = OccupancyGrid()
        for i in 0..<800 {
            let p = GroundPoint(x: Float(i % 40) * 0.15 - 3, z: Float(i / 40) * 0.15 - 3)
            big.markOccupied(p, time: 1)
            big.markOccupied(p, time: 2)
            big.markOccupied(p, time: 3)
        }
        let t0 = Date()
        _ = planner.inflate(big)
        let ms = Date().timeIntervalSince(t0) * 1000
        print(String(format: "inflation grille %dx%d : %.1f ms", big.width, big.height, ms))
        XCTAssertLessThan(ms, 250)
    }

    private func occupy(_ grid: inout OccupancyGrid, x: Int, z: Int) {
        let p = grid.worldCenter(x: x, z: z)
        grid.markOccupied(p, time: 0)
        grid.markOccupied(p, time: 1)
        grid.markOccupied(p, time: 2)
    }

    private func clear(_ grid: inout OccupancyGrid, x: Int, z: Int) {
        let p = grid.worldCenter(x: x, z: z)
        if let i = grid.index(x: x, z: z) {
            grid.cells[i] = OccupancyCell(occupiedHits: 0, freeHits: 4, state: .free, lastOccupiedTime: 0)
        }
        _ = p
    }
}
