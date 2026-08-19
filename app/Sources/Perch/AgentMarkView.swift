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
            Text("A")
                .font(.system(size: size * 0.78, weight: .black, design: .rounded))
                .foregroundStyle(.white)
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
