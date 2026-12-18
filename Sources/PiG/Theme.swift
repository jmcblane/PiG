import SwiftUI
import AppKit

struct ThemeRGB: Hashable {
    let red: Double
    let green: Double
    let blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init(nsColor: NSColor) {
        let color = nsColor.usingColorSpace(.sRGB) ?? nsColor
        self.red = Double(color.redComponent)
        self.green = Double(color.greenComponent)
        self.blue = Double(color.blueComponent)
    }

    init(hex: Int) {
        self.red = Double((hex >> 16) & 0xff) / 255.0
        self.green = Double((hex >> 8) & 0xff) / 255.0
        self.blue = Double(hex & 0xff) / 255.0
    }

    var color: Color { Color(red: red, green: green, blue: blue) }
    var nsColor: NSColor { NSColor(red: red, green: green, blue: blue, alpha: 1) }

    var relativeLuminance: Double {
        func linear(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    var contrastingForeground: Color {
        relativeLuminance > 0.179 ? .black : .white
    }

    var hex: String {
        let r = Int((red * 255).rounded()).clamped(to: 0...255)
        let g = Int((green * 255).rounded()).clamped(to: 0...255)
        let b = Int((blue * 255).rounded()).clamped(to: 0...255)
        return String(format: "#%02x%02x%02x", r, g, b)
    }
}

// Markdown colors are byte-quantized even in themes whose app palette uses
// decimal RGB components. Keep those decimal app colors intact.
struct MarkdownColor: Hashable {
    let rgb: ThemeRGB
    let opacity: Double

    init(hex: Int, opacity: Double = 1) {
        rgb = ThemeRGB(hex: hex)
        self.opacity = opacity
    }

    var color: Color { Color(red: rgb.red, green: rgb.green, blue: rgb.blue, opacity: opacity) }
    var nsColor: NSColor { NSColor(color) }
}

struct MarkdownThemePalette: Hashable {
    let userForeground: MarkdownColor
    let assistantForeground: MarkdownColor
    let strong: MarkdownColor
    let emphasis: MarkdownColor
    let deleted: MarkdownColor
    let codeBackground: MarkdownColor
    let codeBorder: MarkdownColor
    let quoteForeground: MarkdownColor
    let link: MarkdownColor
    let tableHeaderBackground: MarkdownColor
    let evenRowBackground: MarkdownColor
}

struct AppThemePalette: Hashable {
    let background: ThemeRGB
    let panel: ThemeRGB
    let panel2: ThemeRGB
    let line: ThemeRGB
    let lineBright: ThemeRGB
    let text: ThemeRGB
    let secondaryText: ThemeRGB
    let muted: ThemeRGB
    let accent: ThemeRGB
    let danger: ThemeRGB
    let warning: ThemeRGB
    let good: ThemeRGB
    let userRow: ThemeRGB
    let codeText: ThemeRGB
    let codeBackground: ThemeRGB
    let markdown: MarkdownThemePalette

    // The former CSS markdown colors used #rrggbb, not the unrounded
    // decimal components of the app palette in five of the themes.
    var markdownAccent: MarkdownColor { MarkdownColor(hex: accent.byteHex) }
    var markdownPreBackground: MarkdownColor { MarkdownColor(hex: codeBackground.byteHex) }
    var markdownCodeForeground: MarkdownColor { MarkdownColor(hex: codeText.byteHex) }
}

private extension ThemeRGB {
    var byteHex: Int {
        let r = Int((red * 255).rounded())
        let g = Int((green * 255).rounded())
        let b = Int((blue * 255).rounded())
        return (r << 16) | (g << 8) | b
    }
}

enum AppThemeChoice: String, CaseIterable, Identifiable, Hashable {
    case oxocarbon = "oxocarbonGlow"
    case finderBlue = "finderBlueGlow"
    case dusk = "dusk"
    case seoul256 = "seoul256"
    case nord = "nordGlow"
    case rosePine = "rosePineGlow"
    case tokyoNightStorm = "tokyoNightStormGlow"
    case ayuLight = "ayuLight"
    case githubLight = "githubLight"

    private static let storageKey = "PiG.selectedTheme"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .oxocarbon: return "Oxocarbon (Default)"
        case .finderBlue: return "Finder Blue"
        case .dusk: return "Dusk"
        case .seoul256: return "Seoul256"
        case .nord: return "Nord"
        case .rosePine: return "Rosé Pine"
        case .tokyoNightStorm: return "Tokyo Night Storm"
        case .ayuLight: return "Ayu Light"
        case .githubLight: return "GitHub Light"
        }
    }

    static var stored: AppThemeChoice {
        get {
            guard let raw = UserDefaults.standard.string(forKey: storageKey) else { return .oxocarbon }
            if let choice = AppThemeChoice(rawValue: raw) { return choice }
            switch raw {
            case "default": return .finderBlue
            case "oxocarbonDark": return .oxocarbon
            case "nord": return .nord
            case "rosePine": return .rosePine
            case "tokyoNightStorm": return .tokyoNightStorm
            default: return .oxocarbon
            }
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: storageKey) }
    }

    var isLight: Bool { palette.background.relativeLuminance > 0.179 }

    var glow: (top: ThemeRGB, corner: ThemeRGB) {
        switch self {
        case .oxocarbon: return (palette.accent, ThemeRGB(hex: 0xbe95ff))
        case .finderBlue: return (palette.accent, palette.good)
        case .dusk: return (palette.accent, palette.good)
        case .seoul256: return (palette.accent, palette.warning)
        case .nord: return (palette.accent, ThemeRGB(hex: 0xb48ead))
        case .rosePine: return (ThemeRGB(hex: 0xebbcba), palette.good)
        case .tokyoNightStorm: return (palette.accent, ThemeRGB(hex: 0xbb9af7))
        case .ayuLight: return (ThemeRGB(hex: 0xf2ae49), ThemeRGB(hex: 0x399ee6))
        case .githubLight: return (palette.accent, ThemeRGB(hex: 0x8250df))
        }
    }

    private static let palettes: [AppThemeChoice: AppThemePalette] = Dictionary(
        uniqueKeysWithValues: allCases.map { ($0, $0.makePalette()) }
    )

    var palette: AppThemePalette { Self.palettes[self]! }

    private func makePalette() -> AppThemePalette {
        switch self {
        case .dusk:
            return AppThemePalette(
                background: ThemeRGB(hex: 0x262036),
                panel: ThemeRGB(hex: 0x2f2843),
                panel2: ThemeRGB(hex: 0x3a3152),
                line: ThemeRGB(hex: 0x433a58),
                lineBright: ThemeRGB(hex: 0xffb38a),
                text: ThemeRGB(hex: 0xf1ecf8),
                secondaryText: ThemeRGB(hex: 0xc0b6d3),
                muted: ThemeRGB(hex: 0x948aa9),
                accent: ThemeRGB(hex: 0xffb38a),
                danger: ThemeRGB(hex: 0xff8fae),
                warning: ThemeRGB(hex: 0xf6c977),
                good: ThemeRGB(hex: 0x8fe3c4),
                userRow: ThemeRGB(hex: 0x382f50),
                codeText: ThemeRGB(hex: 0xffc9a8),
                codeBackground: ThemeRGB(hex: 0x1e192c),
                markdown: MarkdownThemePalette(
                    userForeground: MarkdownColor(hex: 0xf1ecf8),
                    assistantForeground: MarkdownColor(hex: 0xe4ddef),
                    strong: MarkdownColor(hex: 0xfaf7fd),
                    emphasis: MarkdownColor(hex: 0xffc9a8),
                    deleted: MarkdownColor(hex: 0x948aa9),
                    codeBackground: MarkdownColor(hex: 0xffb38a, opacity: 0.10),
                    codeBorder: MarkdownColor(hex: 0xffb38a, opacity: 0.22),
                    quoteForeground: MarkdownColor(hex: 0xc0b6d3),
                    link: MarkdownColor(hex: 0x9ab8ff),
                    tableHeaderBackground: MarkdownColor(hex: 0xffb38a, opacity: 0.12),
                    evenRowBackground: MarkdownColor(hex: 0xffffff, opacity: 0.03)
                )
            )
        case .finderBlue:
            return AppThemePalette(
                background: ThemeRGB(hex: 0x1d2230),
                panel: ThemeRGB(hex: 0x252b3c),
                panel2: ThemeRGB(hex: 0x2e3549),
                line: ThemeRGB(hex: 0x3b4459),
                lineBright: ThemeRGB(hex: 0x5cb0ff),
                text: ThemeRGB(hex: 0xedf1f8),
                secondaryText: ThemeRGB(hex: 0xbcc5d6),
                muted: ThemeRGB(hex: 0x8b95aa),
                accent: ThemeRGB(hex: 0x5cb0ff),
                danger: ThemeRGB(hex: 0xff7a72),
                warning: ThemeRGB(hex: 0xf2ba5c),
                good: ThemeRGB(hex: 0x6fd6b8),
                userRow: ThemeRGB(hex: 0x2e3549),
                codeText: ThemeRGB(hex: 0xa8d1ff),
                codeBackground: ThemeRGB(hex: 0x161a25),
                markdown: MarkdownThemePalette(
                    userForeground: MarkdownColor(hex: 0xedf1f8),
                    assistantForeground: MarkdownColor(hex: 0xdde3ec),
                    strong: MarkdownColor(hex: 0xedf1f8),
                    emphasis: MarkdownColor(hex: 0xa8d1ff),
                    deleted: MarkdownColor(hex: 0x8b95aa),
                    codeBackground: MarkdownColor(hex: 0x5cb0ff, opacity: 0.10),
                    codeBorder: MarkdownColor(hex: 0x5cb0ff, opacity: 0.22),
                    quoteForeground: MarkdownColor(hex: 0xbcc5d6),
                    link: MarkdownColor(hex: 0x7dc0ff),
                    tableHeaderBackground: MarkdownColor(hex: 0x5cb0ff, opacity: 0.12),
                    evenRowBackground: MarkdownColor(hex: 0xffffff, opacity: 0.03)
                )
            )
        case .nord:
            return AppThemePalette(
                background: ThemeRGB(hex: 0x272d3a),
                panel: ThemeRGB(hex: 0x303746),
                panel2: ThemeRGB(hex: 0x3b4253),
                line: ThemeRGB(hex: 0x475064),
                lineBright: ThemeRGB(hex: 0x88c0d0),
                text: ThemeRGB(hex: 0xeceff4),
                secondaryText: ThemeRGB(hex: 0xd0d7e3),
                muted: ThemeRGB(hex: 0x8590a3),
                accent: ThemeRGB(hex: 0x88c0d0),
                danger: ThemeRGB(hex: 0xd27b84),
                warning: ThemeRGB(hex: 0xebcb8b),
                good: ThemeRGB(hex: 0xa3be8c),
                userRow: ThemeRGB(hex: 0x3b4253),
                codeText: ThemeRGB(hex: 0x8fbcbb),
                codeBackground: ThemeRGB(hex: 0x20252f),
                markdown: MarkdownThemePalette(
                    userForeground: MarkdownColor(hex: 0xeceff4),
                    assistantForeground: MarkdownColor(hex: 0xd8dee9),
                    strong: MarkdownColor(hex: 0xeceff4),
                    emphasis: MarkdownColor(hex: 0xb48ead),
                    deleted: MarkdownColor(hex: 0x8590a3),
                    codeBackground: MarkdownColor(hex: 0x88c0d0, opacity: 0.10),
                    codeBorder: MarkdownColor(hex: 0x88c0d0, opacity: 0.22),
                    quoteForeground: MarkdownColor(hex: 0x9aa4b5),
                    link: MarkdownColor(hex: 0x81a1c1),
                    tableHeaderBackground: MarkdownColor(hex: 0x88c0d0, opacity: 0.12),
                    evenRowBackground: MarkdownColor(hex: 0xffffff, opacity: 0.03)
                )
            )
        case .tokyoNightStorm:
            return AppThemePalette(
                background: ThemeRGB(hex: 0x222639),
                panel: ThemeRGB(hex: 0x2a2f46),
                panel2: ThemeRGB(hex: 0x333954),
                line: ThemeRGB(hex: 0x3d4463),
                lineBright: ThemeRGB(hex: 0x7aa2f7),
                text: ThemeRGB(hex: 0xc8d0f5),
                secondaryText: ThemeRGB(hex: 0xa9b1d6),
                muted: ThemeRGB(hex: 0x737aa2),
                accent: ThemeRGB(hex: 0x7aa2f7),
                danger: ThemeRGB(hex: 0xf7768e),
                warning: ThemeRGB(hex: 0xe0af68),
                good: ThemeRGB(hex: 0x9ece6a),
                userRow: ThemeRGB(hex: 0x333954),
                codeText: ThemeRGB(hex: 0x7dcfff),
                codeBackground: ThemeRGB(hex: 0x1b1e2e),
                markdown: MarkdownThemePalette(
                    userForeground: MarkdownColor(hex: 0xc8d0f5),
                    assistantForeground: MarkdownColor(hex: 0xc0caf5),
                    strong: MarkdownColor(hex: 0xc8d0f5),
                    emphasis: MarkdownColor(hex: 0xbb9af7),
                    deleted: MarkdownColor(hex: 0x737aa2),
                    codeBackground: MarkdownColor(hex: 0x7aa2f7, opacity: 0.10),
                    codeBorder: MarkdownColor(hex: 0x7aa2f7, opacity: 0.22),
                    quoteForeground: MarkdownColor(hex: 0x9aa5ce),
                    link: MarkdownColor(hex: 0x7dcfff),
                    tableHeaderBackground: MarkdownColor(hex: 0x7aa2f7, opacity: 0.12),
                    evenRowBackground: MarkdownColor(hex: 0xffffff, opacity: 0.03)
                )
            )
        case .rosePine:
            return AppThemePalette(
                background: ThemeRGB(hex: 0x1e1b2c),
                panel: ThemeRGB(hex: 0x262338),
                panel2: ThemeRGB(hex: 0x2f2b45),
                line: ThemeRGB(hex: 0x3c3754),
                lineBright: ThemeRGB(hex: 0xc4a7e7),
                text: ThemeRGB(hex: 0xe0def4),
                secondaryText: ThemeRGB(hex: 0xc8c5dd),
                muted: ThemeRGB(hex: 0x8a85a3),
                accent: ThemeRGB(hex: 0xc4a7e7),
                danger: ThemeRGB(hex: 0xeb6f92),
                warning: ThemeRGB(hex: 0xf6c177),
                good: ThemeRGB(hex: 0x9ccfd8),
                userRow: ThemeRGB(hex: 0x2f2b45),
                codeText: ThemeRGB(hex: 0xf6c177),
                codeBackground: ThemeRGB(hex: 0x17151f),
                markdown: MarkdownThemePalette(
                    userForeground: MarkdownColor(hex: 0xe0def4),
                    assistantForeground: MarkdownColor(hex: 0xe0def4),
                    strong: MarkdownColor(hex: 0xe0def4),
                    emphasis: MarkdownColor(hex: 0xebbcba),
                    deleted: MarkdownColor(hex: 0x8a85a3),
                    codeBackground: MarkdownColor(hex: 0xc4a7e7, opacity: 0.10),
                    codeBorder: MarkdownColor(hex: 0xc4a7e7, opacity: 0.22),
                    quoteForeground: MarkdownColor(hex: 0x908caa),
                    link: MarkdownColor(hex: 0xebbcba),
                    tableHeaderBackground: MarkdownColor(hex: 0xc4a7e7, opacity: 0.12),
                    evenRowBackground: MarkdownColor(hex: 0xffffff, opacity: 0.03)
                )
            )
        case .oxocarbon:
            return AppThemePalette(
                background: ThemeRGB(hex: 0x15161a),
                panel: ThemeRGB(hex: 0x1d1e23),
                panel2: ThemeRGB(hex: 0x27282e),
                line: ThemeRGB(hex: 0x393a41),
                lineBright: ThemeRGB(hex: 0x78a9ff),
                text: ThemeRGB(hex: 0xf2f4f8),
                secondaryText: ThemeRGB(hex: 0xdde1e6),
                muted: ThemeRGB(hex: 0xa2a9b0),
                accent: ThemeRGB(hex: 0x78a9ff),
                danger: ThemeRGB(hex: 0xff7eb6),
                warning: ThemeRGB(hex: 0xf1c21b),
                good: ThemeRGB(hex: 0x42be65),
                userRow: ThemeRGB(hex: 0x27282e),
                codeText: ThemeRGB(hex: 0xbe95ff),
                codeBackground: ThemeRGB(hex: 0x0f1013),
                markdown: MarkdownThemePalette(
                    userForeground: MarkdownColor(hex: 0xf2f4f8),
                    assistantForeground: MarkdownColor(hex: 0xdde1e6),
                    strong: MarkdownColor(hex: 0xf2f4f8),
                    emphasis: MarkdownColor(hex: 0xbe95ff),
                    deleted: MarkdownColor(hex: 0xa2a9b0),
                    codeBackground: MarkdownColor(hex: 0xbe95ff, opacity: 0.10),
                    codeBorder: MarkdownColor(hex: 0x78a9ff, opacity: 0.22),
                    quoteForeground: MarkdownColor(hex: 0xa2a9b0),
                    link: MarkdownColor(hex: 0x78a9ff),
                    tableHeaderBackground: MarkdownColor(hex: 0x78a9ff, opacity: 0.12),
                    evenRowBackground: MarkdownColor(hex: 0xffffff, opacity: 0.03)
                )
            )
        case .seoul256:
            return AppThemePalette(
                background: ThemeRGB(red: 0.227, green: 0.227, blue: 0.227),
                panel: ThemeRGB(red: 0.188, green: 0.188, blue: 0.188),
                panel2: ThemeRGB(red: 0.306, green: 0.306, blue: 0.306),
                line: ThemeRGB(red: 0.384, green: 0.384, blue: 0.384),
                lineBright: ThemeRGB(red: 0.847, green: 0.686, blue: 0.373),
                text: ThemeRGB(red: 0.816, green: 0.816, blue: 0.816),
                secondaryText: ThemeRGB(red: 0.776, green: 0.776, blue: 0.776),
                muted: ThemeRGB(red: 0.627, green: 0.627, blue: 0.627),
                accent: ThemeRGB(red: 0.522, green: 0.678, blue: 0.831),
                danger: ThemeRGB(red: 0.839, green: 0.529, blue: 0.529),
                warning: ThemeRGB(hex: 0xd8af5f),
                good: ThemeRGB(red: 0.373, green: 0.525, blue: 0.373),
                userRow: ThemeRGB(red: 0.267, green: 0.267, blue: 0.267),
                codeText: ThemeRGB(red: 0.847, green: 0.686, blue: 0.373),
                codeBackground: ThemeRGB(red: 0.188, green: 0.188, blue: 0.188),
                markdown: MarkdownThemePalette(
                    userForeground: MarkdownColor(hex: 0xdadada),
                    assistantForeground: MarkdownColor(hex: 0xd0d0d0),
                    strong: MarkdownColor(hex: 0xdadada),
                    emphasis: MarkdownColor(hex: 0xd7afaf),
                    deleted: MarkdownColor(hex: 0x9e9e9e),
                    codeBackground: MarkdownColor(hex: 0xd8af5f, opacity: 0.12),
                    codeBorder: MarkdownColor(hex: 0xd8af5f, opacity: 0.24),
                    quoteForeground: MarkdownColor(hex: 0xbcbcbc),
                    link: MarkdownColor(hex: 0x85add4),
                    tableHeaderBackground: MarkdownColor(hex: 0x85add4, opacity: 0.14),
                    evenRowBackground: MarkdownColor(hex: 0xffffff, opacity: 0.035)
                )
            )
        case .ayuLight:
            return AppThemePalette(
                background: ThemeRGB(hex: 0xfafafa),
                panel: ThemeRGB(hex: 0xf0f0f0),
                panel2: ThemeRGB(hex: 0xffffff),
                line: ThemeRGB(hex: 0xdedede),
                lineBright: ThemeRGB(hex: 0xa65c00),
                text: ThemeRGB(hex: 0x575f66),
                secondaryText: ThemeRGB(hex: 0x5c6773),
                muted: ThemeRGB(hex: 0x737d85),
                accent: ThemeRGB(hex: 0xa65c00),
                danger: ThemeRGB(hex: 0xb73232),
                warning: ThemeRGB(hex: 0xb36b00),
                good: ThemeRGB(hex: 0x557400),
                userRow: ThemeRGB(hex: 0xf0eee4),
                codeText: ThemeRGB(hex: 0x874b00),
                codeBackground: ThemeRGB(hex: 0xf0f0f0),
                markdown: MarkdownThemePalette(
                    userForeground: MarkdownColor(hex: 0x575f66),
                    assistantForeground: MarkdownColor(hex: 0x575f66),
                    strong: MarkdownColor(hex: 0x3e4b59),
                    emphasis: MarkdownColor(hex: 0xa65c00),
                    deleted: MarkdownColor(hex: 0x737d85),
                    codeBackground: MarkdownColor(hex: 0xa65c00, opacity: 0.10),
                    codeBorder: MarkdownColor(hex: 0xa65c00, opacity: 0.24),
                    quoteForeground: MarkdownColor(hex: 0x5c6773),
                    link: MarkdownColor(hex: 0x286e9d),
                    tableHeaderBackground: MarkdownColor(hex: 0xa65c00, opacity: 0.10),
                    evenRowBackground: MarkdownColor(hex: 0x000000, opacity: 0.025)
                )
            )
        case .githubLight:
            return AppThemePalette(
                background: ThemeRGB(hex: 0xffffff),
                panel: ThemeRGB(hex: 0xf6f8fa),
                panel2: ThemeRGB(hex: 0xeaeef2),
                line: ThemeRGB(hex: 0xd1d9e0),
                lineBright: ThemeRGB(hex: 0x0969da),
                text: ThemeRGB(hex: 0x1f2328),
                secondaryText: ThemeRGB(hex: 0x424a53),
                muted: ThemeRGB(hex: 0x59636e),
                accent: ThemeRGB(hex: 0x0969da),
                danger: ThemeRGB(hex: 0xb42318),
                warning: ThemeRGB(hex: 0x9a6700),
                good: ThemeRGB(hex: 0x1a7f37),
                userRow: ThemeRGB(hex: 0xf6f8fa),
                codeText: ThemeRGB(hex: 0x8250df),
                codeBackground: ThemeRGB(hex: 0xf6f8fa),
                markdown: MarkdownThemePalette(
                    userForeground: MarkdownColor(hex: 0x1f2328),
                    assistantForeground: MarkdownColor(hex: 0x1f2328),
                    strong: MarkdownColor(hex: 0x1f2328),
                    emphasis: MarkdownColor(hex: 0x8250df),
                    deleted: MarkdownColor(hex: 0x59636e),
                    codeBackground: MarkdownColor(hex: 0x8250df, opacity: 0.10),
                    codeBorder: MarkdownColor(hex: 0x0969da, opacity: 0.22),
                    quoteForeground: MarkdownColor(hex: 0x59636e),
                    link: MarkdownColor(hex: 0x0969da),
                    tableHeaderBackground: MarkdownColor(hex: 0x0969da, opacity: 0.10),
                    evenRowBackground: MarkdownColor(hex: 0x000000, opacity: 0.025)
                )
            )
        }
    }
}

enum AppFonts {
    static let installedHackFamily = ["Hack Nerd Font", "Hack Nerd Font Mono"].first(where: FontFamilies.isInstalled)
    static func scaled(_ size: CGFloat) -> CGFloat { size * TextSizePreference.scale }

    static func ui(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        interface(size, weight: weight, heading: false)
    }

    static func heading(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        interface(size, weight: weight, heading: true)
    }

    static func code(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let size = scaled(size)
        if let family = FontPreference.code.fontFamily {
            return .custom(family, size: size).weight(weight)
        }
        return .system(size: size, weight: weight, design: .monospaced)
    }

    static func nsUI(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        nsInterface(size, weight: weight, heading: false)
    }

    static func nsHeading(_ size: CGFloat, weight: NSFont.Weight = .semibold) -> NSFont {
        nsInterface(size, weight: weight, heading: true)
    }

    static func nsCode(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let size = scaled(size)
        if let family = FontPreference.code.fontFamily, let font = nsFont(family: family, size: size, weight: weight) {
            return font
        }
        return NSFont.monospacedSystemFont(ofSize: size, weight: weight)
    }

    private static func interface(_ size: CGFloat, weight: Font.Weight, heading: Bool) -> Font {
        let size = scaled(size)
        let choice = FontPreference.interface
        if let family = choice.customFamily {
            return .custom(family, size: size).weight(weight)
        }
        return .system(size: size, weight: weight, design: choice.design(heading: heading))
    }

    private static func nsInterface(_ size: CGFloat, weight: NSFont.Weight, heading: Bool) -> NSFont {
        let size = scaled(size)
        let choice = FontPreference.interface
        if let family = choice.customFamily, let font = nsFont(family: family, size: size, weight: weight) {
            return font
        }
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        if let descriptor = font.fontDescriptor.withDesign(choice.nsDesign(heading: heading)),
           let designed = NSFont(descriptor: descriptor, size: size) {
            return designed
        }
        return font
    }

    private static func nsFont(family: String, size: CGFloat, weight: NSFont.Weight) -> NSFont? {
        let descriptor = NSFontDescriptor(fontAttributes: [
            .family: family,
            .traits: [NSFontDescriptor.TraitKey.weight: weight.rawValue]
        ])
        return NSFont(descriptor: descriptor, size: size)
    }
}

struct AppTheme: Hashable {
    let choice: AppThemeChoice
    let palette: AppThemePalette
    let textStyle: TextStyle

    init(choice: AppThemeChoice, textStyle: TextStyle = .current) {
        self.choice = choice
        self.palette = choice.palette
        self.textStyle = textStyle
    }

    var background: Color { palette.background.color }
    var panel: Color { palette.panel.color }
    var panel2: Color { palette.panel2.color }
    var line: Color { palette.line.color }
    var lineBright: Color { palette.lineBright.color }
    var text: Color { palette.text.color }
    var secondaryText: Color { palette.secondaryText.color }
    var muted: Color { palette.muted.color }
    var brass: Color { palette.accent.color }
    var accentForeground: Color { palette.accent.contrastingForeground }
    var dangerForeground: Color { palette.danger.contrastingForeground }
    var toolRunning: Color { palette.accent.color }
    var danger: Color { palette.danger.color }
    var warning: Color { palette.warning.color }
    var good: Color { palette.good.color }
    var userRow: Color { palette.userRow.color }
    var codeText: Color { palette.codeText.color }
    var codeBackground: Color { palette.codeBackground.color }

}

private struct AppThemeEnvironmentKey: EnvironmentKey {
    static let defaultValue = AppTheme(choice: .oxocarbon)
}

extension EnvironmentValues {
    var appTheme: AppTheme {
        get { self[AppThemeEnvironmentKey.self] }
        set { self[AppThemeEnvironmentKey.self] = newValue }
    }
}

private extension Int {
    func clamped(to range: ClosedRange<Int>) -> Int {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}
