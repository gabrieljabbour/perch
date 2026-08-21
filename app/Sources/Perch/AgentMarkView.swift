import AppKit
import SwiftUI

enum AgentIdentity: Equatable {
    case claude
    case codex
    case amplifier
    case other

    init(_ raw: String) {
        switch raw.lowercased() {
        case "claude", "claude-code", "claude-desktop", "claude-app": self = .claude
        case "codex": self = .codex
        case "amplifier": self = .amplifier
        default: self = .other
        }
    }
}

/// The agent owns the mark; session state owns the cube behind it. This keeps
/// identity stable while blue/gray/amber/red/green continue to answer what the
/// session is doing.
struct AgentMarkView: View {
    let agent: String
    var size: CGFloat = 13

    var body: some View {
        switch AgentIdentity(agent) {
        case .claude:
            ClawdMark()
                .frame(width: size * 1.25, height: size)
        case .codex:
            if let image = Self.codexImage {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
            } else {
                Image(systemName: "camera.macro")
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(.white)
            }
        case .amplifier:
            AmplifierMark()
                .frame(width: size * 1.25, height: size)
        case .other:
            Image(systemName: "terminal")
                .font(.system(size: size * 0.76, weight: .semibold))
                .foregroundStyle(.white)
        }
    }

    private static let codexImage: NSImage? = {
        guard let url = Bundle.module.url(forResource: "openai-blossom", withExtension: "svg") else {
            return nil
        }
        return NSImage(contentsOf: url)
    }()
}

/// Amplifier: a wave whose swings grow left to right, so the mark says "signal
/// made stronger" rather than naming the tool. Drawn as a stroked path instead
/// of a glyph because the placeholder letter "A" was indistinguishable from a
/// text label at 13pt and read as a missing icon.
///
/// Deliberately not concentric arcs or a wedge: on a 24pt coloured cube those
/// collapse into the broadcast/loudspeaker cliche and, worse, into the same
/// silhouette as the `.other` terminal chevron.
///
/// The purple is carried by TWO inks with a hole in the middle of the luminance
/// range, and that hole is the whole trick:
///
///  * A near-black violet casing under a wider stroke. A single light stroke —
///    even the pure white this mark used to be — is illegible on the light
///    fills: white on confirm amber is 1.47:1 and this lavender is 1.39:1, so
///    the mark dissolved on exactly the cube that is asking you for something.
///    The casing is >=4.7:1 on all six mid-to-light fills; on the two grays,
///    where it is the casing that gets close (1.8:1, 1.4:1), the light core is
///    8.9:1 and 11.9:1. Every cube in the palette therefore has at least one
///    ink at >=4.7:1 — worst case is 4.75:1, on the spawned violet.
///  * A violet-to-white gradient core, dim at the small end and brightest at
///    the biggest swing. The gain is the point, so the light end is also the
///    end with the most ink and the most contrast on the dark fills (working
///    blue, vermillion, spawned).
///
/// The missing middle is where the app's two SEMANTIC violets live:
/// `Palette.spawned` (0.55, 0.45, 0.95) is the cube fill meaning "session
/// starting" and TileView's pinned frame is (0.63, 0.51, 1.0). Both are mid
/// luminance (0.24 / 0.31). Nothing in this mark is allowed near that band —
/// the casing sits at 0.01 and the core's dimmest stop at 0.36 — so an
/// Amplifier cube can never be misread as starting or pinned, and the mark
/// stays legible ON a spawned cube instead of blending into it.
private struct AmplifierMark: View {
    /// Every stop stays clear of the semantic-violet luminance band (see above);
    /// the dim end is capped at (0.72, 0.55, 1.00) for that reason and not made
    /// richer. One shade deeper, (0.66, 0.47, 1.00), lands at luminance 0.29 —
    /// inside the band and within a couple of percent of the pinned frame's own
    /// violet, which is precisely the confusion this mark must not create.
    ///
    /// The midpoint stop holds the violet across the first half instead of
    /// letting a two-stop ramp wash out by the middle swing: at 13pt a linear
    /// violet→white ramp reads as a white mark with a tinted tail, which is not
    /// a purple mark. The last third still goes near-white, because that is the
    /// biggest swing and the ink doing the work on the dark cubes.
    private static let core = LinearGradient(
        stops: [
            .init(color: Color(red: 0.72, green: 0.55, blue: 1.00), location: 0.0),
            .init(color: Color(red: 0.78, green: 0.64, blue: 1.00), location: 0.5),
            .init(color: Color(red: 0.98, green: 0.97, blue: 1.00), location: 1.0),
        ],
        startPoint: .leading,
        endPoint: .trailing
    )
    /// Not black: a neutral casing read as a drop shadow / rendering artefact at
    /// rail scale. Violet-black reads as the mark's own colour going dark.
    private static let casing = Color(red: 0.13, green: 0.07, blue: 0.26)

    var body: some View {
        // The stroke is a fraction of the frame, not a fixed point size: a
        // hardcoded width becomes a hairline anywhere the mark is drawn bigger
        // than the 13pt rail size. 0.135 plus the casing lands the mark at ~19%
        // ink inside the 24pt cube, next to Clawd's ~26%, so the rail reads as
        // one family instead of one faint outlier (AgentMarkRenderTests).
        GeometryReader { geo in
            let weight = max(1, geo.size.height * 0.135)
            ZStack {
                // 1.85x, not more: the casing has to be thick enough to survive
                // one pixel of antialiasing on each side at 13pt (where the core
                // is only ~1.75pt wide), but a fatter casing closes the gaps
                // between the three swings and the wave fills in solid.
                GrowingWave()
                    .stroke(Self.casing, style: StrokeStyle(lineWidth: weight * 1.85, lineCap: .round, lineJoin: .round))
                GrowingWave()
                    .stroke(Self.core, style: StrokeStyle(lineWidth: weight, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Three half-cycles crossing the centreline, each with a bigger amplitude than
/// the last. Quadratic controls sit at twice the target amplitude because a
/// quadratic only reaches half its control offset; using the amplitude directly
/// flattened the wave to a wobble at rail scale.
private struct GrowingWave: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * w, y: rect.minY + y * h)
        }

        // Crossings are evenly spaced so the growth reads as gain rather than as
        // a stretched wave. Three half-cycles is the ceiling: at four the swings
        // are narrower than the stroke at 13pt and the wave fills in solid.
        // The largest amplitude stops at 0.42 so the round cap still lands inside
        // the frame instead of poking over the cube's rounded corner. The casing
        // stroke (AmplifierMark) is what sets the outer edge now, and it does
        // overhang the 13pt frame by ~0.6pt — harmless, because the frame is
        // centred in a 24pt cube with 5.5pt of margin, but it is the reason the
        // amplitude must not grow further.
        let crossings: [CGFloat] = [0.05, 0.35, 0.65, 0.95]
        let amplitudes: [CGFloat] = [0.13, 0.27, 0.42]

        var path = Path()
        path.move(to: pt(crossings[0], 0.5))
        for i in 0..<amplitudes.count {
            let direction: CGFloat = i.isMultiple(of: 2) ? -1 : 1
            let mid = (crossings[i] + crossings[i + 1]) / 2
            path.addQuadCurve(
                to: pt(crossings[i + 1], 0.5),
                control: pt(mid, 0.5 + direction * amplitudes[i] * 2)
            )
        }
        return path
    }
}

/// Claude Code's orange Clawd, kept deliberately pixel-clean at rail scale.
private struct ClawdMark: View {
    var body: some View {
        Canvas { context, size in
            let unit = min(size.width / 7, size.height / 5)
            let origin = CGPoint(x: (size.width - unit * 7) / 2, y: (size.height - unit * 5) / 2)
            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
                CGRect(x: origin.x + x * unit, y: origin.y + y * unit,
                       width: w * unit, height: h * unit)
            }

            let orange = Color(red: 0.85, green: 0.39, blue: 0.25)
            context.fill(Path(rect(1, 0, 5, 1)), with: .color(orange))
            context.fill(Path(rect(0, 1, 7, 2)), with: .color(orange))
            context.fill(Path(rect(1, 3, 1, 2)), with: .color(orange))
            context.fill(Path(rect(3, 3, 1, 2)), with: .color(orange))
            context.fill(Path(rect(5, 3, 1, 2)), with: .color(orange))
            context.fill(Path(rect(2, 1, 1, 1)), with: .color(.black))
            context.fill(Path(rect(5, 1, 1, 1)), with: .color(.black))
        }
        .accessibilityHidden(true)
    }
}
