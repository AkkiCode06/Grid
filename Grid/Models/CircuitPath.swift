import Foundation
import CoreLocation

/// One racing lap of a real circuit, shared by the map camera and the 2D
/// tracker so both always show the car in the same place.
///
/// Distances are "lap fractions": 0 is the start/finish line, increasing in
/// racing direction. The raw CircuitGeo polylines don't all begin at the line
/// (or run the right way round), so `outlineFraction` converts back to them.
struct CircuitPath {
    let length: Double
    private let samples: [CLLocationCoordinate2D]
    private let startOffset: Double
    private let reversed: Bool
    /// Share of the lap time elapsed on reaching each sample (count + 1 values).
    private let timeAtSample: [Double]

    private static var cache: [String: CircuitPath] = [:]

    static func path(for circuitID: String) -> CircuitPath? {
        if let cached = cache[circuitID] { return cached }
        guard let coords = CircuitGeo.coordinates(for: circuitID), coords.count > 2 else { return nil }
        let path = CircuitPath(circuitID: circuitID, coords: coords)
        cache[circuitID] = path
        return path
    }

    /// Polylines that start somewhere other than today's start/finish line.
    private static let startLines: [String: CLLocationCoordinate2D] = [
        "monteCarlo": CLLocationCoordinate2D(latitude: 43.7347, longitude: 7.4213),
        "midlands": CLLocationCoordinate2D(latitude: 52.0692, longitude: -1.0222),
    ]
    /// Polylines drawn against the racing direction.
    private static let reversedCircuits: Set<String> = ["bayCity"]

    private init(circuitID: String, coords: [CLLocationCoordinate2D]) {
        // Project to local metres.
        let origin = coords[0]
        let metresPerLat = 110_950.0
        let metresPerLon = 111_320.0 * cos(origin.latitude * .pi / 180)
        func project(_ c: CLLocationCoordinate2D) -> SIMD2<Double> {
            SIMD2((c.longitude - origin.longitude) * metresPerLon,
                  (c.latitude - origin.latitude) * metresPerLat)
        }
        func distance(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
            hypot(a.x - b.x, a.y - b.y)
        }

        var points = coords.map(project)
        if distance(points[0], points[points.count - 1]) > 0.5 { points.append(points[0]) }
        var cumulative = [0.0]
        for i in 1..<points.count {
            cumulative.append(cumulative[i - 1] + distance(points[i - 1], points[i]))
        }
        let total = cumulative[cumulative.count - 1]

        // Resample evenly (~5 m).
        let count = max(200, Int(total / 5))
        let step = total / Double(count)
        var even: [SIMD2<Double>] = []
        var segment = 1
        for i in 0..<count {
            let target = Double(i) * step
            while segment < points.count - 1 && cumulative[segment] < target { segment += 1 }
            let span = cumulative[segment] - cumulative[segment - 1]
            let t = span > 0 ? (target - cumulative[segment - 1]) / span : 0
            even.append(points[segment - 1] + (points[segment] - points[segment - 1]) * t)
        }

        // Rotate/flip so index 0 is the start line, in racing direction.
        var startIndex = 0
        if let line = Self.startLines[circuitID] {
            let target = project(line)
            startIndex = even.indices.min { distance(even[$0], target) < distance(even[$1], target) } ?? 0
        }
        let isReversed = Self.reversedCircuits.contains(circuitID)
        let ordered = (0..<count).map { i in
            even[((startIndex + (isReversed ? -i : i)) % count + count) % count]
        }

        // Round off the polyline's kinks into drivable corners.
        let sigma = 12.0 / step
        let radius = Int((sigma * 3).rounded(.up))
        let kernel = (-radius...radius).map { exp(-0.5 * pow(Double($0) / sigma, 2)) }
        let kernelSum = kernel.reduce(0, +)
        let smooth = (0..<count).map { i -> SIMD2<Double> in
            var sum = SIMD2<Double>(0, 0)
            for (k, weight) in kernel.enumerated() {
                sum += ordered[(i + k - radius + count) % count] * weight
            }
            return sum / kernelSum
        }

        length = total
        startOffset = Double(startIndex) / Double(count)
        reversed = isReversed
        samples = smooth.map {
            CLLocationCoordinate2D(latitude: origin.latitude + $0.y / metresPerLat,
                                   longitude: origin.longitude + $0.x / metresPerLon)
        }
        timeAtSample = Self.lapTimeShares(points: smooth, step: step)
    }

    // MARK: - Speed profile

    /// Point-mass lap simulation: cornering grip limits speed through each
    /// bend, then braking and engine power limit how it gets there. Only the
    /// shape matters — the result is normalised, and real lap times scale it.
    private static func lapTimeShares(points: [SIMD2<Double>], step: Double) -> [Double] {
        let speeds = speedProfile(points: points, step: step)
        var shares = [0.0]
        for i in speeds.indices {
            let average = (speeds[i] + speeds[(i + 1) % speeds.count]) / 2
            shares.append(shares[i] + step / average)
        }
        let total = shares[shares.count - 1]
        return shares.map { $0 / total }
    }

    /// Speed in m/s at each sample, for a flying lap.
    static func speedProfile(points: [SIMD2<Double>], step: Double) -> [Double] {
        let n = points.count
        let topSpeed = 92.0
        func grip(_ v: Double) -> Double { min(48, 18 + 0.006 * v * v) }

        var speed = (0..<n).map { i -> Double in
            let a = points[(i - 2 + n) % n], b = points[i], c = points[(i + 2) % n]
            let u = b - a, w = c - b
            let turn = abs(atan2(u.x * w.y - u.y * w.x, u.x * w.x + u.y * w.y))
            let curvature = turn / max(0.1, (hypot(u.x, u.y) + hypot(w.x, w.y)) / 2)
            // Solve v² · curvature = 18 + 0.006 v², within the grip cap.
            let aero = curvature - 0.006
            let v = aero > 0 ? (18 / aero).squareRoot() : topSpeed
            return min(topSpeed, v, (48 / max(curvature, 1e-6)).squareRoot())
        }
        // Two laps each way so the limits carry across the start line.
        for i in 0..<(2 * n) {
            let v = speed[i % n]
            let acceleration = max(0, min(13, 870 / v) - 0.00112 * v * v)
            speed[(i + 1) % n] = min(speed[(i + 1) % n], (v * v + 2 * acceleration * step).squareRoot())
        }
        for i in stride(from: 2 * n, to: 0, by: -1) {
            let v = speed[i % n]
            speed[(i - 1) % n] = min(speed[(i - 1) % n], (v * v + 2 * grip(v) * step).squareRoot())
        }
        return speed
    }

    /// Where the car is (lap fraction) after `time` (0...1) of its lap time:
    /// quick along the straights, slow through the hairpins.
    func lapFraction(atTime time: Double) -> Double {
        let t = min(1, max(0, time))
        var lo = 0, hi = timeAtSample.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if timeAtSample[mid] < t { lo = mid + 1 } else { hi = mid }
        }
        guard lo > 0 else { return 0 }
        let span = timeAtSample[lo] - timeAtSample[lo - 1]
        let part = span > 0 ? (t - timeAtSample[lo - 1]) / span : 0
        return (Double(lo - 1) + part) / Double(samples.count)
    }

    // MARK: - Lookup

    func coordinate(at lapFraction: Double) -> CLLocationCoordinate2D {
        let scaled = Self.wrap(lapFraction) * Double(samples.count)
        let index = Int(scaled) % samples.count
        let a = samples[index], b = samples[(index + 1) % samples.count]
        let t = scaled - scaled.rounded(.down)
        return CLLocationCoordinate2D(
            latitude: a.latitude + (b.latitude - a.latitude) * t,
            longitude: a.longitude + (b.longitude - a.longitude) * t
        )
    }

    /// The same spot as a fraction along the TrackOutlines polyline.
    func outlineFraction(at lapFraction: Double) -> Double {
        Self.wrap(startOffset + (reversed ? -lapFraction : lapFraction))
    }

    private static func wrap(_ f: Double) -> Double { f - f.rounded(.down) }
}
