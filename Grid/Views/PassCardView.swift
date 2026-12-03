import SwiftUI

/// The data a pass card renders — buildable from a live PassDetails or a
/// stored RaceRecord (Race Log).
struct PassCardModel {
    let circuitID: String
    let circuitName: String
    let flag: String
    let country: String
    let teamName: String
    let driverName: String
    let sessionNumber: Int
    let date: Date
    let totalLaps: Int
    let durationSeconds: TimeInterval

    init(pass: PassDetails) {
        circuitID = pass.circuit.id
        circuitName = pass.circuit.name
        flag = pass.circuit.flag
        country = pass.circuit.country
        teamName = pass.team.name
        driverName = pass.driverName
        sessionNumber = pass.sessionNumber
        date = pass.issuedAt
        totalLaps = pass.totalLaps
        durationSeconds = pass.durationSeconds
    }

    init(record: RaceRecord) {
        let circuit = CircuitLibrary.circuit(id: record.circuitID)
        circuitID = record.circuitID
        circuitName = record.circuitName
        flag = circuit?.flag ?? "🏁"
        country = circuit?.country ?? ""
        teamName = record.teamName
        driverName = record.driverName
        sessionNumber = record.sessionNumber
        date = record.startDate
        totalLaps = record.totalLaps
        durationSeconds = record.plannedSeconds
    }

    var sessionLabel: String { String(format: "SESSION %03d", sessionNumber) }
}

/// The paddock pass — a dark membership-style card, sibling of the Pro
/// card, lit by the driver's livery: accent glow and slash, circuit
/// watermark, the driver's real signature and a holo sticker. Colours and
/// wording come from the user's PassTheme. `stamped` prints the name and
/// signs it; `result` adds the FINISHED / DNF stamp; `shimmer` runs the
/// hologram sweep once.
struct PassCardView: View {
    let model: PassCardModel
    var stamped: Bool = false
    var result: RaceResult? = nil
    var shimmer: Bool = false
    /// Gyro-reactive tilt + moving reflections (start MotionTilt.shared
    /// on the presenting screen).
    var motionShine: Bool = false
    /// Set for live previews (Pass Studio); defaults to the saved theme.
    var themeOverride: PassTheme? = nil
    /// Pass Studio edit mode: parts wiggle and become tappable.
    var editing: Bool = false
    var selectedPart: PassPart? = nil
    var onSelectPart: ((PassPart) -> Void)? = nil

    @State private var shimmerPhase: CGFloat = -0.6
    @State private var wigglePhase: Double = 0
    @State private var signProgress: CGFloat = 0

    private var theme: PassTheme { themeOverride ?? PassThemeStore.shared.theme }

    var body: some View {
        GeometryReader { geo in
            if motionShine {
                let tilt = MotionTilt.shared
                card(width: geo.size.width)
                    .rotation3DEffect(
                        .degrees(tilt.roll * 14),
                        axis: (x: 0, y: 1, z: 0),
                        perspective: 0.55
                    )
                    .rotation3DEffect(
                        .degrees(-tilt.pitch * 12),
                        axis: (x: 1, y: 0, z: 0),
                        perspective: 0.55
                    )
            } else {
                card(width: geo.size.width)
            }
        }
        .aspectRatio(0.72, contentMode: .fit)
    }

    private func card(width w: CGFloat) -> some View {
        let radius = w * 0.07
        return ZStack {
            base(w)

            if theme.showTrackOutline {
                TrackOutlineShape(circuitID: model.circuitID)
                    .stroke(theme.track.opacity(0.07), lineWidth: 1.5)
                    .frame(width: w * 0.72, height: w * 0.52)
                    .offset(y: w * 0.12)
            }

            PassSlash()
                .fill(theme.highlight)
                .frame(height: w * 0.10)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, w * 0.32)
                .opacity(0.9)

            VStack(alignment: .leading, spacing: 0) {
                header(w)
                Spacer(minLength: w * 0.2)
                driverBlock(w)
                Spacer(minLength: w * 0.05)
                details(w)
                Spacer(minLength: w * 0.05)
                bottomRow(w)
            }
            .padding(.horizontal, w * 0.075)
            .padding(.top, w * 0.075)
            .padding(.bottom, w * 0.07)
        }
        .clipShape(RoundedRectangle(cornerRadius: radius))
        .overlay(
            RoundedRectangle(cornerRadius: radius)
                .strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.25), theme.highlight.opacity(0.45)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1
                )
        )
        .overlay(resultStamp(w))
        .overlay(hologramSweep)
        .overlay(motionGlare)
        .clipShape(RoundedRectangle(cornerRadius: radius))
        .modifier(editableModifier(.card, radius: radius))
        .shadow(color: theme.highlight.opacity(0.22), radius: 26, y: 12)
        .shadow(color: .black.opacity(0.55), radius: 16, y: 8)
        .onChange(of: shimmer) { _, active in
            guard active else { return }
            shimmerPhase = -0.6
            withAnimation(.easeInOut(duration: 1.0)) {
                shimmerPhase = 1.6
            }
        }
        .onChange(of: stamped) { _, isStamped in
            guard isStamped else { return }
            signProgress = 0
            withAnimation(.easeOut(duration: 1.3).delay(0.35)) { signProgress = 1 }
        }
        .onAppear {
            if stamped { signProgress = 1 }
            if editing {
                withAnimation(.easeInOut(duration: 0.16).repeatForever(autoreverses: true)) {
                    wigglePhase = 1
                }
            }
        }
    }

    /// Near-black stock with the livery glowing up from the bottom edge.
    private func base(_ w: CGFloat) -> some View {
        Color(white: 0.05)
            .overlay(
                RadialGradient(
                    colors: [theme.highlight.opacity(0.5), .clear],
                    center: UnitPoint(x: 0.5, y: 1.15),
                    startRadius: 0, endRadius: w * 1.2
                )
            )
            .overlay(textureOverlay(w))
    }

    /// Surface finish overlays for gloss / carbon / holographic.
    @ViewBuilder
    private func textureOverlay(_ w: CGFloat) -> some View {
        switch theme.texture {
        case .matte:
            EmptyView()
        case .gloss:
            LinearGradient(
                colors: [.white.opacity(0.12), .clear, .clear, .white.opacity(0.04)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            .allowsHitTesting(false)
        case .carbon:
            Canvas { ctx, size in
                let step: CGFloat = 4
                var y: CGFloat = 0
                while y < size.height {
                    var x: CGFloat = (Int(y / step) % 2 == 0) ? 0 : step / 2
                    while x < size.width {
                        ctx.fill(
                            Path(CGRect(x: x, y: y, width: step * 0.5, height: step * 0.5)),
                            with: .color(.white.opacity(0.05))
                        )
                        x += step
                    }
                    y += step
                }
            }
            .allowsHitTesting(false)
        case .holographic:
            HolographicSheen()
                .opacity(0.7)
                .allowsHitTesting(false)
        }
    }

    /// Configures the wiggle + selectable affordance for a part.
    func editableModifier(_ part: PassPart, radius: CGFloat = 6) -> EditablePartModifier {
        EditablePartModifier(
            active: editing,
            selected: selectedPart == part,
            wiggle: wigglePhase,
            cornerRadius: radius,
            onTap: { onSelectPart?(part) }
        )
    }

    // MARK: - Pieces

    private func header(_ w: CGFloat) -> some View {
        HStack(alignment: .top) {
            Image("grid_logo")
                .resizable().scaledToFit()
                .frame(width: w * 0.14)
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text("GRID")
                    .font(.gilroy(w * 0.11, .black)).italic()
                    .foregroundStyle(.white)
                Text(theme.headline.uppercased())
                    .font(.gilroy(w * 0.034, .heavy))
                    .kerning(w * 0.01)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(theme.highlight)
                    .modifier(editableModifier(.headline))
            }
        }
    }

    private func driverBlock(_ w: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: w * 0.006) {
            label("DRIVER", w)
            ZStack(alignment: .leading) {
                if stamped {
                    Text(model.driverName.uppercased())
                        .foregroundStyle(.white)
                        .transition(.scale(scale: 1.6, anchor: .leading).combined(with: .opacity))
                } else {
                    Text("HOLD TO STAMP")
                        .foregroundStyle(.white.opacity(0.18))
                        .transition(.opacity)
                }
            }
            .font(.gilroy(w * 0.095, .black))
            .fontWidth(.condensed)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .animation(.spring(duration: 0.35, bounce: 0.4), value: stamped)
        }
    }

    private func details(_ w: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: w * 0.03) {
            VStack(alignment: .leading, spacing: w * 0.006) {
                label("CIRCUIT", w)
                HStack(spacing: w * 0.015) {
                    Text(model.flag).font(.system(size: w * 0.04))
                    value(model.circuitName.uppercased(), w)
                }
            }
            HStack(alignment: .top, spacing: 0) {
                cell("TEAM", model.teamName.uppercased(), w)
                if theme.showSessionNumber {
                    cell("SESSION", String(format: "%03d", model.sessionNumber), w)
                }
            }
            HStack(alignment: .top, spacing: 0) {
                cell("RACE", "\(Int(model.durationSeconds / 60)) MIN · \(model.totalLaps) LAPS", w)
                if let dateText = theme.dateStyle.text(for: model.date) {
                    cell("ISSUED", dateText.uppercased(), w)
                }
            }
        }
        .modifier(editableModifier(.details))
    }

    private func bottomRow(_ w: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: w * 0.03) {
            VStack(alignment: .leading, spacing: w * 0.02) {
                HStack(spacing: w * 0.02) {
                    if theme.showTrackOutline {
                        TrackOutlineShape(circuitID: model.circuitID)
                            .stroke(theme.track.opacity(0.8), lineWidth: w * 0.006)
                            .frame(width: w * 0.09, height: w * 0.07)
                            .modifier(editableModifier(.track))
                    }
                    Text(theme.eventText.uppercased())
                        .font(.gilroy(w * 0.024, .bold))
                        .kerning(w * 0.004)
                        .lineLimit(2)
                        .foregroundStyle(.white.opacity(0.45))
                        .modifier(editableModifier(.event))
                }
                if theme.showBarcode {
                    BarcodeStripView(seed: model.sessionNumber &* 31 &+ model.driverName.hashValue)
                        .frame(width: w * 0.3, height: w * 0.065)
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: w * 0.008) {
                SignatureView(
                    progress: stamped ? signProgress : 0,
                    lineWidth: max(1.2, w * 0.006),
                    alignment: .trailing,
                    fallbackName: model.driverName
                )
                .frame(width: w * 0.24, height: w * 0.11)
                Text("SIGNED")
                    .font(.gilroy(w * 0.022, .bold))
                    .kerning(w * 0.008)
                    .foregroundStyle(.white.opacity(stamped ? 0.35 : 0.15))
            }
            HolographicSticker(tint: theme.foil)
                .frame(width: w * 0.19, height: w * 0.19)
                .modifier(editableModifier(.sticker, radius: w * 0.1))
        }
    }

    private func label(_ text: String, _ w: CGFloat) -> some View {
        Text(text)
            .font(.gilroy(w * 0.026, .bold))
            .kerning(w * 0.008)
            .foregroundStyle(.white.opacity(0.4))
    }

    private func value(_ text: String, _ w: CGFloat) -> some View {
        Text(text)
            .font(.gilroy(w * 0.042, .heavy))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.55)
    }

    private func cell(_ title: String, _ text: String, _ w: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: w * 0.006) {
            label(title, w)
            value(text, w)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Moving specular highlight + faint iridescence driven by device tilt.
    @ViewBuilder
    private var motionGlare: some View {
        if motionShine {
            let tilt = MotionTilt.shared
            GeometryReader { geo in
                ZStack {
                    LinearGradient(
                        colors: [.clear, .white.opacity(0.18), .clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(width: geo.size.width * 0.75)
                    .rotationEffect(.degrees(18))
                    .offset(
                        x: tilt.roll * geo.size.width * 1.3,
                        y: tilt.pitch * geo.size.height * 0.5
                    )
                    LinearGradient(
                        colors: [.cyan.opacity(0.08), .clear, .pink.opacity(0.08)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .offset(x: -tilt.roll * geo.size.width * 0.7)
                }
            }
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func resultStamp(_ w: CGFloat) -> some View {
        if let result {
            let color = result == .finished ? Color.green : Color(hex: "E10A17")
            Text(result.rawValue)
                .font(.gilroy(w * 0.11, .black))
                .kerning(4)
                .foregroundStyle(color)
                .padding(.horizontal, w * 0.045)
                .padding(.vertical, w * 0.02)
                .overlay(
                    RoundedRectangle(cornerRadius: w * 0.025)
                        .strokeBorder(color, lineWidth: w * 0.01)
                )
                .rotationEffect(.degrees(-12))
                .opacity(0.9)
        }
    }

    private var hologramSweep: some View {
        GeometryReader { geo in
            LinearGradient(
                colors: [.clear, .white.opacity(0.28), .cyan.opacity(0.18), .clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: geo.size.width * 0.45)
            .rotationEffect(.degrees(18))
            .offset(x: shimmerPhase * geo.size.width)
        }
        .allowsHitTesting(false)
    }
}

/// Diagonal parallelogram used as the accent slash on both cards.
struct PassSlash: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let skew = rect.height * 0.9
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY - skew))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - skew))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// Deterministic fake barcode for texture — same pass always renders the
/// same bars.
struct BarcodeStripView: View {
    let seed: Int

    var body: some View {
        Canvas { context, size in
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .color(.white)
            )
            var state = UInt64(bitPattern: Int64(seed == 0 ? 42 : seed))
            var x: CGFloat = 6
            while x < size.width - 6 {
                state = state &* 6364136223846793005 &+ 1442695040888963407
                let barWidth = CGFloat((state >> 33) % 3 + 1)
                let gap = CGFloat((state >> 40) % 3 + 1)
                context.fill(
                    Path(CGRect(x: x, y: 5, width: barWidth, height: size.height - 10)),
                    with: .color(.black)
                )
                x += barWidth + gap
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

/// Wraps an editable region of the pass: in edit mode it wiggles subtly and
/// becomes tappable, with a dashed selection ring when active.
struct EditablePartModifier: ViewModifier {
    let active: Bool
    let selected: Bool
    let wiggle: Double
    var cornerRadius: CGFloat = 6
    let onTap: () -> Void

    func body(content: Content) -> some View {
        if active {
            content
                .rotationEffect(.degrees(selected ? 0 : (wiggle - 0.5) * 1.4))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(
                            style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])
                        )
                        .foregroundStyle(selected ? Color.white : Color.white.opacity(0.4))
                        .padding(-3)
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    Haptics.impact(.light)
                    onTap()
                }
        } else {
            content
        }
    }
}

/// Radiant holographic sheen. Slow drifting rainbow bands.
struct HolographicSheen: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let shift = CGFloat(sin(t * 0.6)) * 0.5
            LinearGradient(
                colors: [
                    .pink.opacity(0.28), .purple.opacity(0.22), .cyan.opacity(0.26),
                    .green.opacity(0.20), .yellow.opacity(0.24), .pink.opacity(0.28),
                ],
                startPoint: UnitPoint(x: 0.0 + shift, y: 0.0),
                endPoint: UnitPoint(x: 1.0 + shift, y: 1.0)
            )
            .blendMode(.overlay)
        }
    }
}
