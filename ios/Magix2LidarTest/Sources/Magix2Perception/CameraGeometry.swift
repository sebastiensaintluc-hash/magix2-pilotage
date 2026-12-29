import Foundation
import simd

/// Orientation de l’image par rapport au buffer capteur ARKit, toujours en paysage natif.
public enum CaptureOrientation: String, Equatable, Sendable, CaseIterable {
    /// Buffer capteur non tourné, identique à landscapeRight.
    case aligned
    case portrait
    case portraitUpsideDown
    case landscapeLeft
    case landscapeRight

    public var rotatesAxes: Bool {
        self == .portrait || self == .portraitUpsideDown
    }
}

/// Conversions entre buffer capteur, image affichée et repère caméra ARKit.
public enum CameraGeometry {
    /// ARKit : caméra regarde −Z, +X à droite, +Y en haut, dans le repère paysage capteur.
    public static func unproject(sensorX: Float, sensorY: Float, depth: Float, intrinsics: CameraIntrinsics) -> SIMD3<Float> {
        SIMD3<Float>(
            (sensorX - intrinsics.cx) * depth / max(intrinsics.fx, 1),
            -(sensorY - intrinsics.cy) * depth / max(intrinsics.fy, 1),
            -depth
        )
    }

    /// Pixel de l’image orientée → pixel du buffer capteur.
    public static func sensorPixel(
        orientedX: Float,
        orientedY: Float,
        orientation: CaptureOrientation,
        sensorWidth: Int,
        sensorHeight: Int
    ) -> (x: Float, y: Float) {
        let sw = Float(max(sensorWidth - 1, 0))
        let sh = Float(max(sensorHeight - 1, 0))
        switch orientation {
        case .aligned, .landscapeRight:
            return (orientedX, orientedY)
        case .portrait:
            // Image orientée = rotation 90° horaire du capteur.
            // nx = sensorHeight - 1 - sy, ny = sx
            return (orientedY, sh - orientedX)
        case .portraitUpsideDown:
            // nx = sy, ny = sensorWidth - 1 - sx
            return (sw - orientedY, orientedX)
        case .landscapeLeft:
            return (sw - orientedX, sh - orientedY)
        }
    }

    public static func unprojectOriented(
        x: Float,
        y: Float,
        depth: Float,
        sensorIntrinsics: CameraIntrinsics,
        orientation: CaptureOrientation
    ) -> SIMD3<Float> {
        if orientation == .aligned {
            return unproject(sensorX: x, sensorY: y, depth: depth, intrinsics: sensorIntrinsics)
        }
        let sensor = sensorPixel(
            orientedX: x,
            orientedY: y,
            orientation: orientation,
            sensorWidth: sensorIntrinsics.width,
            sensorHeight: sensorIntrinsics.height
        )
        return unproject(sensorX: sensor.x, sensorY: sensor.y, depth: depth, intrinsics: sensorIntrinsics)
    }

    /// Boîte normalisée de l’image orientée → boîte normalisée du capteur, pour contrôle.
    public static func sensorBox(_ box: ImageBox, orientation: CaptureOrientation) -> ImageBox {
        let corners = [
            sensorNormalized(box.x, box.y, orientation),
            sensorNormalized(box.x + box.width, box.y, orientation),
            sensorNormalized(box.x, box.y + box.height, orientation),
            sensorNormalized(box.x + box.width, box.y + box.height, orientation)
        ]
        let xs = corners.map(\.0)
        let ys = corners.map(\.1)
        let minX = xs.min() ?? 0
        let minY = ys.min() ?? 0
        return ImageBox(x: minX, y: minY, width: (xs.max() ?? 0) - minX, height: (ys.max() ?? 0) - minY)
    }

    private static func sensorNormalized(_ x: Float, _ y: Float, _ orientation: CaptureOrientation) -> (Float, Float) {
        switch orientation {
        case .aligned, .landscapeRight:
            return (x, y)
        case .portrait:
            return (y, 1 - x)
        case .portraitUpsideDown:
            return (1 - y, x)
        case .landscapeLeft:
            return (1 - x, 1 - y)
        }
    }

    /// Pose du fauteuil : origine au sol, axe avant = sens de marche, calibration appliquée.
    public static func wheelchairPose(
        camera: RigidPose,
        calibration: MountCalibration,
        floorY: Float
    ) -> RigidPose {
        let yaw = camera.yawRadians + calibration.yawOffsetRadians
        let forward = SIMD3<Float>(sin(yaw), 0, -cos(yaw))
        let right = SIMD3<Float>(cos(yaw), 0, sin(yaw))
        var translation = camera.translation
        translation -= forward * calibration.forwardOffsetMeters
        translation -= right * calibration.lateralOffsetMeters
        translation.y = floorY
        return .yaw(yaw, translation: translation)
    }
}
