import Foundation

/// Fictional rivals that circulate on the tracker with the user. Codes are
/// invented three-letter tags (no real F1 drivers). Nobody is inherently
/// quicker: RaceSimulation rolls everyone's pace afresh each session.
struct Rival: Identifiable, Hashable {
    let code: String
    let name: String
    let colorHex: String

    var id: String { code }
}

enum RivalGrid {
    static let all: [Rival] = [
        Rival(code: "KAT", name: "Katsu", colorHex: "E10A17"),
        Rival(code: "MOR", name: "Moreau", colorHex: "00C2CC"),
        Rival(code: "RIV", name: "Rivera", colorHex: "4C6FFF"),
        Rival(code: "OKA", name: "Okafor", colorHex: "2ECC71"),
        Rival(code: "SOR", name: "Sørensen", colorHex: "F5C542"),
        Rival(code: "BLZ", name: "Blažek", colorHex: "B96BFF"),
    ]
}
