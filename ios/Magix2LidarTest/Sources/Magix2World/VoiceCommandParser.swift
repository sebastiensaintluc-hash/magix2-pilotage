import Foundation
#if canImport(Magix2Perception)
import Magix2Perception
#endif

public enum VoiceCommand: Equatable, Sendable {
    case openMaps
    case openMap(String)
    case zoomIn
    case zoomOut
    case panLeft
    case panRight
    case panUp
    case panDown
    case view3D
    case view2D
    case showObjects
    case hideTrajectories
    case measure
    case centerOn(String)
    case goTo(String)
    case stopGuidance
    case whereIs(String)
    case clearView
    case unknown(String)
}

/// Vocabulaire fermé, français, sans réseau.
public struct VoiceCommandParser: Sendable {
    public init() {}

    public func parse(_ raw: String) -> VoiceCommand {
        let text = normalize(raw)
        if text.contains("ouvre mes cartes") || text == "mes cartes" { return .openMaps }
        if text.hasPrefix("ouvre la carte ") {
            return .openMap(String(text.dropFirst("ouvre la carte ".count)))
        }
        if text.contains("zoome") && !text.contains("dezoom") { return .zoomIn }
        if text.contains("dezoome") || text.contains("dézoome") { return .zoomOut }
        if text.contains("vers la gauche") || text == "gauche" { return .panLeft }
        if text.contains("vers la droite") || text == "droite" { return .panRight }
        if text.contains("vers le haut") { return .panUp }
        if text.contains("vers le bas") { return .panDown }
        if text.contains("vue 3d") { return .view3D }
        if text.contains("vue 2d") { return .view2D }
        if text.contains("affiche les objets") { return .showObjects }
        if text.contains("cache les trajectoires") { return .hideTrajectories }
        if text == "mesure" || text.contains("mesurer") { return .measure }
        if text.hasPrefix("centre sur ") {
            return .centerOn(String(text.dropFirst("centre sur ".count)))
        }
        if text.hasPrefix("va a ") || text.hasPrefix("va à ") {
            let name = text.replacingOccurrences(of: "va a ", with: "").replacingOccurrences(of: "va à ", with: "")
            return .goTo(name)
        }
        if text.contains("arrete le guidage") || text.contains("arrête le guidage") { return .stopGuidance }
        if text.hasPrefix("ou est ") || text.hasPrefix("où est ") {
            let name = text.replacingOccurrences(of: "ou est ", with: "").replacingOccurrences(of: "où est ", with: "")
            return .whereIs(name)
        }
        if text.contains("efface la vue") { return .clearView }
        return .unknown(text)
    }

    public func matchPlace(_ name: String, in places: [NamedPlace]) -> NamedPlace? {
        let needle = normalize(name)
        return places.first { normalize($0.name) == needle }
            ?? places.first { normalize($0.name).contains(needle) || needle.contains(normalize($0.name)) }
    }

    private func normalize(_ raw: String) -> String {
        raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "  ", with: " ")
    }
}
