import SwiftUI
import UIKit

/// Where championship points turn into a quicker car.
struct GarageView: View {
    let team: Team

    @Environment(\.dismiss) private var dismiss
    private var garage: GarageStore { GarageStore.shared }
    private var livery: Color { PassThemeStore.shared.theme.vivid }
    private var ink: Color {
        PassTheme.luminance(livery.hexString()) > 0.45 ? Color(hex: "17171A") : .white
    }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    balance
                        .padding(.top, 18)
                    car
                        .frame(height: min(190, geo.size.width * 0.42))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                    VStack(spacing: 8) {
                        ForEach(CarPart.allCases) { part in
                            PartRow(part: part, livery: livery, ink: ink)
                        }
                    }
                    howToScore
                        .padding(.top, 20)
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, 24)
                .padding(.top, 14)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { backdrop.ignoresSafeArea() }
        .preferredColorScheme(.dark)
    }

    private var backdrop: some View {
        GeometryReader { geo in
            ZStack {
                Color(white: 0.04)
                // Garage floor light under the car, and the pass card's glow.
                RadialGradient(colors: [livery.opacity(0.3), .clear],
                               center: UnitPoint(x: 0.5, y: 0.33),
                               startRadius: 0, endRadius: geo.size.width * 0.75)
                RadialGradient(colors: [livery.opacity(0.22), .clear],
                               center: UnitPoint(x: 0.5, y: 1.1),
                               startRadius: 0, endRadius: geo.size.height * 0.45)
            }
        }
    }

    private var header: some View {
        HStack {
            Text("GARAGE")
                .font(.gilroy(28, .black))
                .foregroundStyle(.white)
            Spacer()
            Button {
                Haptics.impact(.light)
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(0.4), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.2), lineWidth: 1))
            }
            .accessibilityLabel("Close")
        }
    }

    private var balance: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(garage.balance)")
                .font(.gilroy(72, .black))
                .kerning(-2)
                .foregroundStyle(livery)
                .shadow(color: livery.opacity(0.4), radius: 22)
                .contentTransition(.numericText(value: Double(garage.balance)))
            VStack(alignment: .leading, spacing: 2) {
                Text("POINTS TO SPEND")
                    .font(.gilroy(12, .black)).kerning(1.5)
                    .foregroundStyle(.white)
                Text("\(garage.earned) earned in your career")
                    .font(.gilroy(12, .semiBold))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// The team's top-down car, nose to the right. Premium teams have no art
    /// yet, so the ivory car stands in, tinted to their livery.
    private var car: some View {
        GeometryReader { geo in
            let hasArt = UIImage(named: team.assetName) != nil
            Image(hasArt ? team.assetName : "team_ivory")
                .resizable()
                .scaledToFit()
                .saturation(hasArt ? 1 : 0)
                .colorMultiply(hasArt ? .white : livery)
                // Square art with the car filling ~95% of its height.
                .frame(width: geo.size.width, height: geo.size.width)
                .rotationEffect(.degrees(90))
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
                .shadow(color: .black.opacity(0.6), radius: 18, y: 14)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var howToScore: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("HOW TO SCORE")
                .font(.gilroy(11, .black)).kerning(1.5)
                .foregroundStyle(.white.opacity(0.7))
            Text("Finish a session to score: 25 points for a win, down to 6 for P7, plus 2 for every 5 minutes you stay locked in and 1 for fastest lap. Sessions under 25 minutes score less for position. A DNF scores nothing.")
                .font(.gilroy(13, .medium))
                .foregroundStyle(.white.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct PartRow: View {
    let part: CarPart
    let livery: Color
    let ink: Color

    private var garage: GarageStore { GarageStore.shared }
    private var level: Int { garage.upgrades[part] }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: part.icon)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(level > 0 ? livery : .white.opacity(0.6))
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 5) {
                Text(part.title.uppercased())
                    .font(.gilroy(15, .black))
                    .foregroundStyle(.white)
                Text(part.effect(at: level))
                    .font(.gilroy(12, .semiBold))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 2) {
                    ForEach(0..<CarPart.maxLevel, id: \.self) { index in
                        Slant(lean: 3)
                            .fill(index < level ? livery : .white.opacity(0.15))
                            .frame(width: 22, height: 7)
                    }
                }
                .padding(.top, 1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(part.title), level \(level) of \(CarPart.maxLevel). \(part.effect(at: level))")
            Spacer(minLength: 4)
            buyButton
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Slant(lean: 12).fill(.white.opacity(0.07)))
    }

    @ViewBuilder
    private var buyButton: some View {
        if let cost = garage.nextCost(part) {
            let affordable = garage.canAfford(part)
            Button {
                withAnimation(.spring(duration: 0.4, bounce: 0.3)) {
                    if garage.buy(part) { Haptics.success() }
                }
            } label: {
                VStack(spacing: 1) {
                    Text("\(cost)")
                        .font(.gilroy(18, .black))
                    Text("PTS")
                        .font(.gilroy(9, .black)).kerning(1)
                }
                .foregroundStyle(affordable ? ink : .white.opacity(0.4))
                .frame(width: 70, height: 48)
                .background(Slant(lean: 7).fill(affordable ? livery : .white.opacity(0.08)))
            }
            .disabled(!affordable)
            .accessibilityLabel("Upgrade \(part.title) for \(cost) points")
        } else {
            Text("MAX")
                .font(.gilroy(15, .black))
                .foregroundStyle(Theme.gold)
                .frame(width: 70, height: 48)
        }
    }
}
