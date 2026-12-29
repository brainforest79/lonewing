import SwiftUI

/// The settings button icon: a square with three sliders.
struct SettingsIcon: View {
    var body: some View {
        Canvas { context, size in
            let shading = GraphicsContext.Shading.foreground
            context.stroke(Path(CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)),
                           with: shading, lineWidth: 2)

            let left = size.width * 0.16, right = size.width * 0.84
            let knobWidth = size.width * 0.13, knobHeight = size.height * 0.24
            // (height of the slider, position of the knob along it)
            let sliders: [(CGFloat, CGFloat)] = [(0.28, 0.62), (0.5, 0.38), (0.72, 0.8)]
            for (y, knob) in sliders {
                let lineY = size.height * y
                let knobX = left + (right - left) * knob
                // The line stops at the knob, so the hollow knob shows no line through it.
                var line = Path()
                line.move(to: CGPoint(x: left, y: lineY))
                line.addLine(to: CGPoint(x: knobX - knobWidth / 2, y: lineY))
                line.move(to: CGPoint(x: knobX + knobWidth / 2, y: lineY))
                line.addLine(to: CGPoint(x: right, y: lineY))
                context.stroke(line, with: shading, lineWidth: 1.5)
                let knobRect = CGRect(x: knobX - knobWidth / 2, y: lineY - knobHeight / 2,
                                      width: knobWidth, height: knobHeight)
                context.stroke(Path(knobRect), with: shading, lineWidth: 1.5)
            }
        }
        .frame(width: 44, height: 44)   // same size as the X button on the settings screen
    }
}

/// The journey button icon: a square with a path from a start dot to a bigger dot (the center).
struct JourneyIcon: View {
    var body: some View {
        Canvas { context, size in
            let shading = GraphicsContext.Shading.foreground
            context.stroke(Path(CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)),
                           with: shading, lineWidth: 2)
            let start = CGPoint(x: size.width * 0.26, y: size.height * 0.72)
            let end = CGPoint(x: size.width * 0.72, y: size.height * 0.3)
            var path = Path()
            path.move(to: start)
            path.addCurve(to: end,
                          control1: CGPoint(x: size.width * 0.3, y: size.height * 0.3),
                          control2: CGPoint(x: size.width * 0.55, y: size.height * 0.75))
            context.stroke(path, with: shading, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
            context.fill(Path(ellipseIn: CGRect(x: start.x - 3, y: start.y - 3, width: 6, height: 6)), with: shading)
            context.fill(Path(ellipseIn: CGRect(x: end.x - 5, y: end.y - 5, width: 10, height: 10)), with: shading)
        }
        .frame(width: 44, height: 44)   // same size as the other icons
    }
}

/// The high scores button icon: a square with three bars (a podium).
struct ScoresIcon: View {
    var body: some View {
        Canvas { context, size in
            let shading = GraphicsContext.Shading.foreground
            context.stroke(Path(CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)),
                           with: shading, lineWidth: 2)
            let barWidth = size.width * 0.17
            let base = size.height * 0.75
            // (center x, height) of the left, middle and right bar
            for (x, height) in [(0.3, 0.28), (0.5, 0.45), (0.7, 0.18)] as [(CGFloat, CGFloat)] {
                context.fill(Path(CGRect(x: size.width * x - barWidth / 2, y: base - size.height * height,
                                         width: barWidth, height: size.height * height)), with: shading)
            }
        }
        .frame(width: 44, height: 44)   // same size as the other icons
    }
}

/// The medals button icon: a square with a small hexagon and a filled dot.
struct MedalsIcon: View {
    var body: some View {
        Canvas { context, size in
            let shading = GraphicsContext.Shading.foreground
            context.stroke(Path(CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)),
                           with: shading, lineWidth: 2)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = size.width * 0.28
            var hexagon = Path()
            for i in 0..<6 {
                let angle = CGFloat(i) * .pi / 3 - .pi / 2   // a point at the top
                let point = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
                if i == 0 { hexagon.move(to: point) } else { hexagon.addLine(to: point) }
            }
            hexagon.closeSubpath()
            context.stroke(hexagon, with: shading, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            context.fill(Path(ellipseIn: CGRect(x: center.x - 3, y: center.y - 3, width: 6, height: 6)), with: shading)
        }
        .frame(width: 44, height: 44)   // same size as the other icons
    }
}

/// The back button icon: a square with the same left chevron as the lobby button on the crash screen
/// (11 points wide, 22 high, centered).
struct BackIcon: View {
    var body: some View {
        Canvas { context, size in
            let shading = GraphicsContext.Shading.foreground
            context.stroke(Path(CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)),
                           with: shading, lineWidth: 2)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            var chevron = Path()
            chevron.move(to: CGPoint(x: center.x + 5, y: center.y - 11))
            chevron.addLine(to: CGPoint(x: center.x - 6, y: center.y))
            chevron.addLine(to: CGPoint(x: center.x + 5, y: center.y + 11))
            context.stroke(chevron, with: shading, lineWidth: 2)
        }
        .frame(width: 44, height: 44)   // same size as the other icons
    }
}

/// The about button icon: an "i" in a square box.
struct AboutIcon: View {
    var body: some View {
        ZStack {
            Rectangle().stroke(lineWidth: 2)
            Text("i")
                .font(.system(size: 24, weight: .bold, design: .monospaced))
        }
        .frame(width: 44, height: 44)   // same size as the other icons
    }
}
