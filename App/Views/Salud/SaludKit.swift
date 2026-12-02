import SwiftUI
import PulseStore
import PulseAnalytics
import PulseIntelligence

// Small building blocks shared by the Salud + Análisis screens (studio APP/D-salud). Generic DS pieces live in
// `App/Design/DS`; these know about the Análisis types.

/// A track with a grey «tu normal» band and a dot (positions 0…1).
struct SaludBandTrack: View {
    var band: ClosedRange<Double>?
    var dot: Double?
    var dotColor: Color = DS.t1
    var bandColor: Color = DS.fill2
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let c = { (v: Double) in CGFloat(min(max(v, 0), 1)) * w }
            ZStack(alignment: .leading) {
                Capsule().fill(DS.fill).frame(height: height)
                if let band {
                    Capsule().fill(bandColor)
                        .frame(width: max(6, c(band.upperBound) - c(band.lowerBound)), height: height)
                        .offset(x: c(band.lowerBound))
                }
                if let dot {
                    Circle().fill(dotColor).overlay(Circle().stroke(DS.card, lineWidth: 2))
                        .frame(width: 11, height: 11).offset(x: c(dot) - 5.5)
                }
            }
            .frame(height: g.size.height)
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }
}

/// One signal of a night against your normal (−3…+3 σ): «VFC   62 ms   normal 58» and its band.
struct SaludSignalRow: View {
    let signal: Deviation.Contributor

    var body: some View {
        let off = !signal.band.contains(signal.z)
        let color = !off ? DS.t1 : (signal.adverse ? DSLevel.justa.ink : DSLevel.buena.ink)
        let pos = { (z: Double) in (min(max(z, -3), 3) + 3) / 6 }
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(signal.label).dsFont(15).foregroundStyle(DS.t1)
                Spacer(minLength: 6)
                Text(SignalBar.format(signal.key, signal.value)).dsFont(15, .semibold).foregroundStyle(color)
                Text("normal \(Self.short(signal.key, signal.usual))").dsFont(12.5).foregroundStyle(DS.t3)
                    .frame(minWidth: 70, alignment: .trailing)
            }
            SaludBandTrack(band: pos(signal.band.lowerBound)...pos(signal.band.upperBound), dot: pos(signal.z), dotColor: color)
        }
        .accessibilityElement(children: .combine)
    }

    /// The usual value without its unit ("58", "14,6", "0,0").
    static func short(_ key: String, _ v: Double) -> String {
        switch key {
        case "hrv", "rhr": return "\(Int(v.rounded()))"
        case "resp": return Fmt.dec(v)
        default: return Fmt.dec(v)
        }
    }
}

enum SaludConfidence {
    static func color(_ m: MetricResult) -> Color {
        guard !m.isLocked else { return DS.t3 }
        switch m.confidence {
        case .high: return DSLevel.buena.ink
        case .medium: return DSLevel.justa.ink
        case .low: return DSLevel.baja.ink
        }
    }

    /// «● Confianza alta · Estimación · n = 28».
    static func line(_ m: MetricResult) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color(m)).frame(width: 6, height: 6)
            Text("Confianza \(m.confidence.label)").dsFont(13, .semibold).foregroundStyle(color(m))
            Text(([MetricGuide.of(m.id)?.kind.label].compactMap { $0 } + ["n = \(m.sampleSize)"]).map { "· " + $0 }.joined(separator: " "))
                .dsFont(13).foregroundStyle(DS.t3)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
    }
}

/// An Análisis metric as a card (title, value, sentence, confidence); opens its detail.
struct SaludMetricCard: View {
    let metric: MetricResult

    var body: some View {
        NavigationLink(value: Route.metric(.intel(metric.id))) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(metric.name).dsFont(16, .semibold).foregroundStyle(DS.t1)
                    Spacer()
                    DSChevron()
                }
                if metric.isAvailable, let v = metric.value {
                    HoyValue(value: MetricFormat.value(v), unit: metric.unit.count <= 12 ? metric.unit : "", size: 26)
                }
                Text(metric.summary).dsFont(14).foregroundStyle(DS.t2).fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                SaludConfidence.line(metric)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .dsCard(padding: 16)
        }
        .buttonStyle(.plain)
    }
}

/// «Por desbloquear  se activan solos» with a progress bar per metric.
struct SaludLockedCard: View {
    let metrics: [MetricResult]
    var title = "Por desbloquear"
    var note = "se activan solos"

    var body: some View {
        if !metrics.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(title).dsFont(15, .semibold).foregroundStyle(DS.t2)
                    Spacer()
                    Text(note).dsFont(13).foregroundStyle(DS.t3)
                }
                .padding(.bottom, 6)
                ForEach(Array(metrics.enumerated()), id: \.element.id) { i, m in
                    if i > 0 { DSDivider(inset: 26) }
                    HStack(spacing: 12) {
                        Image(systemName: "lock.fill").font(.system(size: 11)).foregroundStyle(DS.t3).frame(width: 14)
                        Text(m.name).dsFont(15).foregroundStyle(DS.t1).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 8)
                        if let u = m.unlock {
                            SaludProgress(value: Double(u.have) / Double(max(u.need, 1))).frame(width: 64)
                            Text("\(u.have)/\(u.need)").dsFont(14, .semibold).foregroundStyle(DS.t2).frame(minWidth: 42, alignment: .trailing)
                        }
                    }
                    .frame(minHeight: 40)
                }
            }
            .dsCard(padding: 16)
        }
    }
}

struct SaludProgress: View {
    let value: Double
    var color: Color = DS.t2

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(DS.fill)
                Capsule().fill(color).frame(width: max(4, g.size.width * CGFloat(min(max(value, 0), 1))))
            }
        }
        .frame(height: 4)
    }
}

/// «Herramientas» / «Más» rows: icon, title, subtitle, optional value, chevron.
struct SaludLinkRow: View {
    let icon: String
    var iconColor: Color = DS.t2
    let title: String
    var subtitle: String?
    var value: String?

    var body: some View {
        DSRow(icon: icon, iconColor: iconColor, label: title, subtitle: subtitle, value: value, chevron: true)
    }
}

/// A small dot + word in a level colour («● Noche normal para ti»).
struct SaludDotWord: View {
    let text: String
    let color: Color
    var size: CGFloat = 15

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).dsFont(size, .semibold).foregroundStyle(color)
        }
    }
}

/// Legend item of a chart: a swatch or dashed line and a word.
struct SaludLegend: View {
    enum Mark { case dash, dot(Color), box(Color) }
    let mark: Mark
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            switch mark {
            case .dash: Text("---").tracking(-1)
            case .dot(let c): Circle().fill(c).frame(width: 7, height: 7)
            case .box(let c): RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 14, height: 9)
            }
            Text(text)
        }
        .dsFont(13).foregroundStyle(DS.t2)
    }
}

/// Small footnote under a screen.
struct SaludFootnote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).dsFont(13).foregroundStyle(DS.t3).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, DS.titleInset - DS.gutter).padding(.top, 4)
    }
}

/// «Cómo se calcula» folded, as a DS card.
struct SaludHowCard: View {
    let text: String
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.easeInOut(duration: 0.2)) { open.toggle() } } label: {
                HStack {
                    Text("Cómo se calcula").dsFont(16, .medium).foregroundStyle(DS.t1)
                    Spacer()
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 13, weight: .bold)).foregroundStyle(DS.t3)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                Text(text).dsFont(14).foregroundStyle(DS.t2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .dsCard(padding: 16)
    }
}

enum SaludFmt {
    /// "+6", "−4".
    static func points(_ v: Double) -> String { (v >= 0 ? "+" : "−") + "\(Int(abs(v).rounded()))" }
    /// "+11 %", "−14 %".
    static func pct(_ v: Double) -> String { (v >= 0 ? "+" : "−") + "\(Int(abs(v).rounded())) %" }
    /// "−0,4", "+0,2" (years); "–" for zero.
    static func years(_ v: Double) -> String {
        abs(v) < 0.05 ? "0,0" : (v > 0 ? "+" : "−") + Fmt.dec(abs(v))
    }
}
