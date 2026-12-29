import Foundation

/// Identifiant des deux fauteuils prévus par la spec.
public enum WheelchairKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case magixII = "magix-ii"
    case whillC2 = "whill-c2"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .magixII: return "Magix II"
        case .whillC2: return "WHILL C2"
        }
    }
}

/// Emprise et calibration d’un fauteuil. Les cotes sourcées viennent de la spec.
public struct WheelchairProfile: Equatable, Sendable, Codable {
    public var kind: WheelchairKind
    /// Largeur hors tout (m).
    public var widthMeters: Float
    /// Longueur hors tout (m).
    public var lengthMeters: Float
    /// Rayon de giration sourcé (m), conservé comme repère.
    public var sourcedTurningRadiusMeters: Float
    /// Distance du centre de rotation au point le plus éloigné de l’emprise (m).
    public var sweptRadiusMeters: Float
    /// Position du centre de rotation depuis l’arrière (fraction de la longueur).
    public var rotationCenterFromRearFraction: Float
    /// Hauteur utile d’obstacle (dossier / tête), réglable.
    public var usefulHeightMeters: Float
    public var calibration: MountCalibration

    public init(
        kind: WheelchairKind,
        widthMeters: Float,
        lengthMeters: Float,
        sourcedTurningRadiusMeters: Float,
        sweptRadiusMeters: Float,
        rotationCenterFromRearFraction: Float,
        usefulHeightMeters: Float,
        calibration: MountCalibration
    ) {
        self.kind = kind
        self.widthMeters = widthMeters
        self.lengthMeters = lengthMeters
        self.sourcedTurningRadiusMeters = sourcedTurningRadiusMeters
        self.sweptRadiusMeters = sweptRadiusMeters
        self.rotationCenterFromRearFraction = rotationCenterFromRearFraction
        self.usefulHeightMeters = usefulHeightMeters
        self.calibration = calibration
    }

    /// Magix II : 58 cm × 91 cm, giration 52 cm [New Live]. Centre de rotation [à mesurer] : milieu estimé.
    public static let magixII = WheelchairProfile(
        kind: .magixII,
        widthMeters: 0.58,
        lengthMeters: 0.91,
        sourcedTurningRadiusMeters: 0.52,
        sweptRadiusMeters: 0.54,
        rotationCenterFromRearFraction: 0.48,
        usefulHeightMeters: 1.20,
        calibration: .defaultMagix
    )

    /// WHILL C2 : largeur retenue 65,4 cm (configuration large), 98,5 cm, giration 76 cm [WHILL].
    public static let whillC2 = WheelchairProfile(
        kind: .whillC2,
        widthMeters: 0.654,
        lengthMeters: 0.985,
        sourcedTurningRadiusMeters: 0.76,
        sweptRadiusMeters: 0.62,
        rotationCenterFromRearFraction: 0.45,
        usefulHeightMeters: 1.20,
        calibration: .defaultWhill
    )

    public static func profile(for kind: WheelchairKind) -> WheelchairProfile {
        switch kind {
        case .magixII: return .magixII
        case .whillC2: return .whillC2
        }
    }

    /// Demi-largeur + marge latérale de 10 cm, utilisée pour gonfler les obstacles.
    public var inflationRadiusMeters: Float {
        widthMeters * 0.5 + 0.10
    }

    /// Largeur minimale d’un passage : largeur du fauteuil + 10 cm de chaque côté.
    public var requiredPassageWidthMeters: Float {
        widthMeters + 0.20
    }

    public var displayName: String { kind.displayName }
}

/// Pose du téléphone sur le support, et masque d’auto-occlusion.
public struct MountCalibration: Equatable, Sendable, Codable {
    public var heightMeters: Float
    public var pitchRadians: Float
    public var lateralOffsetMeters: Float
    public var forwardOffsetMeters: Float
    public var yawOffsetRadians: Float
    public var occlusionMask: OcclusionMask?
    public var isCalibrated: Bool

    public init(
        heightMeters: Float,
        pitchRadians: Float,
        lateralOffsetMeters: Float,
        forwardOffsetMeters: Float,
        yawOffsetRadians: Float,
        occlusionMask: OcclusionMask? = nil,
        isCalibrated: Bool = false
    ) {
        self.heightMeters = heightMeters
        self.pitchRadians = pitchRadians
        self.lateralOffsetMeters = lateralOffsetMeters
        self.forwardOffsetMeters = forwardOffsetMeters
        self.yawOffsetRadians = yawOffsetRadians
        self.occlusionMask = occlusionMask
        self.isCalibrated = isCalibrated
    }

    public static let defaultMagix = MountCalibration(
        heightMeters: 1.05,
        pitchRadians: -0.35,
        lateralOffsetMeters: 0,
        forwardOffsetMeters: 0.12,
        yawOffsetRadians: 0
    )

    public static let defaultWhill = MountCalibration(
        heightMeters: 1.00,
        pitchRadians: -0.32,
        lateralOffsetMeters: 0,
        forwardOffsetMeters: 0.10,
        yawOffsetRadians: 0
    )
}

/// Masque binaire des pixels de profondeur qui voient le fauteuil.
public struct OcclusionMask: Equatable, Sendable, Codable {
    public var width: Int
    public var height: Int
    public var bits: [UInt8]

    public init(width: Int, height: Int, bits: [UInt8]) {
        self.width = width
        self.height = height
        self.bits = bits
    }

    public func isOccluded(x: Int, y: Int) -> Bool {
        guard x >= 0, y >= 0, x < width, y < height else { return false }
        return bits[y * width + x] != 0
    }

    public var occludedCount: Int { bits.reduce(0) { $0 + Int($1) } }
}
