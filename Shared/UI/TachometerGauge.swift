import SwiftUI

/// Instrument-cluster tachometer showing combined social media use against the
/// daily limit. Sweeps to full scale and back on appear ("ignition check").
struct TachometerGauge: View {
    var usedMinutes: Double
    var limitMinutes: Double
    var locked: Bool = false
    var caption: String = "Social media today"

    @State private var needleValue: Double = 0
    @State private var didIgnite = false

    private let startAngle: Double = 135
    private let sweep: Double = 270

    private var scaleMax: Double {
        let base = max(limitMinutes * 1.25, usedMinutes * 1.05, 10)
        return (base / 5).rounded(.up) * 5
    }

    private var limitFraction: Double { min(1, limitMinutes / scaleMax) }
    private var over: Bool { usedMinutes > limitMinutes }

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let radius = side / 2
            let ring = max(8, side * 0.035)

            ZStack {
                // Bezel
                Circle()
                    .fill(Theme.surfaceSunken)
                    .overlay(Circle().strokeBorder(Theme.titaniumEdge, lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.35), radius: 18, y: 10)

                // Track
                arc(from: 0, to: 1)
                    .stroke(Theme.stroke, style: StrokeStyle(lineWidth: ring, lineCap: .round))
                    .padding(ring * 1.6)

                // Redline zone
                arc(from: limitFraction, to: 1)
                    .stroke(Theme.redline.opacity(0.85), style: StrokeStyle(lineWidth: ring, lineCap: .butt))
                    .padding(ring * 1.6)

                // Live progress
                arc(from: 0, to: min(1, needleValue / scaleMax))
                    .stroke(over || locked ? AnyShapeStyle(Theme.redline) : AnyShapeStyle(Theme.modenaGradient),
                            style: StrokeStyle(lineWidth: ring, lineCap: .round))
                    .padding(ring * 1.6)
                    .shadow(color: (over || locked ? Theme.redline : Theme.accent).opacity(0.45), radius: 8)

                ticks(radius: radius - ring * 3.4)
                labels(radius: radius - ring * 5.6, fontSize: side * 0.045)

                needle(length: radius - ring * 3.2, width: max(3, side * 0.012))

                readout(side: side)
                    .offset(y: side * 0.13)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .onAppear(perform: ignite)
        .onChange(of: usedMinutes) { _, newValue in
            withAnimation(Motion.needle) { needleValue = newValue }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    // MARK: Parts

    private func arc(from: Double, to: Double) -> some Shape {
        GaugeArc(startAngle: startAngle + sweep * from, endAngle: startAngle + sweep * max(from, to))
    }

    private func ticks(radius: CGFloat) -> some View {
        let count = 50
        return ZStack {
            ForEach(0...count, id: \.self) { i in
                let f = Double(i) / Double(count)
                let major = i % 5 == 0
                Capsule()
                    .fill(f >= limitFraction ? Theme.redline : (major ? Theme.textPrimary : Theme.textTertiary))
                    .frame(width: major ? 2.2 : 1, height: major ? 11 : 5)
                    .offset(y: -radius + (major ? 5.5 : 2.5))
                    .rotationEffect(.degrees(startAngle + sweep * f + 90))
            }
        }
    }

    private func labels(radius: CGFloat, fontSize: CGFloat) -> some View {
        ZStack {
            ForEach(0...5, id: \.self) { i in
                let f = Double(i) / 5
                let angle = Angle.degrees(startAngle + sweep * f).radians
                Text("\(Int((scaleMax * f).rounded()))")
                    .font(LType.numeric(fontSize, weight: .medium))
                    .foregroundStyle(f >= limitFraction ? Theme.redline : Theme.textSecondary)
                    .offset(x: radius * cos(angle), y: radius * sin(angle))
            }
        }
    }

    private func needle(length: CGFloat, width: CGFloat) -> some View {
        let f = min(1, needleValue / scaleMax)
        return ZStack {
            Capsule()
                .fill(LinearGradient(colors: [Theme.redline, Color(hex: 0xFF6B4A)], startPoint: .bottom, endPoint: .top))
                .frame(width: width, height: length)
                .offset(y: -length / 2)
                .shadow(color: Theme.redline.opacity(0.6), radius: 6)
                .rotationEffect(.degrees(startAngle + sweep * f + 90))
            Circle()
                .fill(Theme.surfaceRaised)
                .overlay(Circle().strokeBorder(Theme.titaniumEdge, lineWidth: 1.5))
                .frame(width: width * 6, height: width * 6)
            Circle().fill(Theme.textPrimary).frame(width: width * 1.6, height: width * 1.6)
        }
    }

    @ViewBuilder
    private func readout(side: CGFloat) -> some View {
        VStack(spacing: 2) {
            if locked {
                Image(systemName: "lock.fill")
                    .font(.system(size: side * 0.08, weight: .bold))
                    .foregroundStyle(Theme.redline)
                Text("LOCKED").font(LType.display(side * 0.075)).foregroundStyle(Theme.textPrimary)
            } else if over {
                Text("+\(Int((usedMinutes - limitMinutes).rounded()))")
                    .font(LType.numeric(side * 0.16, weight: .bold))
                    .foregroundStyle(Theme.redline)
                Text("Over limit").eyebrow(Theme.redline)
            } else {
                Text("\(Int(max(0, limitMinutes - usedMinutes).rounded()))")
                    .font(LType.numeric(side * 0.18, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .contentTransition(.numericText())
                Text("Min left").eyebrow()
            }
            Text("\(Int(usedMinutes.rounded())) / \(Int(limitMinutes)) min · \(caption)")
                .font(.system(size: max(10, side * 0.034)))
                .foregroundStyle(Theme.textTertiary)
                .padding(.top, 6)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    private func ignite() {
        guard !didIgnite else { needleValue = usedMinutes; return }
        didIgnite = true
        needleValue = 0
        withAnimation(.easeInOut(duration: 0.65)) { needleValue = scaleMax }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            withAnimation(Motion.needle) { needleValue = usedMinutes }
        }
    }

    private var accessibilitySummary: String {
        if locked { return "Locked. Daily limit of \(Int(limitMinutes)) minutes reached." }
        let used = Int(usedMinutes.rounded())
        return "\(used) of \(Int(limitMinutes)) minutes of social media used today."
    }
}

struct GaugeArc: Shape {
    var startAngle: Double
    var endAngle: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(startAngle, endAngle) }
        set { startAngle = newValue.first; endAngle = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2,
                 startAngle: .degrees(startAngle), endAngle: .degrees(endAngle), clockwise: false)
        return p
    }
}
