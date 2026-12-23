import SwiftUI
import PulseCore

/// Detailed front and back figure for one workout: every muscle head, brighter
/// the more of the workout went to it. Tapping one selects it. The list next to
/// it carries the same information for VoiceOver.
struct BodyModelView: View {
    let workout: GymWorkout
    let female: Bool
    @Binding var selected: Muscle?

    var body: some View {
        let model = female ? BodyModel.female : BodyModel.male
        HStack(alignment: .top, spacing: 8) {
            figure(model.front, model, label: "Front")
            figure(model.back, model, label: "Back")
        }
        .accessibilityHidden(true)
    }

    private func figure(_ parts: [BodyModel.Part], _ model: BodyModel, label: String) -> some View {
        VStack(spacing: 6) {
            ZStack {
                if let hair = model.hair { BodyShape(paths: [hair]).fill(BodyModel.hairColor) }
                BodyShape(paths: [model.outline]).fill(BodyModel.skin)
                BodyShape(paths: [model.head]).fill(BodyModel.headColor)
                if label == "Back", let hair = model.backHair { BodyShape(paths: [hair]).fill(BodyModel.hairColor) }
                ForEach(parts) { part($0) }
            }
            .aspectRatio(200.0 / 440.0, contentMode: .fit)
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(Midnight.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func part(_ p: BodyModel.Part) -> some View {
        let shape = BodyShape(paths: [p.path])
        let focus = workout.focus(p.muscle)
        let isSelected = selected == p.muscle
        return ZStack {
            shape.fill(BodyModel.muscle)
            if focus > 0 { shape.fill(Midnight.accent.opacity(BodyModel.shade(focus))) }
            shape.stroke(isSelected ? Midnight.text : Midnight.card, style: StrokeStyle(lineWidth: isSelected ? 2 : 1, lineJoin: .round))
        }
        .contentShape(shape)
        .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { selected = isSelected ? nil : p.muscle } }
    }
}

/// Drawing data: the left half in a 200 x 440 space, mirrored by `BodyShape`.
struct BodyModel {
    struct Part: Identifiable {
        let id: Int
        let muscle: Muscle
        let path: Path
    }

    let outline: Path
    let head: Path
    let hair: Path?
    let backHair: Path?
    let front: [Part]
    let back: [Part]

    static let skin = Color(hex: 0x262A31)
    static let headColor = Color(hex: 0x2C3038)
    static let hairColor = Color(hex: 0x31363F)
    static let muscle = Color(hex: 0x3A4049)

    /// Helpers stay clearly visible; the hardest worked muscle is full color.
    static func shade(_ focus: Double) -> Double { 0.35 + 0.65 * min(1, focus) }

    static let male = BodyModel(female: false)
    static let female = BodyModel(female: true)

    private init(female: Bool) {
        let shape: (CGPoint) -> CGPoint = female ? Self.womanly : { $0 }
        outline = BodyMap.parse(Self.outlineData, map: shape)
        head = Path(ellipseIn: female ? CGRect(x: 85, y: 9, width: 30, height: 40) : CGRect(x: 83.5, y: 7, width: 33, height: 42))
        hair = female ? BodyMap.parse("M100 5 Q78 5 80 32 Q80 50 78 58 Q86 62 91 56 L109 56 Q114 62 122 58 Q120 50 120 32 Q122 5 100 5 Z") : nil
        backHair = female ? BodyMap.parse("M100 5 Q79 6 81 32 Q81 52 86 60 Q100 66 114 60 Q119 52 119 32 Q121 6 100 5 Z") : nil
        front = Self.frontData.enumerated().map { Part(id: $0.offset, muscle: $0.element.0, path: BodyMap.parse($0.element.1, map: shape)) }
        back = Self.backData.enumerated().map { Part(id: 100 + $0.offset, muscle: $0.element.0, path: BodyMap.parse($0.element.1, map: shape)) }
    }

    /// Narrower shoulders and waist, wider hips.
    private static func womanly(_ p: CGPoint) -> CGPoint {
        let dx = p.x - 100
        // Arms keep their shape and hang from the narrower shoulder.
        let scale = abs(dx) > 44.5 && p.y > 100 ? 0.86 : width(at: p.y)
        return CGPoint(x: 100 + dx * scale, y: p.y)
    }

    private static let profile: [(y: CGFloat, scale: CGFloat)] = [
        (0, 1), (46, 0.86), (66, 0.86), (80, 0.85), (120, 0.86), (160, 0.84), (186, 0.86), (215, 1.04), (250, 1.05), (300, 1), (340, 0.95), (400, 0.92), (440, 0.92),
    ]

    private static func width(at y: CGFloat) -> CGFloat {
        guard let i = profile.firstIndex(where: { y <= $0.y }) else { return 0.92 }
        guard i > 0 else { return profile[0].scale }
        let a = profile[i - 1], b = profile[i]
        let t = (y - a.y) / (b.y - a.y)
        let smooth = t * t * (3 - 2 * t)
        return a.scale + (b.scale - a.scale) * smooth
    }

    private static let outlineData = "M100 46 L90 46 Q91 60 87 66 Q76 71 64 75 Q48 78 44 94 Q42 106 43 116 Q38 134 36 152 Q34 164 32 174 Q26 190 24 210 Q21 228 22 238 Q16 248 17 262 Q19 277 25 277 Q32 276 33 262 Q36 250 33 239 Q43 220 48 197 Q51 184 51 173 Q57 154 60 138 L62 126 Q64 142 67 156 Q71 172 71 188 Q69 204 63 220 Q56 246 57 276 Q59 300 66 320 Q62 338 62 354 Q63 380 72 402 Q71 414 64 421 Q63 428 74 428 L89 427 Q91 417 86 403 Q93 380 93 354 Q92 338 90 322 Q97 296 98 262 L100 240 Z"

    private static let frontData: [(Muscle, String)] = [
        (.traps, "M90 60 Q88 67 78 71 L67 75 Q78 78 91 76 Q93 68 90 60 Z"),
        (.upperChest, "M98 80 L73 79 Q67 82 64 89 Q82 87 98 95 Z"),
        (.midChest, "M98 98 Q82 90 63 92 Q60 101 61 110 Q80 111 98 113 Z"),
        (.lowerChest, "M98 116 Q80 114 62 113 Q65 125 77 128 Q90 130 98 124 Z"),
        (.frontDelts, "M70 79 Q59 80 55 92 Q53 104 53 115 Q58 112 60 104 Q61 91 70 79 Z"),
        (.sideDelts, "M62 78 Q48 80 46 96 Q45 107 46 116 Q49 118 51 115 Q51 94 62 78 Z"),
        (.triceps, "M44 119 Q40 134 38 152 Q37 160 39 163 Q41 140 46 121 Z"),
        (.biceps, "M48 121 Q52 121 55 117 Q60 122 58 135 Q56 152 51 166 Q45 169 42 162 Q42 138 48 121 Z"),
        (.forearms, "M38 167 Q31 184 28 206 Q25 222 26 234 L29 236 Q33 214 40 197 Q42 181 38 167 Z"),
        (.forearms, "M42 171 Q48 171 49 178 Q46 200 38 220 L33 235 L31 235 Q37 214 43 197 Q44 184 42 171 Z"),
        (.abs, "M99 131 L99 146 L88 146 Q86 138 88 132 Z"),
        (.abs, "M99 149 L99 165 L87 165 L87 149 Z"),
        (.abs, "M99 168 L99 185 L87 185 L87 168 Z"),
        (.abs, "M99 188 L99 224 Q90 214 86 202 L87 188 Z"),
        (.obliques, "M85 132 Q84 144 84 152 L70 158 Q66 144 66 128 Q76 134 85 132 Z"),
        (.obliques, "M84 155 L84 178 L74 182 Q73 172 71 161 Z"),
        (.obliques, "M84 181 L83 206 Q75 204 71 199 Q74 192 74 185 Z"),
        (.quads, "M66 230 Q60 254 61 282 Q62 302 70 313 Q74 312 74 304 Q70 284 71 262 Q73 246 80 236 Q73 232 66 230 Z"),
        (.quads, "M82 240 Q92 256 90 282 Q88 300 82 311 Q75 300 74 280 Q73 256 82 240 Z"),
        (.quads, "M93 280 Q94 300 90 314 Q87 320 83 317 Q83 312 87 305 Q91 295 93 280 Z"),
        (.calves, "M67 334 Q64 350 66 370 Q69 378 71 374 Q69 354 71 336 Z"),
        (.calves, "M74 336 Q72 360 77 394 Q81 380 81 354 Q80 340 74 336 Z"),
        (.calves, "M87 334 Q92 350 89 372 Q86 380 84 374 Q83 352 84 336 Z"),
    ]

    private static let backData: [(Muscle, String)] = [
        (.traps, "M99 54 L91 60 Q89 68 78 72 L66 76 Q80 82 90 91 L99 95 Z"),
        (.traps, "M99 98 L91 95 Q88 106 92 121 L99 148 Z"),
        (.traps, "M77 85 Q67 93 62 105 Q71 114 87 116 Q86 104 88 94 Z"),
        (.rearDelts, "M63 78 Q49 80 46 96 Q45 107 47 117 Q55 112 60 101 Q66 90 74 83 Z"),
        (.lats, "M62 109 Q64 118 65 130 Q69 154 74 170 Q84 182 95 184 L97 156 Q92 134 88 119 Q72 118 62 109 Z"),
        (.lowerBack, "M99 156 L99 212 Q93 208 90 200 L87 185 Q97 188 98 176 Z"),
        (.obliques, "M73 174 Q79 182 85 186 L88 203 Q78 202 70 200 Q74 188 73 174 Z"),
        (.triceps, "M53 119 Q58 113 60 124 Q58 146 53 161 Q50 162 49 154 Q53 136 53 119 Z"),
        (.triceps, "M46 121 Q51 119 51 128 Q50 146 47 162 Q41 163 39 156 Q41 136 46 121 Z"),
        (.forearms, "M38 167 Q31 184 28 206 Q25 222 26 234 L29 236 Q33 214 40 197 Q42 181 38 167 Z"),
        (.forearms, "M42 169 Q49 169 49 178 Q46 200 38 220 L33 235 L31 235 Q37 214 43 197 Q44 184 42 169 Z"),
        (.glutes, "M71 204 Q82 204 89 212 Q78 214 66 224 Q67 213 71 204 Z"),
        (.glutes, "M99 217 Q84 212 70 225 Q61 238 63 252 Q80 264 99 250 Z"),
        (.hamstrings, "M64 258 Q73 264 80 262 Q82 286 76 311 Q71 319 68 317 Q61 290 64 258 Z"),
        (.hamstrings, "M83 262 Q92 260 97 255 Q97 284 90 313 Q86 321 81 315 Q85 290 83 262 Z"),
        (.calves, "M68 330 Q74 326 78 330 Q80 352 76 372 Q70 378 66 368 Q62 348 68 330 Z"),
        (.calves, "M81 330 Q87 326 90 331 Q95 350 90 372 Q84 380 80 373 Q82 352 81 330 Z"),
        (.calves, "M69 379 Q78 382 88 379 Q86 394 83 404 L76 404 Q72 392 69 379 Z"),
    ]
}
