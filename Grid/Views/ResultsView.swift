import SwiftUI

/// The chequered-flag screen: the circuit you just raced, full-bleed, with
/// your finishing position in your livery and an F1-style timing tower.
/// Opens behind a chequered flag that whips away.
struct ResultsView: View {
    let pass: PassDetails
    let race: RaceSimulation
    let completedMinutes: Int
    let onContinue: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var flagGone = false
    @State private var heroIn = false
    @State private var towerIn = false

    private let order: [String]
    private let gaps: [String: TimeInterval]
    private let bestLaps: [String: TimeInterval]
    private let points: RacePoints

    init(pass: PassDetails, race: RaceSimulation, completedMinutes: Int,
         onContinue: @escaping () -> Void) {
        self.pass = pass
        self.race = race
        self.completedMinutes = completedMinutes
        self.onContinue = onContinue
        order = race.classification
        gaps = race.gapsToWinner
        bestLaps = race.bestLaps
        points = RacePoints(race: race)
    }

    // MARK: - Livery

    private var theme: PassTheme { PassThemeStore.shared.theme }
    private var livery: Color { theme.vivid }
    /// Readable print colour on top of the livery.
    private var ink: Color {
        PassTheme.luminance(livery.hexString()) > 0.45 ? Color(hex: "17171A") : .white
    }

    private var place: Int { (order.firstIndex(of: RaceSimulation.userCode) ?? 0) + 1 }
    private var heroColor: Color { place == 1 ? Theme.gold : livery }
    private var verdict: String {
        switch place {
        case 1: return "RACE WINNER"
        case 2, 3: return "PODIUM FINISH"
        default: return "CHEQUERED FLAG"
        }
    }

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            let compact = geo.size.height < 680
            ZStack {
                if landscape {
                    HStack(spacing: 28) {
                        VStack(alignment: .leading, spacing: 0) {
                            header
                            Spacer(minLength: 4)
                            hero(size: min(130, geo.size.height * 0.34))
                            Spacer(minLength: 4)
                            continueButton(compact: true)
                        }
                        VStack(spacing: 10) {
                            stats
                            tower(rowHeight: min(36, (geo.size.height - 110) / 7.6))
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        header
                        Spacer(minLength: 8)
                        hero(size: compact ? 120 : min(210, geo.size.height * 0.25))
                        stats
                            .padding(.top, compact ? 10 : 18)
                        tower(rowHeight: compact ? 32 : min(44, geo.size.height * 0.052))
                            .padding(.top, compact ? 12 : 20)
                        continueButton(compact: compact)
                            .padding(.top, compact ? 12 : 20)
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, compact ? 8 : 14)
                    .padding(.bottom, compact ? 12 : 6)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background { backdrop.ignoresSafeArea() }
        .overlay { flagWipe }
        .task { await reveal() }
    }

    private func reveal() async {
        guard !reduceMotion else {
            flagGone = true
            heroIn = true
            towerIn = true
            return
        }
        try? await Task.sleep(for: .seconds(0.7))
        withAnimation(.easeIn(duration: 0.55)) { flagGone = true }
        try? await Task.sleep(for: .seconds(0.35))
        withAnimation(.spring(duration: 0.5, bounce: 0.35)) { heroIn = true }
        try? await Task.sleep(for: .seconds(0.15))
        Haptics.impact(.heavy)
        towerIn = true
    }

    // MARK: - Backdrop

    private var backdrop: some View {
        ZStack {
            Theme.background
            if CircuitGeo.coordinates(for: pass.circuit.id) != nil {
                CircuitFlyoverView(circuitID: pass.circuit.id, dualMode: true)
                    .allowsHitTesting(false)
            } else {
                LinearGradient(
                    colors: pass.circuit.skyColors.map { Color(hex: $0).opacity(0.5) },
                    startPoint: .top, endPoint: .bottom
                )
            }
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.7), location: 0),
                    .init(color: .black.opacity(0.4), location: 0.18),
                    .init(color: .black.opacity(0.75), location: 0.45),
                    .init(color: Color(white: 0.03).opacity(0.96), location: 0.7),
                ],
                startPoint: .top, endPoint: .bottom
            )
            // The pass card's glow: livery light coming up from below.
            GeometryReader { geo in
                RadialGradient(
                    colors: [livery.opacity(0.34), .clear],
                    center: UnitPoint(x: 0.5, y: 1.1),
                    startRadius: 0, endRadius: geo.size.height * 0.5
                )
            }
        }
    }

    private var flagWipe: some View {
        GeometryReader { geo in
            ChequeredFlagView()
                .frame(width: geo.size.width * 1.5, height: geo.size.height * 1.4)
                .rotationEffect(.degrees(-8))
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
                .offset(x: flagGone ? geo.size.width * 1.7 : 0,
                        y: flagGone ? -geo.size.height * 0.2 : 0)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .opacity(reduceMotion ? 0 : 1)
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center) {
            Text("GRID")
                .font(.gilroy(28, .black)).italic()
                .foregroundStyle(.white)
            Spacer()
            Text(pass.sessionLabel)
                .font(.gilroy(11, .bold))
                .kerning(2)
                .foregroundStyle(.white.opacity(0.6))
        }
    }

    // MARK: - Hero

    private func hero(size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verdict)
                .font(.gilroy(13, .black))
                .kerning(3)
                .foregroundStyle(place == 1 ? Color(hex: "17171A") : ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(heroColor, in: Slant(lean: 8))

            HStack(alignment: .center, spacing: 0) {
                Text("P\(place)")
                    .font(.gilroy(size, .black))
                    .kerning(-size * 0.04)
                    .foregroundStyle(heroColor)
                    .shadow(color: heroColor.opacity(0.45), radius: 30)
                    .lineLimit(1)
                    .fixedSize()
                    // Gilroy carries deep built-in leading; trim to the glyphs.
                    .frame(height: size * 0.86)
                    // Gilroy has no italic: rake the number by hand.
                    .transformEffect(CGAffineTransform(a: 1, b: 0, c: -0.16, d: 1, tx: size * 0.12, ty: 0))
                    .padding(.trailing, size * 0.2)
                TrackOutlineShape(circuitID: pass.circuit.id)
                    .trim(from: 0, to: heroIn ? 1 : 0)
                    .stroke(.white.opacity(0.9),
                            style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .shadow(color: .black.opacity(0.5), radius: 6)
                    .frame(maxWidth: .infinity)
                    .frame(height: size * 0.72)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 1.6), value: heroIn)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, size * 0.04)

            HStack(spacing: 8) {
                Text(pass.circuit.flag)
                Text(pass.circuit.name)
                    .font(.gilroy(20, .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .scaleEffect(heroIn ? 1 : 1.25, anchor: .leading)
        .opacity(heroIn ? 1 : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(verdict). You finished position \(place) of \(order.count) at \(pass.circuit.name).")
    }

    // MARK: - Stats

    private var stats: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 0) {
                stat("FOCUSED", "\(completedMinutes) MIN")
                stat("LAPS", "\(pass.totalLaps)")
                stat("BEST LAP", RaceSimulation.formatLap(bestLaps[RaceSimulation.userCode] ?? 0))
                stat("POINTS", "+\(points.total)", color: Theme.gold)
            }
            Text(pointsBreakdown)
                .font(.gilroy(11, .bold))
                .foregroundStyle(Theme.gold.opacity(0.85))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .opacity(heroIn ? 1 : 0)
    }

    private var pointsBreakdown: String {
        var parts = ["\(points.finish) for P\(place)", "\(points.focus) for focus time"]
        if points.fastestLap > 0 { parts.append("\(points.fastestLap) for fastest lap") }
        return parts.joined(separator: "  +  ")
    }

    private func stat(_ title: String, _ value: String, color: Color = .white) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.gilroy(9, .bold))
                .kerning(1.2)
                .foregroundStyle(.white.opacity(0.5))
            Text(value)
                .font(.gilroy(15, .heavy))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Timing tower

    private func tower(rowHeight: CGFloat) -> some View {
        let fastest = bestLaps.values.min()
        return VStack(spacing: 3) {
            HStack(spacing: 0) {
                Text("CLASSIFICATION")
                Spacer()
                Text("GAP").frame(width: 76, alignment: .trailing)
                Text("BEST").frame(width: 78, alignment: .trailing)
            }
            .font(.gilroy(9, .bold))
            .kerning(1.2)
            .foregroundStyle(.white.opacity(0.5))
            .padding(.horizontal, 14)
            .padding(.bottom, 3)

            ForEach(Array(order.enumerated()), id: \.element) { index, code in
                row(index: index, code: code, isFastest: bestLaps[code] == fastest)
                    .frame(height: rowHeight)
                    .offset(x: towerIn ? 0 : -60)
                    .opacity(towerIn ? 1 : 0)
                    .animation(
                        reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.2).delay(Double(index) * 0.06),
                        value: towerIn
                    )
            }
        }
    }

    private func row(index: Int, code: String, isFastest: Bool) -> some View {
        let isUser = code == RaceSimulation.userCode
        let print = isUser ? ink : Color.white
        let name = isUser
            ? pass.driverName.uppercased()
            : (RivalGrid.all.first { $0.code == code }?.name.uppercased() ?? code)
        return HStack(spacing: 0) {
            Text("\(index + 1)")
                .font(.gilroy(16, .black)).italic()
                .foregroundStyle(index == 0 && !isUser ? Theme.gold : print)
                .frame(width: 24, alignment: .leading)
            Slant(lean: 3)
                .fill(isUser ? ink : Color(hex: RaceSimulation.colorHex(for: code, userHex: theme.accentHex)))
                .frame(width: 7, height: 16)
                .padding(.trailing, 10)
            Text(name)
                .font(.gilroy(15, isUser ? .black : .bold))
                .foregroundStyle(print)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 8)
            Text(index == 0 ? "WINNER" : gapText(code))
                .font(.gilroy(13, .bold))
                .foregroundStyle(print.opacity(isUser ? 1 : 0.85))
                .frame(width: 76, alignment: .trailing)
            Text(RaceSimulation.formatLap(bestLaps[code] ?? 0))
                .font(.gilroy(13, .bold))
                // Fastest lap of the race: purple, as on any timing screen.
                .foregroundStyle(isFastest && !isUser ? Color(hex: "C58BFF") : print.opacity(isUser ? 1 : 0.6))
                .frame(width: 78, alignment: .trailing)
        }
        .monospacedDigit()
        .padding(.horizontal, 14)
        .frame(maxHeight: .infinity)
        .background {
            if isUser {
                Slant(lean: 8).fill(livery)
                    .shadow(color: livery.opacity(0.4), radius: 14)
            } else {
                Slant(lean: 8).fill(.white.opacity(0.07))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func gapText(_ code: String) -> String {
        let lapsDown = race.lapsDown(code)
        guard lapsDown == 0 else { return lapsDown == 1 ? "+1 LAP" : "+\(lapsDown) LAPS" }
        let gap = gaps[code] ?? 0
        return gap < 60 ? String(format: "+%.3f", gap) : "+" + RaceSimulation.formatLap(gap)
    }

    // MARK: - Continue

    private func continueButton(compact: Bool) -> some View {
        Button(action: onContinue) {
            HStack {
                Image(systemName: "flag.checkered")
                Text("BACK TO THE PADDOCK")
                    .kerning(1.5)
            }
            .font(.gilroy(15, .bold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, compact ? 14 : 18)
            .background(Theme.raceRed, in: RoundedRectangle(cornerRadius: 16))
            .foregroundStyle(.white)
            .shadow(color: Theme.raceRed.opacity(0.4), radius: 8, y: 4)
        }
    }
}

/// A bar with both ends raked forward, echoing the pass card's slash.
struct Slant: Shape {
    let lean: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + lean, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - lean, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
