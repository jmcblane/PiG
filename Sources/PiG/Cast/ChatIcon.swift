import SwiftUI
import AppKit

enum ChatIcon: Hashable {
    case agent(AgentIcon)
    case project(color: String)
    case quickChat

    static let quickChatColor = "#ffb703"

    static func project(path: String) -> ChatIcon {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in path.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        hash = (hash ^ (hash >> 30)) &* 0xbf58476d1ce4e5b9
        hash = (hash ^ (hash >> 27)) &* 0x94d049bb133111eb
        hash ^= hash >> 31
        let hue = Double(hash % 360) / 360
        return .project(color: ThemeRGB(nsColor: NSColor(hue: hue, saturation: 0.55, brightness: 0.95, alpha: 1)).hex)
    }

    var tint: String {
        switch self {
        case .agent(let icon): return icon.color
        case .project(let color): return color
        case .quickChat: return Self.quickChatColor
        }
    }
}

struct ChatIconView: View {
    let icon: ChatIcon
    var size: CGFloat = 26

    var body: some View {
        switch icon {
        case .agent(let icon):
            AgentAvatar(icon: icon, size: size)
        case .project(let color):
            tile(PixelSprite(rows: Self.folder, palette: Self.folderPalette(color)))
        case .quickChat:
            tile(PixelSprite(rows: Self.bolt, palette: Self.boltPalette))
        }
    }

    private func tile(_ sprite: PixelSprite) -> some View {
        sprite
            .padding(size * 0.06)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    // t tab, l lip highlight, b body, s body shade, d bottom edge
    private static let folder = [
        "............",
        ".tttt.......",
        "tttttt......",
        "tllllllllllt",
        "tbbbbbbbbbbt",
        "tbbbbbbbbbbt",
        "tbbbbbbbbbbt",
        "tbbbbbbbbbst",
        "tsbbbbbbbsst",
        "dddddddddddd",
        "............",
        "............",
    ]

    private static func folderPalette(_ hex: String) -> [Character: RGBA] {
        let base = RGBA(hex)
        return [
            "t": base.shade(0.72),
            "l": base.mix(RGBA("#ffffff"), 0.38),
            "b": base,
            "s": base.shade(0.86),
            "d": base.shade(0.55),
        ]
    }

    // y bolt, h highlight, o outline
    private static let bolt = [
        "............",
        "......ooo...",
        ".....ohyo...",
        "....ohyo....",
        "...ohyo.....",
        "..ohyyyyyo..",
        "..oooyyyo...",
        "....oyyo....",
        "...oyyo.....",
        "...oyo......",
        "...oo.......",
        "............",
    ]

    private static let boltPalette: [Character: RGBA] = {
        let base = RGBA(ChatIcon.quickChatColor)
        return ["y": base, "h": base.mix(RGBA("#ffffff"), 0.5), "o": base.shade(0.5)]
    }()
}

private struct RGBA: Hashable {
    var r: UInt8, g: UInt8, b: UInt8, a: UInt8

    init(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8 = 255) { self.r = r; self.g = g; self.b = b; self.a = a }

    init(_ hex: String) {
        let v = UInt32(hex.dropFirst(), radix: 16) ?? 0
        self.init(UInt8(v >> 16 & 255), UInt8(v >> 8 & 255), UInt8(v & 255))
    }

    private static func clamp(_ v: Double) -> UInt8 { UInt8(max(0, min(255, v.rounded()))) }

    func shade(_ f: Double) -> RGBA { RGBA(Self.clamp(Double(r) * f), Self.clamp(Double(g) * f), Self.clamp(Double(b) * f), a) }

    func mix(_ o: RGBA, _ t: Double) -> RGBA {
        RGBA(Self.clamp(Double(r) + (Double(o.r) - Double(r)) * t),
             Self.clamp(Double(g) + (Double(o.g) - Double(g)) * t),
             Self.clamp(Double(b) + (Double(o.b) - Double(b)) * t), a)
    }
}

private struct PixelSprite: View {
    let rows: [String]
    let palette: [Character: RGBA]

    var body: some View {
        Canvas { context, size in
            let columns = rows.map(\.count).max() ?? 1
            let cell = min(size.width / CGFloat(columns), size.height / CGFloat(rows.count))
            let originX = (size.width - cell * CGFloat(columns)) / 2
            let originY = (size.height - cell * CGFloat(rows.count)) / 2
            for (y, row) in rows.enumerated() {
                for (x, character) in row.enumerated() {
                    guard let color = palette[character] else { continue }
                    let rect = CGRect(x: originX + CGFloat(x) * cell, y: originY + CGFloat(y) * cell, width: cell, height: cell)
                    // Slight overlap hides hairline seams at fractional cell sizes.
                    context.fill(Path(rect.insetBy(dx: -0.25, dy: -0.25)), with: .color(Color(
                        .sRGB,
                        red: Double(color.r) / 255,
                        green: Double(color.g) / 255,
                        blue: Double(color.b) / 255,
                        opacity: Double(color.a) / 255
                    )))
                }
            }
        }
    }
}
