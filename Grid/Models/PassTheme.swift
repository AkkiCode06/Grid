import SwiftUI

enum PassDateStyle: String, Codable, CaseIterable {
    case dateAndTime
    case dateOnly
    case timeOnly
    case hidden

    var label: String {
        switch self {
        case .dateAndTime: return "Date & time"
        case .dateOnly: return "Date only"
        case .timeOnly: return "Time only"
        case .hidden: return "Hidden"
        }
    }

    func text(for date: Date) -> String? {
        switch self {
        case .dateAndTime:
            return date.formatted(date: .abbreviated, time: .shortened)
        case .dateOnly:
            return date.formatted(date: .abbreviated, time: .omitted)
        case .timeOnly:
            return date.formatted(date: .omitted, time: .shortened)
        case .hidden:
            return nil
        }
    }
}

/// An individually-selectable region of the pass in Pass Studio.
enum PassPart: String, CaseIterable, Identifiable {
    case card       // livery colour + finish
    case headline   // the line under the wordmark ("PADDOCK PASS")
    case sticker    // holo sticker / highlight colour
    case details    // which details print on the pass
    case track      // circuit watermark colour
    case event      // footer line text

    var id: String { rawValue }

    var title: String {
        switch self {
        case .card: return "Card"
        case .headline: return "Headline"
        case .sticker: return "Sticker"
        case .details: return "Details"
        case .track: return "Track"
        case .event: return "Event Line"
        }
    }

    var editsText: Bool { self == .headline || self == .event }

    var editsColor: Bool {
        switch self {
        case .card, .sticker, .track: return true
        case .headline, .details, .event: return false
        }
    }
}

/// Card surface finish.
enum PassTexture: String, Codable, CaseIterable {
    case matte
    case gloss
    case carbon
    case holographic   // radiant sheen

    var label: String {
        switch self {
        case .matte: return "Matte"
        case .gloss: return "Gloss"
        case .carbon: return "Carbon"
        case .holographic: return "Holo"
        }
    }
}

/// Everything the user can customise about their paddock pass: a dark
/// membership-style card lit by their livery colour.
struct PassTheme: Codable, Equatable {
    var accentHex: String = "E10A17"   // livery glow + slash
    var foilHex: String = "E8E9EC"     // holo sticker tint
    var trackHex: String = "FFFFFF"    // circuit watermark
    var headline: String = "PADDOCK PASS"
    var eventText: String = "GRID FOCUS CHAMPIONSHIP"

    var texture: PassTexture = .gloss

    var dateStyle: PassDateStyle = .dateAndTime
    var showBarcode: Bool = true
    var showTrackOutline: Bool = true
    var showSessionNumber: Bool = true

    var accent: Color { Color(hex: accentHex) }
    var foil: Color { Color(hex: foilHex) }
    var track: Color { Color(hex: trackHex) }

    /// Colour for accent-printed text and the glow. Very dark liveries
    /// (Midnight, Onyx) would vanish on the black card, so they borrow the
    /// foil colour instead.
    var highlight: Color {
        Self.luminance(accentHex) > 0.08 ? accent : foil
    }

    /// The livery as printed big on near-black screens. Dark paints (navy,
    /// forest green, maroon, black) switch to their foil, or white if a custom
    /// pass has both dark.
    var vivid: Color {
        let bright = [accentHex, foilHex].first { Self.brightness($0) > 0.6 }
        return Color(hex: bright ?? "FFFFFF")
    }

    /// Strongest channel, 0...1: a vivid red counts as bright, maroon doesn't.
    private static func brightness(_ hex: String) -> Double {
        var value: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&value)
        return Double(max((value >> 16) & 0xFF, (value >> 8) & 0xFF, value & 0xFF)) / 255
    }

    static func luminance(_ hex: String) -> Double {
        var value: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xFF) / 255
        let g = Double((value >> 8) & 0xFF) / 255
        let b = Double(value & 0xFF) / 255
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }
}

@Observable
final class PassThemeStore {
    static let shared = PassThemeStore()

    var theme: PassTheme {
        didSet { save() }
    }

    /// v2: the membership-style card. The v1 lanyard theme isn't carried
    /// over; the driver's team livery is re-applied instead.
    private static let key = "passTheme.v2"

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(PassTheme.self, from: data) {
            theme = saved
        } else {
            theme = Self.teamDefault()
        }
    }

    /// Resets to a clean pass in the driver's team livery.
    func reset() {
        theme = Self.teamDefault()
    }

    private static func teamDefault() -> PassTheme {
        var fresh = PassTheme()
        if let teamID = UserDefaults.standard.string(forKey: "selectedTeamID"),
           let team = TeamLibrary.team(id: teamID) {
            fresh.accentHex = team.accentHex
            fresh.foilHex = team.foilHex
        }
        return fresh
    }

    /// Picking a team applies its livery to the pass. Everything stays
    /// individually tweakable in Pass Studio afterwards.
    func applyTeam(_ team: Team) {
        theme.accentHex = team.accentHex
        theme.foilHex = team.foilHex
    }

    private func save() {
        if let data = try? JSONEncoder().encode(theme) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}
