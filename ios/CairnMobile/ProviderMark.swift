import SwiftUI

enum ProviderMarkStyle {
    static func symbol(for kind: String) -> String {
        switch kind {
        case "claude": "sparkles"
        case "codex": "bubble.left.and.bubble.right.fill"
        case "cursor": "cursorarrow.rays"
        case "antigravity": "atom"
        case "copilot": "person.crop.circle.fill"
        case "devin": "cpu.fill"
        case "grok": "bolt.fill"
        case "muse": "wand.and.stars"
        case "ollama": "shippingbox.fill"
        case "opencode": "terminal.fill"
        case "openrouter": "arrow.triangle.branch"
        case "zai": "z.square.fill"
        case "mistral": "wind"
        case "kagi": "magnifyingglass"
        case "kiro": "k.square.fill"
        default: "circle.grid.2x2.fill"
        }
    }

    static let kinds = [
        "claude", "codex", "cursor", "antigravity", "copilot", "devin", "grok", "muse",
        "ollama", "opencode", "openrouter", "zai", "mistral", "kagi", "kiro",
    ]

    static func components(for kind: String) -> SRGB {
        switch kind {
        case "claude": SRGB(r: 0.86, g: 0.46, b: 0.22)
        case "codex": SRGB(r: 0.12, g: 0.55, b: 0.40)
        case "cursor": SRGB(r: 0.22, g: 0.42, b: 0.86)
        case "antigravity": SRGB(r: 0.45, g: 0.32, b: 0.86)
        case "copilot": SRGB(r: 0.20, g: 0.38, b: 0.62)
        case "devin": SRGB(r: 0.10, g: 0.45, b: 0.62)
        case "grok": SRGB(r: 0.55, g: 0.55, b: 0.58)
        case "muse": SRGB(r: 0.62, g: 0.32, b: 0.62)
        case "ollama": SRGB(r: 0.18, g: 0.18, b: 0.20)
        case "opencode": SRGB(r: 0.36, g: 0.40, b: 0.48)
        case "openrouter": SRGB(r: 0.70, g: 0.32, b: 0.38)
        case "zai": SRGB(r: 0.15, g: 0.40, b: 0.78)
        case "mistral": SRGB(r: 0.86, g: 0.52, b: 0.16)
        case "kagi": SRGB(r: 0.72, g: 0.22, b: 0.18)
        case "kiro": SRGB(r: 0.56, g: 0.27, b: 0.93)
        default: SRGB(r: 0.45, g: 0.45, b: 0.48)
        }
    }
}

struct ProviderMark: View {
    var kind: String
    var side: CGFloat = 32
    @Environment(\.colorScheme) private var scheme

    private var base: SRGB { ProviderMarkStyle.components(for: kind) }
    private var glyph: SRGB { MarkContrast.glyph(base, dark: scheme == .dark) }

    var body: some View {
        RoundedRectangle(cornerRadius: side * 0.28, style: .continuous)
            .fill(base.color.opacity(MarkContrast.washOpacity))
            .overlay {
                Image(systemName: ProviderMarkStyle.symbol(for: kind))
                    .font(.system(size: side * 0.42, weight: .semibold))
                    .foregroundStyle(glyph.color)
                    .imageScale(.medium)
            }
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}
