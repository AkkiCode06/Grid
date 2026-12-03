import Foundation

/// Deterministic seeded RNG (splitmix64) so a session always replays the
/// same race: same pace, same pit stops, same classification.
struct SeededRNG: RandomNumberGenerator {
    private var state: UInt64

    init(seed: Int) {
        state = UInt64(bitPattern: Int64(seed)) &+ 0x9E3779B97F4A7C15
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    /// Normally distributed value with mean 0 and standard deviation 1.
    mutating func gaussian() -> Double {
        let u = Double.random(in: Double.leastNonzeroMagnitude..<1, using: &self)
        let v = Double.random(in: 0..<1, using: &self)
        return (-2 * log(u)).squareRoot() * cos(2 * .pi * v)
    }
}

/// Real-world race figures per circuit, 2022–2026 seasons, derived from F1DB
/// (github.com/f1db/f1db, CC BY 4.0). `Circuit.lapSeconds` comes from the same
/// data: the quickest winner's race time divided by laps, stops included.
struct RaceTiming {
    /// Median time spent in the pit lane for a stop.
    let pitSeconds: Double
    /// How far apart the field's pace is, as a share of lap time.
    let fieldSpread: Double

    static func timing(for circuitID: String) -> RaceTiming {
        table[circuitID] ?? RaceTiming(pitSeconds: 24, fieldSpread: 0.011)
    }

    private static let table: [String: RaceTiming] = [
        "monteCarlo": RaceTiming(pitSeconds: 25.0, fieldSpread: 0.0121),
        "marina": RaceTiming(pitSeconds: 22.0, fieldSpread: 0.0092),
        "midlands": RaceTiming(pitSeconds: 29.2, fieldSpread: 0.0096),
        "hachi": RaceTiming(pitSeconds: 24.0, fieldSpread: 0.0121),
        "ardennes": RaceTiming(pitSeconds: 23.4, fieldSpread: 0.0096),
        "royalPark": RaceTiming(pitSeconds: 24.7, fieldSpread: 0.0113),
        // 2025 onwards: the pit lane got quicker.
        "bayCity": RaceTiming(pitSeconds: 24.2, fieldSpread: 0.0121),
        "loneStar": RaceTiming(pitSeconds: 24.3, fieldSpread: 0.0111),
        "serraVerde": RaceTiming(pitSeconds: 24.1, fieldSpread: 0.0107),
        "caspian": RaceTiming(pitSeconds: 21.0, fieldSpread: 0.0081),
        "dunePark": RaceTiming(pitSeconds: 19.7, fieldSpread: 0.0126),
        "alpine": RaceTiming(pitSeconds: 21.7, fieldSpread: 0.0119),
    ]
}

/// A whole race, rolled once at lights out: real circuit timings, invented
/// result. Pace on the day, lap-to-lap variation, tyre wear, strategy, slow
/// stops and mistakes are all luck. The live tracker, the map and the final
/// classification all read from here, so what you watch is what you get.
///
/// The user rolls the same dice as everyone else; the upgrades they've bought
/// with championship points tilt the odds.
struct RaceSimulation {
    static let userCode = "YOU"

    private struct Entry {
        /// Time the car crosses the line to start lap i (0-based); the last
        /// value is the end of its final lap.
        var lapStarts: [TimeInterval]
        /// Time stationary in the pits at the start of each lap.
        var pitTimes: [TimeInterval]
    }

    /// Where a car is right now.
    struct CarState {
        /// Laps completed plus the fraction of the current one.
        let progress: Double
        let inPit: Bool
        var lapFraction: Double { progress - progress.rounded(.down) }
    }

    let laps: Int
    let duration: TimeInterval
    private let path: CircuitPath?
    private let entries: [String: Entry]

    init(circuitID: String, seed: Int, duration: TimeInterval, laps: Int, upgrades: CarUpgrades) {
        self.laps = laps
        self.duration = duration
        path = CircuitPath.path(for: circuitID)

        var rng = SeededRNG(seed: seed)
        let timing = RaceTiming.timing(for: circuitID)
        let lap = duration / Double(laps)

        var rolled: [String: Entry] = [:]
        for code in RivalGrid.all.map(\.code) + [Self.userCode] {
            let car = code == Self.userCode ? upgrades : CarUpgrades()
            let mistakes = 1 - Double(car[.raceCraft]) * CarUpgrades.mistakeSaving
            let wear = 0.0004 * (1 - Double(car[.tyres]) * CarUpgrades.tyreSaving)
            // Luck of the draw: everyone's pace on the day.
            let pace = rng.gaussian() * timing.fieldSpread * 0.6
                - Double(car[.engine]) * CarUpgrades.enginePace
            // One stop each, unless it's a sprint.
            let pitLap = laps >= 12
                ? Int.random(in: (laps * 3 / 10)...(laps * 7 / 10), using: &rng) : nil
            var entry = Entry(lapStarts: [0], pitTimes: [])
            var tyreAge = 0
            var now = 0.0
            for index in 0..<laps {
                var pit = 0.0
                if index == pitLap {
                    pit = timing.pitSeconds + abs(rng.gaussian()) * 0.8
                        - Double(car[.pitCrew]) * CarUpgrades.pitSaving
                    // The odd sticking wheel nut.
                    if Double.random(in: 0..<1, using: &rng) < 0.1 * (1 - Double(car[.pitCrew]) * 0.16) {
                        pit += Double.random(in: 2...8, using: &rng)
                    }
                    tyreAge = 0
                }
                var time = lap * (1 + pace + rng.gaussian() * 0.003 + Double(tyreAge) * wear)
                if index == 0 { // standing start
                    time += 4 + rng.gaussian() * 0.6 - Double(car[.raceCraft]) * CarUpgrades.startSaving
                }
                // Lock-ups and trips across the gravel, about one a race.
                if Double.random(in: 0..<1, using: &rng) < 0.8 / Double(laps) * mistakes {
                    time += Double.random(in: 1.5...9, using: &rng)
                }
                now += pit + time
                entry.pitTimes.append(pit)
                entry.lapStarts.append(now)
                tyreAge += 1
            }
            rolled[code] = entry
        }

        // The chequered flag falls as the winner completes the last lap.
        let winning = rolled.values.compactMap(\.lapStarts.last).min() ?? duration
        let scale = duration / winning
        entries = rolled.mapValues { entry in
            Entry(lapStarts: entry.lapStarts.map { $0 * scale },
                  pitTimes: entry.pitTimes.map { $0 * scale })
        }
    }

    // MARK: - Live state

    func state(of code: String, at elapsed: TimeInterval) -> CarState {
        guard let entry = entries[code] else { return CarState(progress: 0, inPit: false) }
        let t = min(duration, max(0, elapsed))
        // Last lap whose start is at or before t.
        var lo = 0, hi = laps
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if entry.lapStarts[mid] <= t { lo = mid } else { hi = mid - 1 }
        }
        guard lo < laps else { return CarState(progress: Double(laps), inPit: false) }
        let pit = entry.pitTimes[lo]
        let onLap = t - entry.lapStarts[lo]
        guard onLap >= pit else { return CarState(progress: Double(lo), inPit: true) }
        let time = (onLap - pit) / (entry.lapStarts[lo + 1] - entry.lapStarts[lo] - pit)
        let fraction = path?.lapFraction(atTime: time) ?? time
        return CarState(progress: Double(lo) + min(fraction, 0.999_999), inPit: false)
    }

    /// 1-based lap the user is on.
    func userLap(at elapsed: TimeInterval) -> Int {
        min(laps, Int(state(of: Self.userCode, at: elapsed).progress) + 1)
    }

    /// Running order, leader first.
    func order(at elapsed: TimeInterval) -> [String] {
        entries.keys
            .map { (code: $0, progress: state(of: $0, at: elapsed).progress) }
            .sorted { ($0.progress, $1.code) > ($1.progress, $0.code) }
            .map(\.code)
    }

    func userPosition(at elapsed: TimeInterval) -> Int {
        (order(at: elapsed).firstIndex(of: Self.userCode) ?? 0) + 1
    }

    // MARK: - Result

    /// Final classification, "YOU" included: the running order at the flag.
    var classification: [String] { order(at: duration) }

    /// Seconds behind the winner at the flag: how long ago the winner passed
    /// the spot each car has reached.
    var gapsToWinner: [String: TimeInterval] {
        guard let winner = classification.first else { return [:] }
        return entries.keys.reduce(into: [:]) { gaps, code in
            guard code != winner else { gaps[code] = 0; return }
            let reached = state(of: code, at: duration).progress
            var lo = 0.0, hi = duration
            for _ in 0..<40 {
                let mid = (lo + hi) / 2
                if state(of: winner, at: mid).progress < reached { lo = mid } else { hi = mid }
            }
            gaps[code] = duration - hi
        }
    }

    /// Whole laps behind the winner at the flag.
    func lapsDown(_ code: String) -> Int {
        Int(Double(laps) - state(of: code, at: duration).progress)
    }

    /// Each car's quickest completed lap, pit laps excluded.
    var bestLaps: [String: TimeInterval] {
        entries.mapValues { entry in
            (0..<laps)
                .filter { entry.pitTimes[$0] == 0 && entry.lapStarts[$0 + 1] <= duration + 0.001 }
                .map { entry.lapStarts[$0 + 1] - entry.lapStarts[$0] }
                .min() ?? 0
        }
    }

    /// Marker colour for a classification code.
    static func colorHex(for code: String, userHex: String) -> String {
        if code == userCode { return userHex }
        return RivalGrid.all.first { $0.code == code }?.colorHex ?? "FFFFFF"
    }

    static func formatLap(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds) / 60
        let secs = seconds - Double(minutes * 60)
        return String(format: "%d:%06.3f", minutes, secs)
    }
}
