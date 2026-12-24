import SwiftUI
import PulseCore

extension RecoveryStatus {
    /// Green, yellow, orange, red, and purple for a red muscle lifted again.
    var color: Color {
        switch self {
        case .ready: return Color(hex: 0x34D399)
        case .soon: return Color(hex: 0xFACC15)
        case .recovering: return Color(hex: 0xFB923C)
        case .justTrained: return Color(hex: 0xEF4444)
        case .overworked: return Color(hex: 0xA855F7)
        }
    }
}

/// Front and back muscle map. Each region is colored by recovery status and
/// tapping one reports its muscle group. Decorative for VoiceOver: the group
/// buttons below the map carry the same information.
struct BodyMapView: View {
    let statuses: [Muscle: RecoveryStatus]
    let female: Bool
    /// When set, other groups are dimmed.
    var highlighted: MuscleGroup?
    var onTap: (MuscleGroup) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            figure(BodyMap.front, label: "Front")
            figure(BodyMap.back, label: "Back")
        }
    }

    private func figure(_ regions: [BodyMap.Region], label: String) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Ellipse()
                    .fill(BodyMap.silhouette)
                    .modifier(HeadFrame())
                BodyShape(paths: [BodyMap.upperSilhouette], xScale: upperScale).fill(BodyMap.silhouette)
                BodyShape(paths: [BodyMap.lowerSilhouette], xScale: lowerScale).fill(BodyMap.silhouette)
                ForEach(regions) { r in
                    region(r)
                }
            }
            .aspectRatio(200.0 / 440.0, contentMode: .fit)
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Midnight.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private func region(_ r: BodyMap.Region) -> some View {
        let shape = BodyShape(paths: [r.path], xScale: r.upper ? upperScale : lowerScale)
        let status = statuses[r.muscle] ?? .ready
        let dimmed = highlighted != nil && highlighted != r.muscle.group
        return ZStack {
            shape.fill(status.color)
            shape.stroke(Midnight.card, style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
            if let lines = r.lines {
                BodyShape(paths: [lines], xScale: r.upper ? upperScale : lowerScale)
                    .stroke(Midnight.card, lineWidth: 1.4)
            }
        }
        .opacity(dimmed ? 0.25 : 1)
        .contentShape(shape)
        .onTapGesture { onTap(r.muscle.group) }
        .animation(.easeInOut(duration: 0.2), value: dimmed)
    }

    /// Female figure: narrower shoulders, wider hips.
    private var upperScale: CGFloat { female ? 0.9 : 1 }
    private var lowerScale: CGFloat { female ? 1.07 : 1 }
}

/// Places the head ellipse in the 200×440 drawing space.
private struct HeadFrame: ViewModifier {
    func body(content: Content) -> some View {
        GeometryReader { geo in
            let sx = geo.size.width / 200, sy = geo.size.height / 440
            content
                .frame(width: 34 * sx, height: 42 * sy)
                .position(x: 100 * sx, y: 30 * sy)
        }
    }
}

/// Draws the left half of a path plus its mirror image, scaled horizontally
/// about the body's center line (x = 100 in the 200×440 drawing space).
struct BodyShape: Shape {
    let paths: [Path]
    var xScale: CGFloat = 1

    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 200, sy = rect.height / 440
        var out = Path()
        for p in paths {
            for m in [CGFloat(1), CGFloat(-1)] {
                let k = xScale * m
                // x' = minX + sx * (k * (x - 100) + 100)
                let t = CGAffineTransform(a: sx * k, b: 0, c: 0, d: sy,
                                          tx: rect.minX + sx * (100 - 100 * k), ty: rect.minY)
                out.addPath(p.applying(t))
            }
        }
        return out
    }
}

/// Outline data, drawn for the left half only and mirrored.
enum BodyMap {
    static let silhouette = Color(hex: 0x262A31)

    struct Region: Identifiable {
        let id: Int
        let muscle: Muscle
        let upper: Bool
        let path: Path
        var lines: Path?
    }

    static let upperSilhouette = parse("M92 50 L92 62 Q76 70 58 72 Q44 76 41 92 Q40 106 43 118 Q40 140 40 160 Q40 172 40 178 Q32 200 29 232 Q22 252 25 270 Q32 278 39 270 Q42 256 41 242 Q48 222 54 200 Q58 186 57 176 Q62 158 63 140 L65 128 Q66 160 67 190 Q66 216 64 240 L100 256 L100 50 Z")
    static let lowerSilhouette = parse("M64 236 Q58 272 61 302 Q64 324 72 338 Q66 372 71 398 Q72 406 72 410 Q66 418 69 426 L90 426 Q92 416 89 408 Q92 380 93 352 Q94 340 92 330 Q98 300 99 262 L100 250 L100 230 Z")

    private static let upperArm = "M45 118 Q41 138 41 158 Q43 170 49 174 Q57 162 59 144 Q60 128 60 116 Q52 119 45 118 Z"
    private static let forearm = "M40 180 Q33 202 30 232 Q33 238 39 240 Q46 220 52 200 Q56 188 55 178 Q47 181 40 180 Z"

    static let front: [Region] = regions([
        (.traps, true, "M91 58 L91 70 L74 72 Q84 66 91 58 Z", nil),
        (.sideDelts, true, "M58 73 Q44 74 42 92 Q41 104 44 114 L50 112 Q54 92 58 73 Z", nil),
        (.frontDelts, true, "M58 73 L76 74 Q66 90 62 112 Q56 116 50 112 Q54 92 58 73 Z", nil),
        (.midChest, true, "M99 78 L99 128 Q86 134 74 128 Q66 124 62 112 Q66 90 76 74 Q88 74 99 78 Z", nil),
        (.biceps, true, upperArm, nil),
        (.forearms, true, forearm, nil),
        (.abs, true, "M99 132 L99 212 Q93 216 88 210 L86 140 Q91 134 99 132 Z", "M87 156 L99 154 M87 174 L99 173 M88 192 L99 192"),
        (.obliques, true, "M84 138 L86 206 Q76 204 70 194 Q67 170 67 142 Q74 136 84 138 Z", nil),
        (.quads, false, "M65 236 Q58 268 61 300 Q64 320 74 332 Q84 336 89 330 Q97 304 98 270 Q86 262 65 236 Z", "M80 262 Q77 296 83 330"),
        (.calves, false, "M72 350 Q67 372 71 396 Q76 406 82 406 Q88 380 91 352 Q82 356 72 350 Z", nil),
    ], offset: 0)

    static let back: [Region] = regions([
        (.traps, true, "M100 54 L100 140 Q94 124 84 108 Q74 94 60 76 Q80 72 90 62 Q96 56 100 54 Z", nil),
        (.rearDelts, true, "M58 76 Q44 76 42 92 Q41 104 44 114 L52 112 Q58 96 66 86 Q62 80 58 76 Z", nil),
        (.lats, true, "M64 112 Q72 100 82 112 Q90 124 92 146 L90 182 Q82 184 74 174 Q67 156 66 136 Q64 122 64 112 Z", nil),
        (.lowerBack, true, "M100 146 L100 210 Q93 212 90 208 L92 150 Q95 146 100 146 Z", nil),
        (.triceps, true, upperArm, nil),
        (.forearms, true, forearm, nil),
        (.glutes, false, "M100 214 Q82 210 72 220 Q64 234 68 252 Q80 264 100 258 Z", nil),
        (.hamstrings, false, "M68 262 Q62 290 66 318 Q76 328 86 324 Q96 300 98 266 Q84 268 68 262 Z", nil),
        (.calves, false, "M72 338 Q66 358 70 380 Q76 390 84 384 Q92 362 91 338 Q82 342 72 338 Z", nil),
    ], offset: 100)

    private static func regions(_ defs: [(Muscle, Bool, String, String?)], offset: Int) -> [Region] {
        defs.enumerated().map { i, d in
            Region(id: offset + i, muscle: d.0, upper: d.1, path: parse(d.2), lines: d.3.map { parse($0) })
        }
    }

    /// Minimal parser for the absolute M/L/Q/Z commands used above.
    /// `map` moves each point, for figures with other proportions.
    static func parse(_ d: String, map: (CGPoint) -> CGPoint = { $0 }) -> Path {
        var tokens: [String] = []
        var cur = ""
        func flush() { if !cur.isEmpty { tokens.append(cur); cur = "" } }
        for ch in d {
            if ch.isLetter { flush(); tokens.append(String(ch)) }
            else if ch == " " || ch == "," { flush() }
            else if ch == "-" { flush(); cur = "-" }
            else { cur.append(ch) }
        }
        flush()

        var path = Path()
        var i = 0
        var cmd = "M"
        func num() -> CGFloat {
            guard i < tokens.count else { return 0 }
            defer { i += 1 }
            return CGFloat(Double(tokens[i]) ?? 0)
        }
        while i < tokens.count {
            if let c = tokens[i].first, c.isLetter {
                cmd = tokens[i]
                i += 1
                if cmd == "Z" { path.closeSubpath(); continue }
            }
            switch cmd {
            case "M":
                let x = num(), y = num()
                path.move(to: map(CGPoint(x: x, y: y)))
                cmd = "L"
            case "L":
                let x = num(), y = num()
                path.addLine(to: map(CGPoint(x: x, y: y)))
            case "Q":
                let cx = num(), cy = num(), x = num(), y = num()
                path.addQuadCurve(to: map(CGPoint(x: x, y: y)), control: map(CGPoint(x: cx, y: cy)))
            default:
                i += 1
            }
        }
        return path
    }
}
