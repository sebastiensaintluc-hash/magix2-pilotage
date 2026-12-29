#if canImport(Magix2Perception)
import Magix2Perception
#endif
#if canImport(Magix2World)
import Magix2World
#endif
import SwiftUI
import UIKit

struct GodViewCanvas: View {
    var grid: OccupancyGrid
    var wheelchair: RigidPose
    var profile: WheelchairProfile
    var objects: [TrackedObject]
    var places: [NamedPlace]
    var path: [GroundPoint]
    var trajectory: [GroundPoint]
    var showObjects: Bool
    var followHeading: Bool
    var visibleMeters: Float = 6.5
    var onTapGround: ((GroundPoint) -> Void)?

    var body: some View {
        GeometryReader { geo in
            Canvas { context, size in
                draw(context: &context, size: size)
            }
            .background(Color(red: 0.18, green: 0.19, blue: 0.22))
            .clipped()
            .gesture(
                DragGesture(minimumDistance: 0).onEnded { value in
                    guard let onTapGround else { return }
                    if let point = groundPoint(at: value.location, size: geo.size) {
                        onTapGround(point)
                    }
                }
            )
            .accessibilityLabel("Vue de dessus cumulée")
        }
    }

    private func draw(context: inout GraphicsContext, size: CGSize) {
        let raster = grid.rasterRGBA(includeTexture: true)
        if let image = makeImage(raster) {
            let topLeft = project(GroundPoint(x: grid.originX, z: grid.originZ + Float(grid.height) * grid.cellSizeMeters), size: size)
            let bottomRight = project(GroundPoint(x: grid.originX + Float(grid.width) * grid.cellSizeMeters, z: grid.originZ), size: size)
            let rect = CGRect(x: topLeft.x, y: topLeft.y, width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y)
            context.draw(Image(decorative: image, scale: 1), in: rect)
        }

        if trajectory.count > 1 {
            var pathLine = Path()
            for (index, point) in trajectory.enumerated() {
                let p = project(point, size: size)
                if index == 0 { pathLine.move(to: p) } else { pathLine.addLine(to: p) }
            }
            context.stroke(pathLine, with: .color(.cyan.opacity(0.9)), lineWidth: 2)
        }

        if path.count > 1 {
            var pathLine = Path()
            for (index, point) in path.enumerated() {
                let p = project(point, size: size)
                if index == 0 { pathLine.move(to: p) } else { pathLine.addLine(to: p) }
            }
            context.stroke(pathLine, with: .color(.black), style: StrokeStyle(lineWidth: 7, lineCap: .round))
            context.stroke(pathLine, with: .color(.yellow), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [8, 5]))
        }

        for place in places {
            let p = project(place.point, size: size)
            context.fill(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)), with: .color(.orange))
            context.draw(Text(place.name).font(.caption2.bold()).foregroundColor(.white), at: CGPoint(x: p.x, y: p.y - 12))
        }

        if showObjects {
            for object in objects where object.missedFrames == 0 {
                guard let ground = object.ground else { continue }
                let p = project(ground, size: size)
                context.draw(
                    Text(object.label).font(.caption2.bold()).foregroundColor(.white),
                    at: CGPoint(x: p.x, y: p.y)
                )
            }
        }

        drawWheelchair(context: &context, size: size)
    }

    private func drawWheelchair(context: inout GraphicsContext, size: CGSize) {
        let center = project(GroundPoint(wheelchair.translation), size: size)
        let metersToPoints = scale(size: size)
        let w = CGFloat(profile.widthMeters) * metersToPoints
        let l = CGFloat(profile.lengthMeters) * metersToPoints
        var transform = CGAffineTransform(translationX: center.x, y: center.y)
        let yaw = followHeading ? 0 : CGFloat(wheelchair.yawRadians)
        transform = transform.rotated(by: yaw)
        let rect = CGRect(x: -w / 2, y: -l / 2, width: w, height: l)
        var path = Path(roundedRect: rect, cornerRadius: 4)
        path = path.applying(transform)
        context.fill(path, with: .color(.blue.opacity(0.85)))
        context.stroke(path, with: .color(.white), lineWidth: 2)
        var nose = Path()
        nose.move(to: CGPoint(x: 0, y: -l / 2))
        nose.addLine(to: CGPoint(x: -6, y: -l / 2 + 12))
        nose.addLine(to: CGPoint(x: 6, y: -l / 2 + 12))
        nose.closeSubpath()
        context.fill(nose.applying(transform), with: .color(.white))
    }

    private func mapRect(size: CGSize) -> CGRect {
        CGRect(origin: .zero, size: size)
    }

    private func window(size: CGSize) -> (originX: CGFloat, originY: CGFloat, scale: CGFloat, minX: Float, minZ: Float, span: Float) {
        let span: Float
        let minX: Float
        let minZ: Float
        if followHeading {
            span = max(visibleMeters, 3)
            minX = wheelchair.translation.x - span / 2
            minZ = wheelchair.translation.z - span / 2
        } else if let bounds = grid.occupiedBounds() {
            let pad: Float = 0.4
            let x0 = grid.originX + Float(bounds.minX) * grid.cellSizeMeters - pad
            let z0 = grid.originZ + Float(bounds.minZ) * grid.cellSizeMeters - pad
            let x1 = grid.originX + Float(bounds.maxX + 1) * grid.cellSizeMeters + pad
            let z1 = grid.originZ + Float(bounds.maxZ + 1) * grid.cellSizeMeters + pad
            span = max(x1 - x0, z1 - z0, 2)
            minX = (x0 + x1 - span) / 2
            minZ = (z0 + z1 - span) / 2
        } else {
            span = 8
            minX = -4
            minZ = -4
        }
        let scale = min(size.width, size.height) / CGFloat(span)
        let originX = (size.width - CGFloat(span) * scale) / 2
        let originY = (size.height - CGFloat(span) * scale) / 2
        return (originX, originY, scale, minX, minZ, span)
    }

    private func scale(size: CGSize) -> CGFloat {
        window(size: size).scale
    }

    private func project(_ point: GroundPoint, size: CGSize) -> CGPoint {
        let w = window(size: size)
        let x = w.originX + CGFloat(point.x - w.minX) * w.scale
        let y = w.originY + CGFloat(w.span - (point.z - w.minZ)) * w.scale
        return CGPoint(x: x, y: y)
    }

    private func groundPoint(at location: CGPoint, size: CGSize) -> GroundPoint? {
        let w = window(size: size)
        guard w.scale > 0 else { return nil }
        let x = w.minX + Float((location.x - w.originX) / w.scale)
        let z = w.minZ + w.span - Float((location.y - w.originY) / w.scale)
        return GroundPoint(x: x, z: z)
    }

    private func makeImage(_ raster: (width: Int, height: Int, pixels: [UInt8])) -> CGImage? {
        let data = Data(raster.pixels)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(
            width: raster.width,
            height: raster.height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: raster.width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }
}
