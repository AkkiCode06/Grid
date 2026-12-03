import SwiftUI

/// A hand-drawn signature: strokes of points normalised into its own
/// bounding box (0...1 on both axes), plus that box's aspect ratio so it
/// can be redrawn at any size without distortion.
struct Signature: Codable, Equatable {
    var strokes: [[CGPoint]]
    var aspectRatio: CGFloat

    /// Normalises raw pad-space strokes. Returns nil for an empty drawing.
    init?(rawStrokes: [[CGPoint]]) {
        let points = rawStrokes.flatMap { $0 }
        guard let first = points.first else { return nil }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in points {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        let width = max(maxX - minX, 1)
        let height = max(maxY - minY, 1)
        strokes = rawStrokes.filter { !$0.isEmpty }.map { stroke in
            stroke.map { CGPoint(x: ($0.x - minX) / width, y: ($0.y - minY) / height) }
        }
        aspectRatio = width / height
    }
}

@Observable
final class SignatureStore {
    static let shared = SignatureStore()

    private(set) var signature: Signature?

    private static let key = "driverSignature"

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key) {
            signature = try? JSONDecoder().decode(Signature.self, from: data)
        }
    }

    func save(_ signature: Signature) {
        self.signature = signature
        if let data = try? JSONEncoder().encode(signature) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

/// Smoothed path through signature strokes, fitted into the rect with its
/// aspect ratio intact. Trim it to animate the pen writing it in.
struct SignatureShape: Shape {
    let signature: Signature
    var alignment: HorizontalAlignment = .center

    func path(in rect: CGRect) -> Path {
        let aspect = max(signature.aspectRatio, 0.01)
        var size = CGSize(width: rect.width, height: rect.width / aspect)
        if size.height > rect.height {
            size = CGSize(width: rect.height * aspect, height: rect.height)
        }
        let originX: CGFloat
        switch alignment {
        case .leading: originX = rect.minX
        case .trailing: originX = rect.maxX - size.width
        default: originX = rect.midX - size.width / 2
        }
        let origin = CGPoint(x: originX, y: rect.midY - size.height / 2)
        func place(_ p: CGPoint) -> CGPoint {
            CGPoint(x: origin.x + p.x * size.width, y: origin.y + p.y * size.height)
        }

        var path = Path()
        for stroke in signature.strokes {
            let pts = stroke.map(place)
            guard let first = pts.first else { continue }
            path.move(to: first)
            if pts.count == 1 {
                path.addLine(to: CGPoint(x: first.x + 0.5, y: first.y + 0.5))
                continue
            }
            // Quadratic segments through the midpoints keep a fast finger
            // stroke from looking polygonal.
            for i in 1..<pts.count {
                let mid = CGPoint(x: (pts[i - 1].x + pts[i].x) / 2,
                                  y: (pts[i - 1].y + pts[i].y) / 2)
                path.addQuadCurve(to: mid, control: pts[i - 1])
            }
            path.addLine(to: pts[pts.count - 1])
        }
        return path
    }
}

/// The driver's signature in ink. `progress` 0→1 writes it in. Falls back
/// to the name in a script face when the driver hasn't signed yet.
struct SignatureView: View {
    var progress: CGFloat = 1
    var color: Color = .white
    var lineWidth: CGFloat = 2
    var alignment: HorizontalAlignment = .center
    var fallbackName: String = ""

    var body: some View {
        if let signature = SignatureStore.shared.signature {
            SignatureShape(signature: signature, alignment: alignment)
                .trim(from: 0, to: progress)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth,
                                                  lineCap: .round, lineJoin: .round))
        } else {
            GeometryReader { geo in
                Text(fallbackName)
                    .font(.custom("SnellRoundhand-Bold", size: geo.size.height * 0.8))
                    .lineLimit(1)
                    .minimumScaleFactor(0.3)
                    .foregroundStyle(color)
                    .frame(width: geo.size.width, height: geo.size.height,
                           alignment: Alignment(horizontal: alignment, vertical: .center))
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: geo.size.width * progress)
                    }
            }
        }
    }
}

/// Finger signing surface: a baseline with an ×, live ink, and a clear
/// button. Reports the raw strokes as they change.
struct SignaturePad: View {
    @Binding var strokes: [[CGPoint]]
    var ink: Color = .white

    @State private var current: [CGPoint] = []

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 20)
                .fill(.white.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .strokeBorder(.white.opacity(0.12), lineWidth: 1)
                )

            HStack(alignment: .lastTextBaseline, spacing: 10) {
                Text("×")
                    .font(.gilroy(22, .bold))
                    .foregroundStyle(.white.opacity(0.35))
                Rectangle()
                    .fill(.white.opacity(0.2))
                    .frame(height: 1)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 38)

            if strokes.isEmpty && current.isEmpty {
                Text("Sign here")
                    .font(.gilroy(15, .medium))
                    .foregroundStyle(.white.opacity(0.3))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
            }

            Canvas { ctx, _ in
                for stroke in strokes + [current] where !stroke.isEmpty {
                    ctx.stroke(Self.path(stroke), with: .color(ink),
                               style: StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round))
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        if current.isEmpty { Haptics.impact(.light) }
                        current.append(value.location)
                    }
                    .onEnded { _ in
                        if !current.isEmpty { strokes.append(current) }
                        current = []
                    }
            )

            if !strokes.isEmpty {
                Button {
                    Haptics.impact(.light)
                    strokes = []
                } label: {
                    Text("Clear")
                        .font(.gilroy(13, .semiBold))
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.white.opacity(0.08), in: Capsule())
                }
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
        }
    }

    private static func path(_ pts: [CGPoint]) -> Path {
        var path = Path()
        guard let first = pts.first else { return path }
        path.move(to: first)
        if pts.count == 1 {
            path.addLine(to: CGPoint(x: first.x + 0.5, y: first.y + 0.5))
            return path
        }
        for i in 1..<pts.count {
            let mid = CGPoint(x: (pts[i - 1].x + pts[i].x) / 2, y: (pts[i - 1].y + pts[i].y) / 2)
            path.addQuadCurve(to: mid, control: pts[i - 1])
        }
        path.addLine(to: pts[pts.count - 1])
        return path
    }
}

/// Re-sign from Settings.
struct SignatureSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var strokes: [[CGPoint]] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Your signature")
                .font(.gilroy(26, .black))
                .foregroundStyle(.white)
            Text("It goes on every pass you stamp.")
                .font(.gilroy(15, .medium))
                .foregroundStyle(.white.opacity(0.55))
            SignaturePad(strokes: $strokes)
                .frame(height: 220)
            Button {
                guard let signature = Signature(rawStrokes: strokes) else { return }
                Haptics.success()
                SignatureStore.shared.save(signature)
                dismiss()
            } label: {
                Text("SAVE SIGNATURE")
                    .font(.gilroy(17, .bold))
                    .kerning(1.5)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16))
                    .foregroundStyle(.black)
            }
            .disabled(strokes.isEmpty)
            .opacity(strokes.isEmpty ? 0.5 : 1)
        }
        .padding(24)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}
