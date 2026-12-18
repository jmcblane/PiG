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

private struct MascotPalette {
    let base: Color
    let dark: Color
    let light: Color

    init(hex: String) {
        let cleaned = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let value = UInt32(cleaned, radix: 16) ?? 0x78a9ff
        let r = Double((value >> 16) & 0xff) / 255
        let g = Double((value >> 8) & 0xff) / 255
        let b = Double(value & 0xff) / 255
        base = Color(.sRGB, red: r, green: g, blue: b, opacity: 1)
        dark = Self.mix(r, g, b, with: (10 / 255, 12 / 255, 18 / 255), t: 0.72)
        light = Self.mix(r, g, b, with: (1, 1, 1), t: 0.75)
    }

    private static func mix(_ r: Double, _ g: Double, _ b: Double, with target: (Double, Double, Double), t: Double) -> Color {
        Color(
            .sRGB,
            red: r + (target.0 - r) * t,
            green: g + (target.1 - g) * t,
            blue: b + (target.2 - b) * t,
            opacity: 1
        )
    }
}

struct AgentAvatar: View {
    let icon: AgentIcon
    var size: CGFloat = 26

    var body: some View {
        let palette = MascotPalette(hex: icon.color)
        Canvas { context, canvasSize in
            let side = min(canvasSize.width, canvasSize.height)
            let scale = side / 32
            context.translateBy(x: (canvasSize.width - side) / 2, y: (canvasSize.height - side) / 2)
            context.scaleBy(x: scale, y: scale)
            draw(icon.mascot, in: &context, palette: palette)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func draw(_ mascot: AgentMascot, in ctx: inout GraphicsContext, palette p: MascotPalette) {
        let c = p.base
        let dk = p.dark
        let lt = p.light

        switch mascot {
        case .ghost:
            var body = Path()
            body.move(to: CGPoint(x: 6, y: 14.5))
            body.addArc(center: CGPoint(x: 16, y: 14.5), radius: 10, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            body.addLine(to: CGPoint(x: 26, y: 26))
            body.addLine(to: CGPoint(x: 22.7, y: 23.6))
            body.addLine(to: CGPoint(x: 19.3, y: 26))
            body.addLine(to: CGPoint(x: 16, y: 23.6))
            body.addLine(to: CGPoint(x: 12.7, y: 26))
            body.addLine(to: CGPoint(x: 9.3, y: 23.6))
            body.addLine(to: CGPoint(x: 6, y: 26))
            body.closeSubpath()
            ctx.fill(body, with: .color(c))
            fillCircle(&ctx, 12.2, 14, 2.2, dk)
            fillCircle(&ctx, 19.8, 14, 2.2, dk)
            fillCircle(&ctx, 12.8, 13.3, 0.8, .white)
            fillCircle(&ctx, 20.4, 13.3, 0.8, .white)

        case .cat:
            fillPolygon(&ctx, [(6, 14.5), (6.5, 4.5), (14, 9.5)], c)
            fillPolygon(&ctx, [(26, 14.5), (25.5, 4.5), (18, 9.5)], c)
            fillEllipse(&ctx, 16, 18, 10.5, 9, c)
            fillCircle(&ctx, 12, 17, 2, dk)
            fillCircle(&ctx, 20, 17, 2, dk)
            fillPolygon(&ctx, [(16, 19.4), (14.3, 21.2), (17.7, 21.2)], lt)

        case .fox:
            fillPolygon(&ctx, [(5.5, 14), (6, 3.5), (14.2, 9.5)], c)
            fillPolygon(&ctx, [(26.5, 14), (26, 3.5), (17.8, 9.5)], c)
            fillPolygon(&ctx, [(7.2, 11.5), (7.4, 6), (11.8, 9.4)], lt)
            fillPolygon(&ctx, [(24.8, 11.5), (24.6, 6), (20.2, 9.4)], lt)
            var head = Path()
            head.move(to: CGPoint(x: 5.5, y: 16.5))
            head.addCurve(to: CGPoint(x: 16, y: 9), control1: CGPoint(x: 5.5, y: 11.5), control2: CGPoint(x: 10, y: 9))
            head.addCurve(to: CGPoint(x: 26.5, y: 16.5), control1: CGPoint(x: 22, y: 9), control2: CGPoint(x: 26.5, y: 11.5))
            head.addCurve(to: CGPoint(x: 16, y: 27.5), control1: CGPoint(x: 26.5, y: 21), control2: CGPoint(x: 21.7, y: 26))
            head.addCurve(to: CGPoint(x: 5.5, y: 16.5), control1: CGPoint(x: 10.3, y: 26), control2: CGPoint(x: 5.5, y: 21))
            head.closeSubpath()
            ctx.fill(head, with: .color(c))
            var muzzle = Path()
            muzzle.move(to: CGPoint(x: 9.5, y: 20.5))
            muzzle.addCurve(to: CGPoint(x: 16, y: 27.3), control1: CGPoint(x: 11.5, y: 23.5), control2: CGPoint(x: 13.7, y: 26))
            muzzle.addCurve(to: CGPoint(x: 22.5, y: 20.5), control1: CGPoint(x: 18.3, y: 26), control2: CGPoint(x: 20.5, y: 23.5))
            muzzle.addCurve(to: CGPoint(x: 16, y: 21.3), control1: CGPoint(x: 20.3, y: 19.7), control2: CGPoint(x: 18.1, y: 20))
            muzzle.addCurve(to: CGPoint(x: 9.5, y: 20.5), control1: CGPoint(x: 13.9, y: 20), control2: CGPoint(x: 11.7, y: 19.7))
            muzzle.closeSubpath()
            ctx.fill(muzzle, with: .color(lt))
            fillCircle(&ctx, 12, 16.5, 1.9, dk)
            fillCircle(&ctx, 20, 16.5, 1.9, dk)
            fillCircle(&ctx, 16, 21, 1.6, dk)

        case .owl:
            var body = Path()
            body.move(to: CGPoint(x: 7, y: 8.5))
            body.addLine(to: CGPoint(x: 11.2, y: 11.5))
            body.addLine(to: CGPoint(x: 20.8, y: 11.5))
            body.addLine(to: CGPoint(x: 25, y: 8.5))
            body.addLine(to: CGPoint(x: 25, y: 18))
            body.addArc(center: CGPoint(x: 16, y: 18), radius: 9, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
            body.closeSubpath()
            ctx.fill(body, with: .color(c))
            fillCircle(&ctx, 11.8, 16, 4.1, lt)
            fillCircle(&ctx, 20.2, 16, 4.1, lt)
            fillCircle(&ctx, 11.8, 16, 2, dk)
            fillCircle(&ctx, 20.2, 16, 2, dk)
            fillPolygon(&ctx, [(16, 18.2), (14, 21.5), (18, 21.5)], dk)

        case .bear:
            fillCircle(&ctx, 8.5, 9.5, 4, c)
            fillCircle(&ctx, 23.5, 9.5, 4, c)
            fillCircle(&ctx, 8.5, 9.5, 2, lt)
            fillCircle(&ctx, 23.5, 9.5, 2, lt)
            fillCircle(&ctx, 16, 17.5, 10, c)
            fillEllipse(&ctx, 16, 20.5, 4.6, 3.4, lt)
            fillCircle(&ctx, 12, 15.5, 1.8, dk)
            fillCircle(&ctx, 20, 15.5, 1.8, dk)
            fillEllipse(&ctx, 16, 19.3, 2, 1.3, dk)

        case .bunny:
            fillRoundedRect(&ctx, 8.5, 3, 5, 12, 2.5, c)
            fillRoundedRect(&ctx, 18.5, 3, 5, 12, 2.5, c)
            fillRoundedRect(&ctx, 10, 5, 2, 7, 1, lt)
            fillRoundedRect(&ctx, 20, 5, 2, 7, 1, lt)
            fillEllipse(&ctx, 16, 20, 9.5, 7.8, c)
            fillCircle(&ctx, 12.3, 19, 1.8, dk)
            fillCircle(&ctx, 19.7, 19, 1.8, dk)
            fillEllipse(&ctx, 16, 21.5, 1.6, 1.1, lt)

        case .frog:
            fillCircle(&ctx, 10.2, 10.5, 4.3, c)
            fillCircle(&ctx, 21.8, 10.5, 4.3, c)
            fillEllipse(&ctx, 16, 19, 11, 8, c)
            fillCircle(&ctx, 10.2, 10.5, 2.3, lt)
            fillCircle(&ctx, 21.8, 10.5, 2.3, lt)
            fillCircle(&ctx, 10.2, 10.5, 1.2, dk)
            fillCircle(&ctx, 21.8, 10.5, 1.2, dk)
            var smile = Path()
            smile.move(to: CGPoint(x: 10.5, y: 19.5))
            smile.addCurve(to: CGPoint(x: 21.5, y: 19.5), control1: CGPoint(x: 12.7, y: 22.1), control2: CGPoint(x: 19.3, y: 22.1))
            ctx.stroke(smile, with: .color(dk), style: StrokeStyle(lineWidth: 2, lineCap: .round))

        case .octo:
            fillCircle(&ctx, 16, 13.5, 8.8, c)
            var legs = Path()
            for (x, y0, y1) in [(8.5, 19.5, 25.0), (12.2, 20.5, 26.5), (16.0, 21.0, 27.2), (19.8, 20.5, 26.5), (23.5, 19.5, 25.0)] {
                legs.move(to: CGPoint(x: x, y: y0))
                legs.addLine(to: CGPoint(x: x, y: y1))
            }
            ctx.stroke(legs, with: .color(c), style: StrokeStyle(lineWidth: 2.9, lineCap: .round))
            fillCircle(&ctx, 12.5, 13.8, 2.1, dk)
            fillCircle(&ctx, 19.5, 13.8, 2.1, dk)
            fillCircle(&ctx, 13.1, 13.1, 0.8, .white)
            fillCircle(&ctx, 20.1, 13.1, 0.8, .white)

        case .penguin:
            fillEllipse(&ctx, 16, 17, 9.5, 11, c)
            var belly = Path()
            belly.move(to: CGPoint(x: 10, y: 15.5))
            belly.addArc(center: CGPoint(x: 13.492, y: 15.741), radius: 3.5, startAngle: .degrees(183.95), endAngle: .degrees(315.78), clockwise: false)
            belly.addArc(center: CGPoint(x: 18.508, y: 15.741), radius: 3.5, startAngle: .degrees(224.22), endAngle: .degrees(356.05), clockwise: false)
            belly.addCurve(to: CGPoint(x: 16, y: 25), control1: CGPoint(x: 22, y: 20.5), control2: CGPoint(x: 19.5, y: 25))
            belly.addCurve(to: CGPoint(x: 10, y: 15.5), control1: CGPoint(x: 12.5, y: 25), control2: CGPoint(x: 10, y: 20.5))
            belly.closeSubpath()
            ctx.fill(belly, with: .color(lt))
            fillCircle(&ctx, 12.5, 14.8, 1.7, dk)
            fillCircle(&ctx, 19.5, 14.8, 1.7, dk)
            fillPolygon(&ctx, [(16, 17), (13.8, 19.4), (18.2, 19.4)], dk)

        case .whale:
            var spout = Path()
            spout.move(to: CGPoint(x: 16, y: 9))
            spout.addLine(to: CGPoint(x: 16, y: 5.5))
            spout.move(to: CGPoint(x: 16, y: 6.2))
            spout.addCurve(to: CGPoint(x: 12, y: 4.7), control1: CGPoint(x: 14.2, y: 4.2), control2: CGPoint(x: 12, y: 4.7))
            spout.move(to: CGPoint(x: 16, y: 6.2))
            spout.addCurve(to: CGPoint(x: 20, y: 4.7), control1: CGPoint(x: 17.8, y: 4.2), control2: CGPoint(x: 20, y: 4.7))
            ctx.stroke(spout, with: .color(lt), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            var body = Path()
            body.move(to: CGPoint(x: 5, y: 18))
            body.addCurve(to: CGPoint(x: 16, y: 9), control1: CGPoint(x: 5, y: 12.5), control2: CGPoint(x: 9.8, y: 9))
            body.addCurve(to: CGPoint(x: 27, y: 18), control1: CGPoint(x: 22.2, y: 9), control2: CGPoint(x: 27, y: 12.5))
            body.addCurve(to: CGPoint(x: 16, y: 25.5), control1: CGPoint(x: 27, y: 22.5), control2: CGPoint(x: 22.5, y: 25.5))
            body.addCurve(to: CGPoint(x: 5, y: 18), control1: CGPoint(x: 9.5, y: 25.5), control2: CGPoint(x: 5, y: 22.5))
            body.closeSubpath()
            ctx.fill(body, with: .color(c))
            var belly = Path()
            belly.move(to: CGPoint(x: 7.5, y: 22))
            belly.addCurve(to: CGPoint(x: 24.5, y: 22), control1: CGPoint(x: 10, y: 24.5), control2: CGPoint(x: 22, y: 24.5))
            belly.addCurve(to: CGPoint(x: 7.5, y: 22), control1: CGPoint(x: 22, y: 20.6), control2: CGPoint(x: 10, y: 20.6))
            belly.closeSubpath()
            ctx.fill(belly, with: .color(lt))
            fillCircle(&ctx, 11.5, 17, 1.8, dk)
            fillCircle(&ctx, 20.5, 17, 1.8, dk)

        case .sprout:
            var leaves = Path()
            leaves.move(to: CGPoint(x: 16, y: 9.5))
            leaves.addLine(to: CGPoint(x: 16, y: 5.5))
            leaves.move(to: CGPoint(x: 16, y: 7.2))
            leaves.addCurve(to: CGPoint(x: 9.8, y: 4.8), control1: CGPoint(x: 13.4, y: 4.2), control2: CGPoint(x: 9.8, y: 4.8))
            leaves.addCurve(to: CGPoint(x: 14, y: 8.4), control1: CGPoint(x: 9.8, y: 4.8), control2: CGPoint(x: 10.3, y: 8.4))
            leaves.move(to: CGPoint(x: 16, y: 7.2))
            leaves.addCurve(to: CGPoint(x: 22.2, y: 4.8), control1: CGPoint(x: 18.6, y: 4.2), control2: CGPoint(x: 22.2, y: 4.8))
            leaves.addCurve(to: CGPoint(x: 18, y: 8.4), control1: CGPoint(x: 22.2, y: 4.8), control2: CGPoint(x: 21.7, y: 8.4))
            ctx.stroke(leaves, with: .color(lt), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            fillCircle(&ctx, 16, 18.5, 9.3, c)
            fillCircle(&ctx, 12.5, 17.5, 1.9, dk)
            fillCircle(&ctx, 19.5, 17.5, 1.9, dk)
            var smile = Path()
            smile.move(to: CGPoint(x: 13.5, y: 21.5))
            smile.addCurve(to: CGPoint(x: 18.5, y: 21.5), control1: CGPoint(x: 14.7, y: 22.7), control2: CGPoint(x: 17.3, y: 22.7))
            ctx.stroke(smile, with: .color(dk), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))

        case .cloud:
            fillCircle(&ctx, 11, 16.5, 6, c)
            fillCircle(&ctx, 21, 16.5, 6, c)
            fillCircle(&ctx, 16, 12.5, 6.8, c)
            fillRoundedRect(&ctx, 8.5, 16, 15, 6.5, 3, c)
            fillCircle(&ctx, 12.5, 16.2, 1.8, dk)
            fillCircle(&ctx, 19.5, 16.2, 1.8, dk)
            var smile = Path()
            smile.move(to: CGPoint(x: 13.8, y: 19.6))
            smile.addCurve(to: CGPoint(x: 18.2, y: 19.6), control1: CGPoint(x: 14.8, y: 20.7), control2: CGPoint(x: 17.2, y: 20.7))
            ctx.stroke(smile, with: .color(dk), style: StrokeStyle(lineWidth: 1.7, lineCap: .round))

        case .star:
            fillPolygon(&ctx, [
                (16, 3), (19.8, 10.6), (28.2, 11.7), (22.1, 17.6), (23.6, 26),
                (16, 22), (8.4, 26), (9.9, 17.6), (3.8, 11.7), (12.2, 10.6)
            ], c)
            fillCircle(&ctx, 13, 15.4, 1.8, dk)
            fillCircle(&ctx, 19, 15.4, 1.8, dk)

        case .flame:
            var body = Path()
            body.move(to: CGPoint(x: 16, y: 3.5))
            body.addCurve(to: CGPoint(x: 25.5, y: 18.7), control1: CGPoint(x: 20.5, y: 8.7), control2: CGPoint(x: 25.5, y: 13))
            body.addArc(center: CGPoint(x: 16, y: 18.7), radius: 9.5, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
            body.addCurve(to: CGPoint(x: 10.7, y: 9.5), control1: CGPoint(x: 6.5, y: 15.2), control2: CGPoint(x: 8.5, y: 12.2))
            body.addCurve(to: CGPoint(x: 12.9, y: 12.7), control1: CGPoint(x: 10.9, y: 11.7), control2: CGPoint(x: 12.2, y: 12.7))
            body.addCurve(to: CGPoint(x: 16, y: 3.5), control1: CGPoint(x: 13.4, y: 9.5), control2: CGPoint(x: 14.1, y: 6.3))
            body.closeSubpath()
            ctx.fill(body, with: .color(c))
            fillCircle(&ctx, 12.8, 18.8, 1.9, dk)
            fillCircle(&ctx, 19.2, 18.8, 1.9, dk)
            fillCircle(&ctx, 13.3, 18.2, 0.7, .white)
            fillCircle(&ctx, 19.7, 18.2, 0.7, .white)

        case .bot:
            var antenna = Path()
            antenna.move(to: CGPoint(x: 16, y: 3.5))
            antenna.addLine(to: CGPoint(x: 16, y: 7.5))
            ctx.stroke(antenna, with: .color(c), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            fillCircle(&ctx, 16, 3, 2, lt)
            fillRoundedRect(&ctx, 4.5, 7.5, 23, 19, 6.5, c)
            fillRoundedRect(&ctx, 7.5, 11, 17, 10, 4, dk)
            fillCircle(&ctx, 12.3, 16, 2.1, lt)
            fillCircle(&ctx, 19.7, 16, 2.1, lt)

        case .dino:
            fillPolygon(&ctx, [(10, 9), (12, 4), (14.5, 8.2)], lt)
            fillPolygon(&ctx, [(15, 8), (17.5, 3.5), (19.5, 8.5)], lt)
            fillPolygon(&ctx, [(20, 9.5), (23, 5.5), (24, 11)], lt)
            var head = Path()
            head.move(to: CGPoint(x: 6.5, y: 17.5))
            head.addCurve(to: CGPoint(x: 16.3, y: 8), control1: CGPoint(x: 6.5, y: 12), control2: CGPoint(x: 10.5, y: 8))
            head.addCurve(to: CGPoint(x: 26, y: 17.5), control1: CGPoint(x: 21.9, y: 8), control2: CGPoint(x: 26, y: 11.8))
            head.addCurve(to: CGPoint(x: 16.3, y: 26), control1: CGPoint(x: 26, y: 22.7), control2: CGPoint(x: 22, y: 26))
            head.addCurve(to: CGPoint(x: 6.5, y: 17.5), control1: CGPoint(x: 10.5, y: 26), control2: CGPoint(x: 6.5, y: 22.7))
            head.closeSubpath()
            ctx.fill(head, with: .color(c))
            fillCircle(&ctx, 12.5, 16.5, 2, dk)
            fillCircle(&ctx, 19.5, 16.5, 2, dk)
            var smile = Path()
            smile.move(to: CGPoint(x: 13, y: 21))
            smile.addCurve(to: CGPoint(x: 19, y: 21), control1: CGPoint(x: 14.4, y: 22.3), control2: CGPoint(x: 17.6, y: 22.3))
            ctx.stroke(smile, with: .color(dk), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))

        case .mushroom:
            var cap = Path()
            cap.move(to: CGPoint(x: 5, y: 17))
            cap.addCurve(to: CGPoint(x: 16, y: 5.5), control1: CGPoint(x: 5, y: 10.2), control2: CGPoint(x: 9.8, y: 5.5))
            cap.addCurve(to: CGPoint(x: 27, y: 17), control1: CGPoint(x: 22.2, y: 5.5), control2: CGPoint(x: 27, y: 10.2))
            cap.closeSubpath()
            ctx.fill(cap, with: .color(c))
            fillCircle(&ctx, 11, 11.5, 2.1, lt)
            fillCircle(&ctx, 19.5, 10, 1.7, lt)
            fillCircle(&ctx, 22.5, 14, 1.4, lt)
            fillRoundedRect(&ctx, 9.5, 16.5, 13, 10.5, 4.5, lt)
            fillCircle(&ctx, 13.3, 21, 1.5, dk)
            fillCircle(&ctx, 18.7, 21, 1.5, dk)

        case .alien:
            var antennae = Path()
            antennae.move(to: CGPoint(x: 10.5, y: 5))
            antennae.addLine(to: CGPoint(x: 12.5, y: 9))
            antennae.move(to: CGPoint(x: 21.5, y: 5))
            antennae.addLine(to: CGPoint(x: 19.5, y: 9))
            ctx.stroke(antennae, with: .color(c), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            fillCircle(&ctx, 10, 4.6, 1.8, lt)
            fillCircle(&ctx, 22, 4.6, 1.8, lt)
            fillEllipse(&ctx, 16, 17.5, 10, 9, c)
            fillEllipse(&ctx, 12, 17, 2.6, 3.2, dk)
            fillEllipse(&ctx, 20, 17, 2.6, 3.2, dk)
            fillCircle(&ctx, 12.6, 15.8, 0.9, .white)
            fillCircle(&ctx, 20.6, 15.8, 0.9, .white)

        case .bee:
            fillEllipse(&ctx, 11.5, 8.5, 4, 3, lt.opacity(0.85))
            fillEllipse(&ctx, 20.5, 8.5, 4, 3, lt.opacity(0.85))
            fillEllipse(&ctx, 16, 18, 10, 8.5, c)
            fillRoundedRect(&ctx, 6.5, 16.8, 19, 2.6, 1.2, dk.opacity(0.55))
            fillRoundedRect(&ctx, 8.2, 21.2, 15.6, 2.4, 1.2, dk.opacity(0.55))
            fillCircle(&ctx, 12.2, 14.2, 1.8, dk)
            fillCircle(&ctx, 19.8, 14.2, 1.8, dk)

        case .crab:
            var claws = Path()
            claws.move(to: CGPoint(x: 6.5, y: 13))
            claws.addCurve(to: CGPoint(x: 6.5, y: 5.5), control1: CGPoint(x: 4, y: 11), control2: CGPoint(x: 4, y: 7.5))
            claws.addCurve(to: CGPoint(x: 10.3, y: 7.3), control1: CGPoint(x: 7.5, y: 7.7), control2: CGPoint(x: 9, y: 8))
            claws.move(to: CGPoint(x: 25.5, y: 13))
            claws.addCurve(to: CGPoint(x: 25.5, y: 5.5), control1: CGPoint(x: 28, y: 11), control2: CGPoint(x: 28, y: 7.5))
            claws.addCurve(to: CGPoint(x: 21.7, y: 7.3), control1: CGPoint(x: 24.5, y: 7.7), control2: CGPoint(x: 23, y: 8))
            ctx.stroke(claws, with: .color(c), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
            var stalks = Path()
            stalks.move(to: CGPoint(x: 12, y: 12))
            stalks.addLine(to: CGPoint(x: 12, y: 9))
            stalks.move(to: CGPoint(x: 20, y: 12))
            stalks.addLine(to: CGPoint(x: 20, y: 9))
            ctx.stroke(stalks, with: .color(c), style: StrokeStyle(lineWidth: 2.2))
            fillCircle(&ctx, 12, 8.5, 2.2, lt)
            fillCircle(&ctx, 20, 8.5, 2.2, lt)
            fillCircle(&ctx, 12, 8.5, 1.1, dk)
            fillCircle(&ctx, 20, 8.5, 1.1, dk)
            fillEllipse(&ctx, 16, 19, 9.5, 7.2, c)
            var smile = Path()
            smile.move(to: CGPoint(x: 13, y: 19.5))
            smile.addCurve(to: CGPoint(x: 19, y: 19.5), control1: CGPoint(x: 14.3, y: 20.9), control2: CGPoint(x: 17.7, y: 20.9))
            ctx.stroke(smile, with: .color(dk), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
        }
    }

    private func fillCircle(_ ctx: inout GraphicsContext, _ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ color: Color) {
        ctx.fill(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: .color(color))
    }

    private func fillEllipse(_ ctx: inout GraphicsContext, _ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ color: Color) {
        ctx.fill(Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2)), with: .color(color))
    }

    private func fillRoundedRect(_ ctx: inout GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ color: Color) {
        ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r), with: .color(color))
    }

    private func fillPolygon(_ ctx: inout GraphicsContext, _ points: [(CGFloat, CGFloat)], _ color: Color) {
        guard let first = points.first else { return }
        var path = Path()
        path.move(to: CGPoint(x: first.0, y: first.1))
        for p in points.dropFirst() {
            path.addLine(to: CGPoint(x: p.0, y: p.1))
        }
        path.closeSubpath()
        ctx.fill(path, with: .color(color))
    }
}
