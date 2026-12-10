import SwiftUI

/// Calorie ring in the style of an activity ring: a teal-to-green gradient that keeps going
/// past 100% for another lap, with the tip casting a shadow on the ring below.
/// At the goal it switches to an orange-to-amber gradient with a glow.
struct CalorieRing: View {
    let total: Double
    let goal: Double

    @State private var shown: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var pct: Double { goal > 0 ? total / goal : 0 }

    var body: some View {
        ZStack {
            RingProgress(progress: shown, reached: pct >= 1)
            VStack(spacing: 0) {
                Text(fmt(total))
                    .font(.title2.bold())
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(goal - total >= 0 ? "\(fmt(goal - total)) left\nof \(fmt(goal))" : "\(fmt(total - goal)) over\nof \(fmt(goal))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 18)
        }
        .frame(width: 120, height: 120)
        .onAppear { sweep(from: 0) }
        .onChange(of: pct) { sweep(from: shown) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(fmt(total)) of \(fmt(goal)) calories")
    }

    private func sweep(from start: Double) {
        if reduceMotion {
            shown = pct
            return
        }
        shown = start
        // Longer sweep for extra laps, like the watch.
        withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.7 + min(pct, 3) * 0.25)) { shown = pct }
    }
}

private struct RingColors {
    let start: Color, end: Color, tip: Color

    static let normal = RingColors(
        start: Color(red: 0.05, green: 0.58, blue: 0.53),
        end: Color(red: 0.13, green: 0.77, blue: 0.37),
        tip: Color(red: 0.39, green: 0.84, blue: 0.56))
    static let reached = RingColors(
        start: Color(red: 0.92, green: 0.35, blue: 0.05),
        end: Color(red: 0.96, green: 0.62, blue: 0.04),
        tip: Color(red: 0.97, green: 0.74, blue: 0.33))
}

/// Draws the ring for a progress value. Animatable, so the sweep and laps animate smoothly.
private struct RingProgress: View, Animatable {
    var progress: Double
    var reached: Bool
    let lineWidth: CGFloat = 12

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let radius = (size - lineWidth) / 2
            let colors = reached ? RingColors.reached : RingColors.normal
            let ring = Circle().inset(by: lineWidth / 2)

            // Point on the ring at a fraction of a lap (0 = top, clockwise).
            let point: (Double) -> CGPoint = { fraction in
                let angle = 2 * Double.pi * fraction - Double.pi / 2
                return CGPoint(x: size / 2 + radius * cos(angle), y: size / 2 + radius * sin(angle))
            }

            ZStack {
                ring.stroke(colors.start.opacity(0.16), lineWidth: lineWidth)

                if progress > 0.001 && progress < 1 {
                    ring.trim(from: 0, to: progress)
                        .stroke(AngularGradient(colors: [colors.start, colors.end], center: .center,
                                                startAngle: .degrees(0), endAngle: .degrees(360 * progress)),
                                style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                    cap(colors.start, at: point(0))
                    cap(colors.end, at: point(progress))
                } else if progress >= 1 {
                    let lap = progress - progress.rounded(.down)
                    let tipColor = lap > 0.002 ? colors.tip : colors.end
                    let angle = 2 * Double.pi * lap - Double.pi / 2
                    // Shadow falls ahead of the tip, along the direction of travel.
                    let shadowX = -sin(angle) * 2, shadowY = cos(angle) * 2

                    // First lap: full gradient circle.
                    ring.stroke(AngularGradient(colors: [colors.start, colors.end], center: .center,
                                                startAngle: .degrees(0), endAngle: .degrees(360)),
                                lineWidth: lineWidth)
                        .rotationEffect(.degrees(-90))

                    // Tip shadow, clipped to the ring so it doesn't spill outside.
                    cap(tipColor, at: point(lap))
                        .shadow(color: .black.opacity(0.45), radius: 2, x: shadowX, y: shadowY)
                        .mask(ring.stroke(lineWidth: lineWidth))

                    // Second lap: continues from the end color to a lighter tint.
                    if lap > 0.002 {
                        ring.trim(from: 0, to: lap)
                            .stroke(AngularGradient(colors: [colors.end, colors.tip], center: .center,
                                                    startAngle: .degrees(0), endAngle: .degrees(360 * lap)),
                                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                            .rotationEffect(.degrees(-90))
                    }
                    cap(tipColor, at: point(lap))
                }
            }
            .frame(width: size, height: size)
            .compositingGroup()
            .shadow(color: reached ? Color.warnAmber.opacity(0.8) : .clear, radius: reached ? 6 : 0)
        }
    }

    /// Round end of the ring, drawn separately so the gradient doesn't bleed into the start.
    private func cap(_ color: Color, at point: CGPoint) -> some View {
        Circle()
            .fill(color)
            .frame(width: lineWidth, height: lineWidth)
            .position(point)
    }
}
