import Foundation
#if canImport(Magix2Perception)
import Magix2Perception
#endif

public final class InflationCache: @unchecked Sendable {
    private var revision: UInt64?
    private var radius: Float?
    private var cached: OccupancyGrid?

    public init() {}

    public func inflated(grid: OccupancyGrid, planner: PathPlanner) -> OccupancyGrid {
        if revision == grid.revision, radius == planner.profile.inflationRadiusMeters, let cached {
            return cached
        }
        let next = planner.inflate(grid)
        revision = grid.revision
        radius = planner.profile.inflationRadiusMeters
        cached = next
        return next
    }

    public func invalidate() {
        revision = nil
        cached = nil
    }
}
