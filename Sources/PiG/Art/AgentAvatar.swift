import SwiftUI

extension Color {
    init(hexString hex: String) {
        let cleaned = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let value = UInt32(cleaned, radix: 16) ?? 0x78a9ff
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xff) / 255,
            green: Double((value >> 8) & 0xff) / 255,
            blue: Double(value & 0xff) / 255,
            opacity: 1
        )
    }
}

struct AgentAvatar: View {
    let icon: AgentIcon
    var size: CGFloat = 26

    var body: some View {
        let tint = Color(hexString: icon.color)
        let shape = RoundedRectangle(cornerRadius: max(4, size * 0.25), style: .continuous)
        Image(systemName: icon.symbol)
            .font(.system(size: size * 0.52, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(shape.fill(tint.opacity(0.18)))
            .overlay(shape.strokeBorder(tint.opacity(0.45), lineWidth: 1))
            .accessibilityHidden(true)
    }
}
