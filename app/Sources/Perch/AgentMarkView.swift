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
private struct AmplifierMark: View {
    var body: some View {
        // The stroke is a fraction of the frame, not a fixed point size: a
        // hardcoded width becomes a hairline anywhere the mark is drawn bigger
        // than the 13pt rail size. 0.135 lands the mark at ~11% ink inside the
        // 24pt cube, next to Clawd's 24% fill and the terminal glyph's 14%, so
        // the rail reads as one family instead of one faint outlier.
        GeometryReader { geo in
            let weight = max(1, geo.size.height * 0.135)
            GrowingWave()
                .stroke(Color.white, style: StrokeStyle(lineWidth: weight, lineCap: .round, lineJoin: .round))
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
        // the frame instead of poking over the cube's rounded corner.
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
