import SwiftUI
import PulseStore
import PulseAnalytics

// MARK: - Header

/// Date on the left, the day pill in the middle (‹ Hoy ›, tap for the calendar) and the band's battery on the right.
struct HoyHeader: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let isToday = model.selectedDay >= model.currentDayKey
        ZStack {
            HStack {
                Text(HoyFmt.shortDate(model.selectedDay))
                    .hoyFont(15, .semibold, relativeTo: .subheadline).foregroundStyle(Hoy.t2)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer()
                RouteLink(.metric(.bateria)) {
                    HStack(spacing: 5) {
                        Image(systemName: "applewatch").font(.system(size: 14, weight: .semibold))
                        if let b = model.battery {
                            Text("\(Int(b)) %").hoyFont(15, .semibold, relativeTo: .subheadline)
                        }
                    }
                    .foregroundStyle(model.battery.map { $0 < 20 } == true ? HoyLevel.baja.ink : Hoy.t2)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(model.battery.map { "Pulsera, batería \(Int($0)) %" } ?? "Pulsera")
            }
            HStack(spacing: 0) {
                Button { model.shiftSelectedDay(-1) } label: {
                    Image(systemName: "chevron.left").font(.system(size: 15, weight: .semibold))
                        .frame(width: 40, height: 38).contentShape(Rectangle())
                }
                .accessibilityLabel("Día anterior")
                Button {
                    withAnimation(.easeInOut(duration: 0.28)) { model.showDayPicker.toggle() }
                } label: {
                    Text(pillTitle).hoyFont(17, .semibold, relativeTo: .headline)
                        .fixedSize()
                        .frame(minWidth: 56, minHeight: 38)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Elegir día, \(Fmt.dayTitle(model.selectedDay))")
                .accessibilityHint("Abre el calendario")
                Button { model.shiftSelectedDay(1) } label: {
                    Image(systemName: "chevron.right").font(.system(size: 15, weight: .semibold))
                        .frame(width: 40, height: 38).contentShape(Rectangle())
                }
                .accessibilityLabel("Día siguiente")
                .disabled(isToday)
                .foregroundStyle(isToday ? Hoy.t3 : Hoy.t1)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Hoy.t1)
            .background(Hoy.card, in: Capsule())
        }
        .padding(.top, 4)
    }

    private var pillTitle: String {
        let k = model.selectedDay
        if k >= model.currentDayKey { return "Hoy" }
        if k == DayKey.shift(model.currentDayKey, days: -1) { return "Ayer" }
        guard let a = DayKey.date(k), let b = DayKey.date(model.currentDayKey) else { return k }
        let n = Calendar.current.dateComponents([.day], from: a, to: b).day ?? 0
        return "Hace \(n) días"
    }
}

// MARK: - Scores

/// Colours of the three scores on Hoy, flat and saturated: sleep blue, effort orange, and recharge by how it is
/// (red low, yellow middling, green good). Two equal stops so the arc reads as one colour.
enum HoyArcColors {
    static let blue = Color(hex: 0x3A6CDB)
    static let orange = Color(hex: 0xE5701F)
    static let red = Color(hex: 0xD93B2E)
    static let yellow = Color(hex: 0xE2A81E)
    static let green = Color(hex: 0x3DA94F)
    static let sueno = [blue, blue]
    static let esfuerzo = [orange, orange]
    static let rojo = [red, red]
    static let amarillo = [yellow, yellow]
    static let verde = [green, green]

    static func recarga(_ score: Double) -> [Color] {
        switch HoyLevel(score: score) {
        case .baja: return rojo
        case .justa: return amarillo
        case .buena, .excelente: return verde
        }
    }
}

/// Open arc (270°, gap at the bottom) with the value in the middle; an optional notch marks a target. With a
/// `gradient`, the arc goes from its first colour to its last, fills with a spring when it appears or the value
/// changes, and its tip glows and breathes slowly (all still with Reduce Motion).
struct ScoreArc: View {
    let progress: Double
    let color: Color
    let value: String
    var notch: Double?
    var size: CGFloat = 76
    var line: CGFloat = 7
    var gradient: [Color]?
    /// Fill-in spring and breathing tip (off for the small copies in the pinned row).
    var animated = true
    /// A soft glow of the arc's colour behind the number (the big arcs on Hoy's background).
    var halo = false
    /// The bright breathing dot at the tip of the arc.
    var tip = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double = 0
    @State private var breathe = false

    private static let sweep = 0.75

    private var target: Double { min(max(progress, 0.004), 1) }

    var body: some View {
        let p = gradient == nil ? target : shown
        ZStack {
            Circle().trim(from: 0, to: Self.sweep)
                .stroke(Hoy.fill, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(135))
            if let g = gradient, g.count >= 2, progress > 0.01, value != "–" {
                Circle().trim(from: 0, to: Self.sweep * p)
                    .stroke(AngularGradient(colors: g, center: .center, startAngle: .degrees(0),
                                            endAngle: .degrees(360 * Self.sweep * max(p, 0.02))),
                            style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(135))
                // The start cap in the first colour (the gradient wraps its last colour there).
                Circle().fill(g[0]).frame(width: line, height: line)
                    .offset(x: size / 2).rotationEffect(.degrees(135))
                if tip {
                Circle().fill(g[g.count - 1])
                    .frame(width: line + 3, height: line + 3)
                    // A fixed glow; only scale and opacity breathe (an animated shadow radius re-blurs every frame).
                    .shadow(color: g[g.count - 1].opacity(0.85), radius: 5)
                    .opacity(breathe ? 1 : 0.85)
                    .scaleEffect(breathe ? 1.12 : 0.94)
                    .offset(x: size / 2)
                    .rotationEffect(.degrees(135 + 270 * p))
                }
            } else if gradient == nil {
                Circle().trim(from: 0, to: Self.sweep * p)
                    .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .animation(.easeOut(duration: 0.6), value: progress)
            }
            if let notch, size >= 50 {
                // A short tick across the outer edge of the arc (not on the small arcs of the pinned row).
                let angle = Angle.degrees(135 + 270 * min(max(notch, 0), 1))
                Capsule().fill(Hoy.t1)
                    .frame(width: line + 7, height: 2.2)
                    .offset(x: size / 2 + 2)
                    .rotationEffect(angle)
            }
            Text(value).hoyFont(size * 0.40, .semibold, relativeTo: .title1, maxScale: 1.2)
                .foregroundStyle(Hoy.t1)
                .lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, line + 4)
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : .snappy(duration: 0.5), value: value)
        }
        .frame(width: size, height: size)
        // The glow sits behind without taking part in the layout (inside the ZStack it made the arc grow).
        .background {
            if halo, let c = gradient?.last {
                Circle().fill(RadialGradient(colors: [c.opacity(0.17), c.opacity(0)], center: .center,
                                             startRadius: 0, endRadius: size * 0.72))
                    .frame(width: size * 1.45, height: size * 1.45)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityHidden(true)
        .onAppear {
            guard gradient != nil else { return }
            if reduceMotion || !animated { shown = target; return }
            withAnimation(.spring(response: 1.1, dampingFraction: 0.82)) { shown = target }
            withAnimation(.easeInOut(duration: 1.9).repeatForever(autoreverses: true).delay(1.1)) { breathe = true }
        }
        .onChange(of: progress) { _, _ in
            guard gradient != nil else { return }
            if reduceMotion || !animated { shown = target } else { withAnimation(.spring(response: 0.8, dampingFraction: 0.8)) { shown = target } }
        }
    }
}

/// Level word (or target) under a score, with its dot.
private struct ScoreLevel {
    let text: String
    let color: Color
    var dot: Color?

    init(_ text: String, _ color: Color, dot: Color? = nil) {
        self.text = text
        self.color = color
        self.dot = dot
    }

    init(_ l: HoyLevel) { self.init(l.word, Hoy.t1, dot: l.mark) }
}

/// One column of the scores card: arc, name, level (or target) and yesterday's value.
private struct ScoreColumn: View {
    let title: String
    let arc: ScoreArc
    let level: ScoreLevel?
    let yesterday: String?
    var index = 0
    /// While Hoy is scrolled, a copy of the arc flies to the pinned row; this one steps aside.
    var arcHidden = false

    var body: some View {
        VStack(spacing: 2) {
            arc
                .opacity(arcHidden ? 0 : 1)
                .background(GeometryReader { g in
                    Color.clear.preference(key: HoyArcFrames.self, value: [index: HoyArcFrames.clamped(g.frame(in: .named(HoyArcFrames.space)))])
                })
                .padding(.bottom, 10)
            Text(title.uppercased()).hoyFont(13, .semibold, relativeTo: .caption1).tracking(1.2).foregroundStyle(Hoy.t2)
                .padding(.bottom, 2)
            if let level {
                HStack(spacing: 5) {
                    if let dot = level.dot { HoyDot(color: dot) }
                    Text(level.text).hoyFont(16, .semibold, relativeTo: .subheadline).foregroundStyle(level.color)
                        .lineLimit(1).minimumScaleFactor(0.75)
                }
            }
            if let yesterday {
                Text("ayer \(yesterday)").hoyFont(15, relativeTo: .subheadline).foregroundStyle(Hoy.t3)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Sueño, Recarga and Esfuerzo straight on the background, and under them the health monitor tray and the stress
/// gauge, also without a card.
struct HoyScoresCard: View {
    @EnvironmentObject var model: AppModel
    let day: DaySummary?
    /// 0 at rest; above 0 the arcs are drawn by `HoyPinnedScores` on their way to the top.
    var collapse: CGFloat = 0

    static let arcSize: CGFloat = 94
    static let arcLine: CGFloat = 9

    var body: some View {
        let prev = day.flatMap { model.day(DayKey.shift($0.day, days: -1)) }
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 4) {
                RouteLink(.sueno(.noche(day: nil))) { sueno(prev) }
                RouteLink(.metric(.recarga)) { recarga(prev) }
                RouteLink(.metric(.esfuerzo)) { esfuerzo(prev) }
            }
            .buttonStyle(.plain)
            .padding(.top, 22)
            HStack(alignment: .bottom, spacing: 0) {
                RouteLink(.hoy(.monitor)) { HoyMonitorTray(day: day) }
                    .frame(maxWidth: .infinity)
                RouteLink(.metric(.estres)) { HoyStressGauge(level: day?.stressPoints.last?.v) }
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .padding(.top, 26)
            .padding(.bottom, 6)
        }
    }

    private func recarga(_ prev: DaySummary?) -> some View {
        let r = day?.recovery
        let lv = r.map(HoyLevel.init(score:))
        let c = HoyArcColors.recarga(r ?? 0)[1]
        return ScoreColumn(title: "Recarga", arc: Self.recargaArc(day, size: Self.arcSize, line: Self.arcLine, big: true),
                           level: lv.map { ScoreLevel($0.word, c) } ?? (day?.calibrating == true ? ScoreLevel("Calibrando", Hoy.t3) : nil),
                           yesterday: prev?.recovery.map { "\(Int($0.rounded()))" }, index: 1, arcHidden: collapse > 0)
    }

    private func sueno(_ prev: DaySummary?) -> some View {
        let slept = day?.sleepMinutes.map(DSFmt.duration)
        return ScoreColumn(title: "Sueño", arc: Self.suenoArc(day, size: Self.arcSize, line: Self.arcLine, big: true),
                           level: slept.map { ScoreLevel($0, HoyArcColors.blue) },
                           yesterday: prev?.sleepPerformance.map { "\(Int(($0 * 100).rounded()))" }, index: 0, arcHidden: collapse > 0)
    }

    private func esfuerzo(_ prev: DaySummary?) -> some View {
        let target = Self.strainTarget(day, model: model)
        let text = target.map { "Objetivo \(Int($0.lowerBound))–\(Int($0.upperBound))" }
        return ScoreColumn(title: "Esfuerzo", arc: Self.esfuerzoArc(day, target: target, size: Self.arcSize, line: Self.arcLine, big: true),
                           level: text.map { ScoreLevel($0, HoyArcColors.orange) },
                           yesterday: prev?.strain.map { Fmt.dec($0) }, index: 2, arcHidden: collapse > 0)
    }

    // MARK: Arcs (shared with the pinned row)

    static func recargaArc(_ day: DaySummary?, size: CGFloat = 76, line: CGFloat = 7, big: Bool = false) -> ScoreArc {
        let r = day?.recovery
        return ScoreArc(progress: (r ?? 0) / 100, color: Hoy.recarga,
                        value: r.map { "\(Int($0.rounded()))" } ?? (day?.calibrating == true ? "…" : "–"),
                        size: size, line: line, gradient: HoyArcColors.recarga(r ?? 0), halo: big, tip: false)
    }

    static func suenoArc(_ day: DaySummary?, size: CGFloat = 76, line: CGFloat = 7, big: Bool = false) -> ScoreArc {
        let s = day?.sleepPerformance.map { $0 * 100 }
        return ScoreArc(progress: (s ?? 0) / 100, color: Hoy.sueno, value: s.map { "\(Int($0.rounded()))" } ?? "–",
                        size: size, line: line, gradient: HoyArcColors.sueno, halo: big, tip: false)
    }

    static func esfuerzoArc(_ day: DaySummary?, target: ClosedRange<Double>?, size: CGFloat = 76, line: CGFloat = 7, big: Bool = false) -> ScoreArc {
        ScoreArc(progress: (day?.strain ?? 0) / 21, color: Hoy.act, value: Fmt.dec(day?.strain),
                 notch: target.map { $0.lowerBound / 21 }, size: size, line: line, gradient: HoyArcColors.esfuerzo,
                 halo: big, tip: false)
    }

    /// The day's target from the coach (a range on the 0–21 scale), only once there is a recovery to base it on.
    static func strainTarget(_ day: DaySummary?, model: AppModel) -> ClosedRange<Double>? {
        day.flatMap { d in d.recovery == nil ? nil : model.coachAdvice(for: d).strainTarget }
    }
}

/// Where each of the card's three arcs is on screen (in the Hoy scroll view's space), so the pinned row can start
/// its copies exactly there.
struct HoyArcFrames: PreferenceKey {
    static let space = "hoyScroll"
    static var defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }

    /// Rounded, and with the height clamped to just outside the pinning transition: away from it the value stops
    /// changing, so scrolling the rest of Hoy sends no updates at all.
    static func clamped(_ f: CGRect) -> CGRect {
        let top = HoyPinnedScores.rowHeight + 6
        let y = min(max(f.minY, top - HoyPinnedScores.distance - 1), top + 1)
        return CGRect(x: f.minX.rounded(), y: y.rounded(), width: f.width.rounded(), height: f.height.rounded())
    }
}

/// The three scores pinned at the top of Hoy. As the card scrolls up past the top, each arc leaves it, shrinks and
/// rises with the scroll into a small arc with its name beside it; scrolling back reverses it, following the finger.
struct HoyPinnedScores: View {
    @EnvironmentObject var model: AppModel
    let day: DaySummary?
    /// The card's arcs, where they are right now.
    let frames: [Int: CGRect]
    let width: CGFloat

    static let rowHeight: CGFloat = 50
    static let smallSize: CGFloat = 30
    /// Scroll it takes to go from the card to the pinned row.
    static let distance: CGFloat = 90

    /// 0 while the arcs still sit in the card below the pinned row, 1 once they have reached it.
    static func progress(_ frames: [Int: CGRect]) -> CGFloat {
        guard let top = frames.values.map(\.minY).min() else { return 0 }
        return min(max((rowHeight + 6 - top) / distance, 0), 1)
    }

    var body: some View {
        let p = Self.progress(frames)
        let target = HoyScoresCard.strainTarget(day, model: model)
        let line = 7 + (3.5 - 7) * p
        ZStack(alignment: .topLeading) {
            Rectangle().fill(Hoy.bg)
                .frame(width: width, height: Self.rowHeight)
                .overlay(alignment: .bottom) { Rectangle().fill(Hoy.sep).frame(height: 1) }
                .background(alignment: .bottom) { Hoy.bg.frame(height: 200).offset(y: -Self.rowHeight) }
                .opacity(Double(p))
            ForEach(0..<3, id: \.self) { i in
                item(i, p: p, line: line, target: target)
            }
        }
        .frame(width: width, height: Self.rowHeight, alignment: .topLeading)
        .opacity(p > 0 ? 1 : 0)
        .allowsHitTesting(p > 0.9)
        .accessibilityHidden(p < 0.9)
    }

    private func item(_ i: Int, p: CGFloat, line: CGFloat, target: ClosedRange<Double>?) -> some View {
        let big = frames[i] ?? CGRect(x: width * (CGFloat(i) + 0.5) / 3 - 47, y: -200, width: 94, height: 94)
        let small = Self.smallSize
        let size = big.width + (small - big.width) * p
        let label = Self.labelWidth[i] * p
        let slot = width / 3
        // Small: arc then name, the pair centred in its third.
        let smallArcX = slot * CGFloat(i) + (slot - (small + 6 + Self.labelWidth[i])) / 2 + small / 2
        let arcX = big.midX + (smallArcX - big.midX) * p
        let arcY = big.midY + (Self.rowHeight / 2 - big.midY) * p
        var arc: ScoreArc = i == 0 ? HoyScoresCard.suenoArc(day, size: size, line: line)
            : (i == 1 ? HoyScoresCard.recargaArc(day, size: size, line: line)
               : HoyScoresCard.esfuerzoArc(day, target: target, size: size, line: line))
        arc.animated = false
        return RouteLink(Self.route(i)) {
            HStack(spacing: 6 * p) {
                arc
                Text(Self.titles[i]).hoyFont(14, .semibold, maxScale: 1.0).foregroundStyle(Hoy.t1)
                    .fixedSize()
                    .frame(width: label, alignment: .leading)
                    .clipped()
                    .opacity(Double(max(0, p * 2 - 1)))
            }
        }
        .buttonStyle(.plain)
        .fixedSize()
        // The pair's centre: the arc's centre moved right by half of what the name adds.
        .position(x: arcX + (6 * p + label) / 2, y: arcY)
    }

    private static let titles = ["Sueño", "Recarga", "Esfuerzo"]
    private static let labelWidth: [CGFloat] = [46, 60, 66]

    private static func route(_ i: Int) -> Route {
        i == 0 ? .sueno(.noche(day: nil)) : (i == 1 ? .metric(.recarga) : .metric(.esfuerzo))
    }
}

// MARK: - Glance row (monitor tray + stress gauge)

/// Five small pills, one per vital of last night, with its icon underneath in the same colour: green in your range,
/// yellow a little out, red well out, grey while calibrating. No numbers: the colour is the whole message.
struct HoyMonitorTray: View {
    @EnvironmentObject var model: AppModel
    let day: DaySummary?

    var body: some View {
        let all = model.vitalReadings()
        let readings = HoyMonitor.order.map { id in all.first { $0.id == id } }
        VStack(spacing: 9) {
            HStack(spacing: 6) {
                ForEach(Array(HoyMonitor.order.enumerated()), id: \.offset) { i, id in
                    let c = Self.color(readings[i])
                    VStack(spacing: 6) {
                        Capsule().fill(c).frame(width: 25, height: 8)
                        Image(systemName: HoyMonitor.icons[id] ?? "circle")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(readings[i] == nil || readings[i]?.level == VitalReading.Level.none ? Hoy.t3 : c)
                            .frame(height: 14)
                    }
                }
            }
            Text("MONITOR DE SALUD").hoyFont(11, .semibold, relativeTo: .caption2).tracking(1.1).foregroundStyle(Hoy.t2)
        }
        .frame(minHeight: 64, alignment: .bottom)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Monitor de salud")
        .accessibilityValue(summary(readings.compactMap { $0 }))
        .accessibilityHint("Abre el monitor de salud")
    }

    static func color(_ r: VitalReading?) -> Color {
        switch r?.level {
        case .green: return HoyArcColors.green
        case .orange: return HoyArcColors.yellow
        case .red: return HoyArcColors.red
        default: return Hoy.fill2
        }
    }

    private func summary(_ readings: [VitalReading]) -> String {
        if readings.isEmpty { return "tras tu primera noche" }
        let off = readings.filter { $0.level == .orange || $0.level == .red }
        if off.isEmpty { return readings.allSatisfy { $0.level == .none } ? "calibrando" : "todo en rango" }
        return off.map(\.short).joined(separator: ", ") + " fuera de rango"
    }
}

/// A small speedometer for the current stress: three coloured thirds (calm blue, middling yellow, high red) with only
/// the one under the needle lit. No number and no word.
struct HoyStressGauge: View {
    /// Stress on its 0–3 scale; nil when there is none yet.
    let level: Double?
    var width: CGFloat = 76

    static let calm = Color(hex: 0x4E8BCB)

    private static func color(_ v: Double) -> Color {
        v < 1 ? calm : (v < 2 ? HoyArcColors.yellow : HoyArcColors.red)
    }

    var body: some View {
        let r = width * 0.40
        let line = width * 0.085
        let v = level.map { min(max($0, 0), 3) }
        VStack(spacing: 4) {
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    let lit = v.map { Int(min($0, 2.999)) == i } ?? false
                    Circle()
                        .trim(from: 0.5 + Double(i) / 6 + 0.007, to: 0.5 + Double(i + 1) / 6 - 0.007)
                        .stroke([Self.calm, HoyArcColors.yellow, HoyArcColors.red][i],
                                style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .frame(width: r * 2, height: r * 2)
                        .opacity(lit ? 1 : 0.3)
                }
                if let v {
                    Capsule().fill(Hoy.t1)
                        .frame(width: r - line * 1.1, height: width * 0.03)
                        .offset(x: (r - line * 1.1) / 2)
                        .rotationEffect(.degrees(180 + min(max(v, 0.08), 2.92) * 60))
                    Circle().fill(Self.color(v)).frame(width: width * 0.11, height: width * 0.11)
                        .overlay(Circle().stroke(Hoy.bg, lineWidth: width * 0.025))
                }
            }
            // Only the top half of the circle is drawn: keep the half below the hub out of the layout.
            .frame(width: r * 2, height: r * 2)
            .padding(.top, line / 2 + 1)
            .frame(width: width, height: r + line + 1 + width * 0.06, alignment: .top)
            .clipped()
            Text("ESTRÉS").hoyFont(11, .semibold, relativeTo: .caption2).tracking(1.1).foregroundStyle(Hoy.t2)
        }
        .frame(minHeight: 64, alignment: .bottom)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Estrés")
        .accessibilityValue(v.map { $0 < 1 ? "bajo" : ($0 < 2 ? "medio" : "alto") } ?? "sin datos")
        .accessibilityHint("Abre el estrés")
    }
}

// MARK: - Monitor de salud (folded)

/// Five equal segments, one per vital of last night (green in your range, amber/red out of it) and a sixth for the
/// current stress. Out of range, the value goes under its segment and one short line says why.
struct HoyMonitor: View {
    @EnvironmentObject var model: AppModel
    let day: DaySummary?
    var title = "Monitor de salud"
    var chevron = true
    var showStress = true

    static let order = ["hrv", "rhr", "resp", "spo2", "temp"]
    static let icons = ["hrv": "waveform.path.ecg", "rhr": "heart.fill", "resp": "lungs.fill", "spo2": "drop.fill",
                        "temp": "thermometer.medium"]

    var body: some View {
        let all = model.vitalReadings()
        let readings = Self.order.compactMap { id in all.first { $0.id == id } }
        let off = readings.filter { $0.level == .orange || $0.level == .red }
        let stress = day?.stressPoints.last?.v
        let st = status(readings, off: off)
        DSSegmentMonitor(title: title, status: st.0, statusColor: st.1, chevron: chevron,
                         segments: readings.map(segment),
                         extra: showStress ? stress.map(stressSegment) : nil,
                         note: off.max(by: { $0.level < $1.level }).map(reason))
            .accessibilityElement(children: .combine)
            .accessibilityHint("Abre el monitor de salud")
    }

    private func status(_ readings: [VitalReading], off: [VitalReading]) -> (String, Color) {
        if readings.isEmpty { return ("Tras tu primera noche", Hoy.t3) }
        if readings.allSatisfy({ $0.level == .none }) { return ("Calibrando", Hoy.t3) }
        if off.isEmpty { return ("Todo en rango", DSCalm.ok) }
        let worst = DSCalm.color(off.map(\.level).max() ?? .orange)
        if off.count == 1, let r = off.first {
            return ("\(r.short) \(high(r) ? "alta" : "baja")", worst)
        }
        return ("\(off.count) fuera de rango", worst)
    }

    private func high(_ r: VitalReading) -> Bool {
        guard let range = r.range else { return false }
        return r.raw > (range.lowerBound + range.upperBound) / 2
    }

    private func reason(_ r: VitalReading) -> String {
        let side = high(r) ? "por encima" : "por debajo"
        return r.personal ? "\(r.short) \(side) de tu normal de 30 noches." : "\(r.short) \(side) del rango saludable."
    }

    private func segment(_ r: VitalReading) -> DSMonitorSegment {
        let bad = r.level == .orange || r.level == .red
        return DSMonitorSegment(id: r.id, icon: Self.icons[r.id] ?? r.icon,
                                color: r.level == .none ? Hoy.fill2 : DSCalm.color(r.level),
                                iconColor: Hoy.t3,
                                value: bad ? (r.asDeviation ? "\(r.monitorValue)°" : "\(r.value)\(r.unit == "%" ? " %" : "")") : nil,
                                valueColor: DSCalm.color(r.level),
                                accessibilityLabel: r.short,
                                accessibilityValue: r.level == .none ? "calibrando" : r.chip)
    }

    private func stressSegment(_ v: Double) -> DSMonitorSegment {
        let high = v >= 2
        return DSMonitorSegment(id: "stress", icon: "wind", color: high ? (v >= 2.5 ? DSCalm.bad : DSCalm.warn) : DSCalm.ok, value: Fmt.dec(v),
                                valueColor: high ? DSCalm.off : Hoy.t2,
                                accessibilityLabel: "Estrés", accessibilityValue: Fmt.dec(v))
    }
}

// MARK: - Ahora

/// «Ahora»: your pulse now (live, or the last minutes downloaded), a small curve of the last minutes and what you are
/// doing, when the app knows it.
struct HoyAhora: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var liveFeed = AppModel.shared.live
    /// The last minutes of downloaded pulse (loaded by Hoy, see `AppModel.recentPulse`).
    let recent: [(ts: Int, hr: Int)]

    var body: some View {
        let live = isLive
        let points: [(Double, Double)] = live ? livePoints : recent.map { (Double($0.ts), Double($0.hr)) }
        let hr: Int? = live ? model.liveHR : recent.last?.hr
        let synced = model.lastSync.map { Int($0.timeIntervalSince1970) } ?? model.lastSampleTs
        VStack(spacing: 0) {
            if let hr {
                VStack(spacing: 10) {
                    HoySectionTitle(title: "Ahora") {
                        if let synced { Text("sync \(Fmt.time(synced))").hoyFont(15).foregroundStyle(Hoy.t3) }
                    }
                    DSNowCard(hr: hr, live: live, points: points.map { $0.1 }, state: state?.title,
                              since: state.map { Fmt.time($0.since) })
                }
            }
        }
    }

    private var isLive: Bool {
        guard model.liveHR != nil, let at = model.lastLiveAt else { return false }
        return Date().timeIntervalSince(at) < 15
    }

    private var livePoints: [(Double, Double)] {
        let from = Date().addingTimeInterval(-600)
        return model.livePoints.filter { $0.date >= from }.map { ($0.date.timeIntervalSince1970, Double($0.hr)) }
    }

    /// What you are doing now, only when the app knows it.
    private var state: (title: String, since: Int)? {
        if let w = model.liveWorkout { return (w.sport, Int(w.start.timeIntervalSince1970)) }
        if let off = model.offWristSince { return ("Sin pulsera", Int(off.timeIntervalSince1970)) }
        return nil
    }

}

extension AppModel {
    /// The last 15 minutes of downloaded pulse, as 30-second means (for «Ahora» when there is no live pulse).
    func recentPulse() -> [(ts: Int, hr: Int)] {
        let now = Date()
        var buckets: [Int: (Int, Int)] = [:]
        for s in samples(from: now.addingTimeInterval(-15 * 60), to: now) {
            guard let hr = s.hr, hr > 25, !s.off else { continue }
            let b = s.ts / 30
            let v = buckets[b] ?? (0, 0)
            buckets[b] = (v.0 + hr, v.1 + 1)
        }
        return buckets.keys.sorted().map { (ts: $0 * 30, hr: buckets[$0]!.0 / max(buckets[$0]!.1, 1)) }
    }
}

/// A one-line notice in Hoy's style (the alarm that is set, bedtime in the evening).
struct HoyNotice: View {
    let icon: String
    let title: String
    let subtitle: String
    var chevron = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 17)).foregroundStyle(Hoy.sueno).frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).hoyFont(17, .semibold).foregroundStyle(Hoy.t1)
                Text(subtitle).hoyFont(14).foregroundStyle(Hoy.t2).lineLimit(2)
            }
            Spacer(minLength: 0)
            if chevron {
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(Hoy.t3)
            }
        }
        .hoyCard(padding: 14)
        .accessibilityElement(children: .combine)
    }
}

/// The paired strap isn't connecting (or Bluetooth is off): says so at the top of Hoy with a retry (pull to refresh
/// does the same). The model raises `connectStuck` after 20 s of trying, so a normal reconnect doesn't flash it.
struct HoyConnectionNotice: View {
    @EnvironmentObject var model: AppModel

    static func shows(_ model: AppModel) -> Bool { !model.inDemoSession && (model.strapState == .bluetoothOff || model.connectStuck) }

    var body: some View {
        let off = model.strapState == .bluetoothOff
        HStack(spacing: 12) {
            Image(systemName: off ? "antenna.radiowaves.left.and.right.slash" : "sensor.tag.radiowaves.forward")
                .font(.system(size: 17)).foregroundStyle(Hoy.t2).frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(off ? "Bluetooth apagado" : "Pulsera sin conectar").hoyFont(17, .semibold).foregroundStyle(Hoy.t1)
                Text(off ? "Actívalo para que Pulse se conecte a tu pulsera." : "Acércala al iPhone y toca Reintentar, o desliza Hoy hacia abajo.")
                    .hoyFont(14).foregroundStyle(Hoy.t2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if !off {
                Button { model.retryConnection() } label: {
                    Text("Reintentar").hoyFont(15, .semibold).foregroundStyle(Hoy.t1)
                        .padding(.horizontal, 14).frame(height: 34)
                        .background(Hoy.fill, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .hoyCard(padding: 14)
        .accessibilityElement(children: .contain)
    }
}

/// A chosen block with no data yet: its name and what it waits for, in a quiet row.
struct HoyEmptyBlock: View {
    let block: HoyBlock

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(block.title).hoyFont(15, .semibold).foregroundStyle(Hoy.t2)
            Text(block.emptyHint).hoyFont(14).foregroundStyle(Hoy.t3).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .hoyCard(padding: 14)
        .accessibilityElement(children: .combine)
    }
}
