import Foundation

/// The parts of the car championship points can improve. Every level feeds
/// straight into RaceSimulation.
enum CarPart: String, CaseIterable, Identifiable {
    case engine, tyres, pitCrew, raceCraft

    static let maxLevel = 5
    /// Points to go from level n to n + 1.
    static let costs = [25, 50, 90, 140, 200]

    var id: String { rawValue }

    var title: String {
        switch self {
        case .engine: return "Engine"
        case .tyres: return "Tyres"
        case .pitCrew: return "Pit Crew"
        case .raceCraft: return "Race Craft"
        }
    }

    var icon: String {
        switch self {
        case .engine: return "engine.combustion.fill"
        case .tyres: return "tire"
        case .pitCrew: return "wrench.and.screwdriver.fill"
        case .raceCraft: return "steeringwheel"
        }
    }

    /// What the part does, in words, at a given level.
    func effect(at level: Int) -> String {
        guard level > 0 else {
            switch self {
            case .engine: return "Quicker every lap"
            case .tyres: return "Less wear over a stint"
            case .pitCrew: return "Faster, safer pit stops"
            case .raceCraft: return "Better starts, fewer mistakes"
            }
        }
        switch self {
        case .engine: return String(format: "%.2f%% quicker every lap", Double(level) * CarUpgrades.enginePace * 100)
        case .tyres: return "\(Int((Double(level) * CarUpgrades.tyreSaving * 100).rounded()))% less tyre wear"
        case .pitCrew: return String(format: "%.1fs faster pit stops", Double(level) * CarUpgrades.pitSaving)
        case .raceCraft: return "\(Int((Double(level) * CarUpgrades.mistakeSaving * 100).rounded()))% fewer mistakes, better starts"
        }
    }
}

/// How far each part of the user's car has been developed.
struct CarUpgrades: Codable, Equatable {
    private var levels: [String: Int] = [:]

    subscript(part: CarPart) -> Int {
        get { levels[part.rawValue] ?? 0 }
        set { levels[part.rawValue] = min(CarPart.maxLevel, max(0, newValue)) }
    }

    /// Points spent to get here.
    var spent: Int {
        CarPart.allCases.reduce(0) { $0 + CarPart.costs.prefix(self[$1]).reduce(0, +) }
    }

    // Gain per level. Balanced so a maxed car wins often, never always.
    static let enginePace = 0.0010
    static let tyreSaving = 0.12
    static let pitSaving = 0.8
    static let mistakeSaving = 0.16
    static let startSaving = 0.25
}

/// Championship points for one finished session: F1's scale for the result,
/// plus points for the time spent locked in.
struct RacePoints: Equatable {
    let finish: Int
    let focus: Int
    let fastestLap: Int
    var total: Int { finish + focus + fastestLap }

    private static let scale = [25, 18, 15, 12, 10, 8, 6]
    /// Sessions shorter than this score a proportional share for the result.
    private static let fullPointsMinutes = 25.0

    init(race: RaceSimulation) {
        let minutes = race.duration / 60
        let place = race.classification.firstIndex(of: RaceSimulation.userCode) ?? Self.scale.count - 1
        let best = race.bestLaps
        finish = Int((Double(Self.scale[min(place, Self.scale.count - 1)])
                      * min(1, minutes / Self.fullPointsMinutes)).rounded())
        focus = Int(minutes / 5) * 2
        fastestLap = minutes >= Self.fullPointsMinutes
            && best[RaceSimulation.userCode] == best.values.min() ? 1 : 0
    }
}

/// The driver's points and car. Upgrades can only be bought between races, so
/// a session restored after a relaunch replays with the same car.
@Observable
final class GarageStore {
    static let shared = GarageStore()

    private static let earnedKey = "garage.pointsEarned"
    private static let upgradesKey = "garage.upgrades"

    /// Career total; spending doesn't reduce it.
    private(set) var earned: Int {
        didSet { UserDefaults.standard.set(earned, forKey: Self.earnedKey) }
    }
    private(set) var upgrades: CarUpgrades {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(upgrades), forKey: Self.upgradesKey)
        }
    }

    var balance: Int { max(0, earned - upgrades.spent) }

    private init() {
        let defaults = UserDefaults.standard
        upgrades = defaults.data(forKey: Self.upgradesKey)
            .flatMap { try? JSONDecoder().decode(CarUpgrades.self, from: $0) } ?? CarUpgrades()
        if let saved = defaults.object(forKey: Self.earnedKey) as? Int {
            earned = saved
        } else {
            // Back pay for sessions finished before points existed.
            earned = defaults.integer(forKey: "completedRaceCount") * 10
            defaults.set(earned, forKey: Self.earnedKey)
        }
    }

    func award(_ points: RacePoints) { earned += points.total }

    /// Cost of the next level, or nil once maxed.
    func nextCost(_ part: CarPart) -> Int? {
        let level = upgrades[part]
        return level < CarPart.maxLevel ? CarPart.costs[level] : nil
    }

    func canAfford(_ part: CarPart) -> Bool {
        nextCost(part).map { $0 <= balance } ?? false
    }

    var canAffordAnything: Bool { CarPart.allCases.contains(where: canAfford) }

    @discardableResult
    func buy(_ part: CarPart) -> Bool {
        guard canAfford(part) else { return false }
        upgrades[part] += 1
        return true
    }
}
