import ImageIO
import UIKit
#if canImport(Magix2Perception)
import Magix2Perception
#endif

extension CaptureOrientation {
    static func from(_ orientation: UIInterfaceOrientation) -> CaptureOrientation {
        switch orientation {
        case .portrait: return .portrait
        case .portraitUpsideDown: return .portraitUpsideDown
        case .landscapeLeft: return .landscapeLeft
        case .landscapeRight: return .landscapeRight
        default: return .portrait
        }
    }

    /// Orientation Vision / ImageIO du buffer ARKit, toujours fourni en paysage capteur.
    var visionOrientation: CGImagePropertyOrientation {
        switch self {
        case .portrait: return .right
        case .portraitUpsideDown: return .left
        case .landscapeLeft: return .down
        case .aligned, .landscapeRight: return .up
        }
    }
}
