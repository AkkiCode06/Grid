/// Session end, staged:
/// - **finished**: results/classification screen → Continue → cross-fade to
///   the pass stamped FINISHED → auto-fade back to the paddock.
/// - **dnf**: the pass is snipped in two and falls apart, then auto-returns.
import SwiftUI

private enum FinishStage {
    case results   // classification (finish) or DNF headline
    case pass      // stamped pass, briefly, before auto-return
}

struct FinishView: View {
    let pass: PassDetails
    let startDate: Date
    let result: RaceResult

    @Environment(SessionController.self) private var session
    @State private var stage: FinishStage = .results
    @State private var snip = false
    @State private var didAppear = false

    private var completedMinutes: Int {
        let completed = min(pass.durationSeconds, Date.now.timeIntervalSince(startDate))
        return max(0, Int(completed / 60))
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            switch stage {
            case .results:
                if result == .finished {
                    resultsScreen.transition(.opacity)
                } else {
                    dnfScreen.transition(.opacity)
                }
            case .pass:
                passScreen.transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.6), value: stage)
        .onAppear {
            guard !didAppear else { return }
            didAppear = true
            // Race-over haptic first.
            if result == .finished {
                Haptics.success()
            } else {
                Haptics.warning()
                // Kick off the snip after the headline reads.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    Haptics.impact(.rigid)
                    withAnimation(.easeIn(duration: 0.7)) { snip = true }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.6) {
                    session.dismissEnded()
                }
            }
        }
    }

    // MARK: - Finished: results

    @ViewBuilder
    private var resultsScreen: some View {
        if let race = session.race {
            ResultsView(pass: pass, race: race, completedMinutes: completedMinutes) {
                Haptics.impact(.medium)
                withAnimation { stage = .pass }
                // Pass lingers, then auto-returns to the grid.
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) {
                    session.dismissEnded()
                }
            }
        }
    }

    // MARK: - Finished: pass card (auto-returns)

    private var passScreen: some View {
        VStack(spacing: 20) {
            Spacer()
            PassCardView(
                model: PassCardModel(pass: pass),
                stamped: true,
                result: .finished
            )
            .padding(.horizontal, 44)
            Text("FILED IN YOUR RACE LOG")
                .font(.gilroy(11, .bold))
                .kerning(2)
                .foregroundStyle(Theme.textSecondary)
            Spacer()
        }
    }

    // MARK: - DNF: snipped pass

    private var dnfScreen: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "flag.slash.fill")
                .font(.system(size: 48))
                .foregroundStyle(Theme.raceRed)
            Text("DID NOT FINISH")
                .font(.gilroy(16, .black))
                .kerning(4)
                .foregroundStyle(Theme.raceRed)
            Text("RETIRED AFTER \(completedMinutes) MIN — UNCLASSIFIED")
                .font(.gilroy(11, .medium))
                .kerning(2)
                .foregroundStyle(Theme.textSecondary)

            SnippedPassView(
                model: PassCardModel(pass: pass),
                snip: snip
            )
            .padding(.horizontal, 44)
            .padding(.top, 8)

            Spacer()
        }
    }
}

/// The pass torn in two along a jagged cut: top half lifts and rotates,
/// bottom half drops. Two masked copies of the same card.
struct SnippedPassView: View {
    let model: PassCardModel
    let snip: Bool

    var body: some View {
        ZStack {
            // Bottom half
            PassCardView(model: model, stamped: true, result: .dnf)
                .mask(alignment: .bottom) {
                    GeometryReader { geo in
                        Rectangle().frame(height: geo.size.height * 0.52)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
                .offset(y: snip ? 34 : 0)
                .rotationEffect(.degrees(snip ? 2 : 0), anchor: .bottom)

            // Top half
            PassCardView(model: model, stamped: true, result: .dnf)
                .mask(alignment: .top) {
                    GeometryReader { geo in
                        Rectangle().frame(height: geo.size.height * 0.48)
                            .frame(maxHeight: .infinity, alignment: .top)
                    }
                }
                .offset(x: snip ? -10 : 0, y: snip ? -26 : 0)
                .rotationEffect(.degrees(snip ? -7 : 0), anchor: .bottom)
                .shadow(color: .black.opacity(snip ? 0.5 : 0), radius: 10, y: 6)
        }
        .overlay(alignment: .center) {
            if snip {
                // Torn edge highlight
                Rectangle()
                    .fill(.white.opacity(0.5))
                    .frame(height: 1.5)
                    .blur(radius: 1)
                    .padding(.horizontal, 20)
            }
        }
    }
}

/// Waving chequered flag drawn on a Canvas — no assets needed.
struct ChequeredFlagView: View {
    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                // Fill the whole frame with a waving checker.
                let cell = size.width / 10
                let columns = Int(ceil(size.width / cell)) + 1
                let rows = Int(ceil(size.height / cell)) + 2
                for row in 0..<rows {
                    for column in 0..<columns {
                        let wave = sin(t * 5 + Double(column) * 0.7) * 5
                        let rect = CGRect(
                            x: CGFloat(column) * cell,
                            y: CGFloat(row) * cell + wave - cell,
                            width: cell + 0.5,
                            height: cell + 0.5
                        )
                        let isBlack = (row + column) % 2 == 0
                        context.fill(
                            Path(rect),
                            with: .color(isBlack ? .black : .white)
                        )
                    }
                }
            }
        }
    }
}
