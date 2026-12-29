import XCTest
import simd
@testable import Magix2Perception

final class MeshAndPerfTests: XCTestCase {
    func testClusteringKeepsAContinuousWall() {
        var mesh = ClassifiedMesh()
        mesh.appendWall(from: SIMD2(0, 0), to: SIMD2(2, 0), height: 2)
        let simplified = MeshSimplifier.simplified(mesh, maxTriangles: 4, cellMeters: 0.05)
        XCTAssertGreaterThan(simplified.triangleCount, 0)
        XCTAssertEqual(simplified.boundsExtent, mesh.boundsExtent, accuracy: 0.3)
        XCTAssertFalse(simplified.classes.isEmpty)
    }

    func testSliceIsRelativeToFloor() {
        var mesh = ClassifiedMesh()
        mesh.appendBox(min: SIMD3(10, 1.0, -4), max: SIMD3(11, 3.2, -3), classification: .wall)
        let sliced = mesh.sliced(aboveFloor: 0.4, hideCeiling: true)
        XCTAssertLessThanOrEqual(sliced.maxHeight, 1.41)
        XCTAssertGreaterThan(mesh.minHeight, 0.9)
    }

    func testRealisticGridInflationAndClassRasterStayBounded() {
        var grid = OccupancyGrid()
        for i in 0..<400 {
            let p = GroundPoint(x: Float(i % 20) * 0.2 - 2, z: Float(i / 20) * 0.2 - 2)
            grid.markOccupied(p, time: 1)
            grid.markOccupied(p, time: 2)
            grid.markOccupied(p, time: 3)
        }
        var mesh = ClassifiedMesh()
        for i in 0..<200 {
            let x = Float(i) * 0.05
            mesh.appendBox(min: SIMD3(x, 0, 0), max: SIMD3(x + 0.04, 1, 0.04), classification: .wall)
        }
        let pipeline = PerceptionPipeline()
        pipeline.grid = grid
        pipeline.mesh = mesh
        let start = Date()
        _ = pipeline.rasterizeClasses()
        let elapsed = Date().timeIntervalSince(start)
        print(String(format: "mesure grille 320x320 + rastérisation : %.1f ms", elapsed * 1000))
        XCTAssertLessThan(elapsed, 0.40)
        XCTAssertEqual(grid.width * grid.height, grid.cells.count)
    }
}
