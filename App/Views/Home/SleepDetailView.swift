import SwiftUI
import Charts
import PulseStore
import PulseAnalytics

/// «Anoche» (studio B-sueno 02): bed and wake times, hours with the night's heart rate, selectable stages with their
/// minute strips, restorative sleep, stage confidence, the night's metrics and the daytime sleeps.
struct SleepDetailView: View {
    @EnvironmentObject var model: AppModel
    /// The night to show (day key); nil = the selected day.
    var day: String?
    /// Name of the parent for the back pill (nil = chevron only).
    var back: String?
    @State private var stage: SleepStage?
    @State private var nightHR: [NightMinute] = []
    @State private var scrub: Date?
    @State private var editing: SleepSession?
    @State private var adding = false

    private var summary: DaySummary? { day.flatMap { model.day($0) } ?? model.selected }

    var body: some View {
        let d = summary
        let detailed = d.flatMap { model.sleep(for: $0) }
        let s = detailed ?? d.flatMap { HistoryMerge.summarySleep($0) }
        DSScreen(title(d), subtitle: d.map { SFmt.nightRange($0.day) }, back: back) {
            if let detailed {
                Button { editing = detailed } label: {
                    Text("Editar").dsFont(16, .semibold).foregroundStyle(DS.t1)
                        .padding(.horizontal, 16).frame(height: 36)
                        .background(DS.card, in: Capsule())
                        .overlay(Capsule().strokeBorder(DS.hair, lineWidth: 0.5))
                }
                .buttonStyle(.plain)
            }
        } content: {
            if let d, let s {
                clocks(s)
                hoursCard(d, s, detailed: detailed != nil)
                metrics(d, s, detailed: detailed != nil)
                naps
                RouteLink(.metric(.eficiencia)) {
                    HStack {
                        Text("Qué es el bloque detectado").dsFont(16).foregroundStyle(DS.t1)
                        Spacer()
                        DSChevron()
                    }
                    .padding(.horizontal, 16).frame(minHeight: 52)
                    .dsCard(padding: 0)
                }
            } else {
                DSEmptyState(icon: "moon.zzz", title: "Sin sueño registrado",
                             message: "Duerme con la pulsera y sincroniza por la mañana. Si la detección falla, añádelo a mano.",
                             tint: DS.sueno, actionTitle: "Añadir sueño", action: { adding = true })
                naps
            }
        }
        .sheet(item: $editing) { SleepEditSheet(session: $0).environmentObject(model) }
        .sheet(isPresented: $adding) { SleepEditSheet(session: nil, forDay: summary?.day).environmentObject(model) }
    }

    private func title(_ d: DaySummary?) -> String {
        guard let d, d.day < model.currentDayKey else { return "Anoche" }
        return DSFmt.shortDate(d.day)
    }

    private func usual(_ m: TrendMetric, _ d: DaySummary) -> Double? {
        let from = DayKey.shift(d.day, days: -30)
        let v = model.days.filter { $0.day < d.day && $0.day >= from }.compactMap { m.value($0) }
        return v.count >= 3 ? v.reduce(0, +) / Double(v.count) : nil
    }

    // MARK: Bed and wake

    private func clocks(_ s: SleepSession) -> some View {
        HStack(spacing: 0) {
            clock("moon.fill", DS.sueno, "Te dormiste", s.start)
            Rectangle().fill(DS.sep).frame(width: 0.5, height: 50)
            clock("sun.max", DS.t2, "Te levantaste", s.end)
        }
        .padding(.vertical, 14)
        .dsCard(padding: 0)
    }

    private func clock(_ icon: String, _ color: Color, _ title: String, _ ts: Int) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 15)).foregroundStyle(color)
                Text(SFmt.clock(ts)).dsFont(28, .semibold).foregroundStyle(DS.t1)
            }
            Text(title).dsFont(14).foregroundStyle(DS.t2)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: Hours + stages

    /// Order of the stage rows (as the night is usually read).
    private static let stageOrder: [SleepStage] = [.awake, .light, .deep, .rem]

    private func minutes(_ st: SleepStage, _ s: SleepSession) -> Double {
        switch st {
        case .awake: return s.minutesAwake
        case .light: return s.minutesLight
        case .deep: return s.minutesDeep
        case .rem: return s.minutesREM
        }
    }

    /// Your typical share of each stage: mean ± 1 SD of the 30 nights before (needs 5 with stages).
    private func typicalShare(_ st: SleepStage, _ d: DaySummary) -> ClosedRange<Double>? {
        let from = DayKey.shift(d.day, days: -30)
        let shares: [Double] = model.days.filter { $0.day < d.day && $0.day >= from }.compactMap { x in
            guard let a = x.awakeMinutes, let l = x.lightMinutes, let dp = x.deepMinutes, let r = x.remMinutes else { return nil }
            let total = a + l + dp + r
            guard total > 60 else { return nil }
            let v: Double = st == .awake ? a : (st == .light ? l : (st == .deep ? dp : r))
            return v / total
        }
        guard shares.count >= 5 else { return nil }
        let mean = shares.reduce(0, +) / Double(shares.count)
        let sd = (shares.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(shares.count - 1)).squareRoot()
        return max(0, mean - sd)...min(1, mean + sd)
    }

    private func hoursCard(_ d: DaySummary, _ s: SleepSession, detailed: Bool) -> some View {
        let slept = d.sleepMinutes ?? s.asleepMinutes
        let u = usual(.sleepHours, d)
        let total = max(1, Self.stageOrder.reduce(0) { $0 + minutes($1, s) })
        return VStack(alignment: .leading, spacing: 12) {
            SuenoCardTitle(title: "Horas de sueño", note: u == nil ? nil : "vs. tus 30 días")
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if let t = scrub, detailed {
                    // Scrubbing: the stage under the finger, its time and the pulse there.
                    if let st = StageRuns.stage(s, at: t) {
                        Text(Theme.stageName(st)).dsFont(28, .bold, relativeTo: .title2).foregroundStyle(DS.stageInk(st))
                    }
                    Text(DSFmt.clock(t)).dsFont(15, .semibold).foregroundStyle(DS.t2)
                    Spacer(minLength: 0)
                    if let hr = NightHRChart.hr(at: t, minutes: nightHR, session: s) {
                        HoyValue(value: "\(Int(hr.rounded()))", unit: "lpm", size: 22)
                    }
                } else {
                    let p = DSFmt.durationParts(slept)
                    HoyValue(value: p.0, unit: p.1, size: 34)
                    if let u, abs(slept - u) >= 1 {
                        DSDelta(text: "\(DSFmt.duration(abs(slept - u))) \(slept > u ? "sobre" : "bajo") tu media", up: slept > u,
                                color: slept > u ? DSLevel.buena.ink : DSLevel.justa.ink)
                    }
                }
            }
            if detailed && (!nightHR.isEmpty || s.trend.contains(where: { $0.hr != nil })) {
                NightHRChart(session: s, minutes: nightHR, highlight: stage, selected: $scrub)
                    .frame(height: 190)
                    .padding(.bottom, 22)
            }
            DSDivider()
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2).strokeBorder(DS.t2, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                    .frame(width: 12, height: 16)
                Text("RANGO TÍPICO").dsFont(12, .semibold).tracking(1.2).foregroundStyle(DS.t2)
                Spacer()
                Text("DURACIÓN").dsFont(12, .semibold).tracking(1.2).foregroundStyle(DS.t2)
                Text(DSFmt.duration(total)).dsFont(17, .bold).foregroundStyle(DS.t1)
            }
            .opacity(stage == nil ? 1 : 0.55)
            ForEach(Self.stageOrder, id: \.self) { st in
                stageRow(st, minutes(st, s), total: total, s: s, detailed: detailed, typical: typicalShare(st, d))
            }
            DSDivider()
            RouteLink(.metric(.reparador)) {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(LinearGradient(colors: [DS.stDeep, DS.stREM], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 12, height: 12)
                    Text("Sueño reparador").dsFont(16).foregroundStyle(DS.t1)
                    Spacer()
                    Text(DSFmt.duration(s.restorativeMinutes)).dsFont(16, .semibold).foregroundStyle(DS.t1)
                    if let ur = usual(.restorativeHours, d), abs(s.restorativeMinutes - ur) >= 1 {
                        Image(systemName: s.restorativeMinutes > ur ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(s.restorativeMinutes > ur ? DSLevel.buena.ink : DSLevel.justa.ink)
                    }
                    DSChevron()
                }
                .frame(minHeight: 30)
                .contentShape(Rectangle())
            }
            if let c = s.stageConfidence {
                DSDivider()
                StageConfidenceRow(confidence: c)
            }
            if !detailed {
                DSDivider()
                Text(d.source == "strap" ? "Esta noche solo tiene el resumen: no hay detalle minuto a minuto para dibujar las fases."
                     : "Noche importada: se ven los totales de cada fase, pero no su detalle minuto a minuto.")
                    .dsFont(13).foregroundStyle(DS.t2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .dsCard(padding: 16)
        .onChange(of: scrub) { _, t in
            // With a stage chosen, the finger only walks that stage's minutes: it snaps to the nearest one.
            guard let t, let st = stage, let snapped = StageRuns.nearest(s, stage: st, to: t), snapped != t else { return }
            scrub = snapped
        }
        .task(id: s.start) { await loadNightHR(s) }
    }

    /// The night's pulse minute by minute (30 min either side, drawn dimmed), read off the main thread.
    private func loadNightHR(_ s: SleepSession) async {
        let db = model.workDB
        let from = s.start - 30 * 60, to = s.end + 30 * 60
        let pts: [NightMinute] = await Task.detached(priority: .userInitiated) {
            let samples = (try? db.samples(from: from, to: to)) ?? []
            var sum: [Int: (Double, Int)] = [:]
            for x in samples {
                guard let hr = x.hr, hr > 25, hr < 230 else { continue }
                let m = x.ts / 60
                let c = sum[m] ?? (0, 0)
                sum[m] = (c.0 + Double(hr), c.1 + 1)
            }
            return sum.keys.sorted().compactMap { m in
                guard let c = sum[m], c.1 >= 10 else { return nil }
                return NightMinute(date: Date(timeIntervalSince1970: TimeInterval(m * 60 + 30)), hr: c.0 / Double(c.1))
            }
        }.value
        nightHR = pts
    }

    private func stageRow(_ st: SleepStage, _ minutes: Double, total: Double, s: SleepSession, detailed: Bool,
                          typical: ClosedRange<Double>?) -> some View {
        let on = stage == st
        let share = minutes / total
        let color = DS.stageInk(st)
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { stage = on ? nil : st }
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle().fill(on ? DS.t1 : .clear).frame(width: 24, height: 24)
                            Circle().strokeBorder(on ? DS.t1 : DS.t2, lineWidth: 1.5).frame(width: 24, height: 24)
                            if on { Circle().fill(DS.bg).frame(width: 9, height: 9) }
                        }
                        Text(Theme.stageName(st).uppercased()).dsFont(14, .semibold).tracking(1.4).foregroundStyle(DS.t1)
                            .lineLimit(1).minimumScaleFactor(0.8)
                        Text("\(Int((share * 100).rounded())) %").dsFont(14, .semibold)
                            .foregroundStyle(on || stage == nil ? color : DS.t3)
                        Spacer()
                        Text(DSFmt.duration(minutes)).dsFont(17, .bold).foregroundStyle(DS.t1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                RouteLink(.metric(.fase(st))) { DSChevron().frame(width: 18, height: 30).contentShape(Rectangle()) }
                    .accessibilityLabel("Ver \(Theme.stageName(st))")
            }
            if stage == nil || !detailed {
                ShareRangeBar(share: share, typical: typical, color: color)
            } else {
                SuenoStageStrip(session: s, filled: { $0 == st }, color: on ? color : Color.white.opacity(0.42), height: 16)
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: Night metrics

    private func metrics(_ d: DaySummary, _ s: SleepSession, detailed: Bool) -> some View {
        VStack(alignment: .leading, spacing: DS.stack) {
            DSSectionHeader("Métricas de la noche")
            DSGroup {
                if let v = d.sleepPerformance {
                    metricRow("Calificación", "\(Int((v * 100).rounded()))", "", .calificacion)
                }
                if let v = TrendMetric.hoursVsNeed.value(d) { metricRow("Horas vs. lo necesario", "\(Int(v.rounded()))", "%", .necesidadSueno) }
                if let v = d.sleepConsistency { metricRow("Regularidad", "\(Int(v.rounded()))", "%", .regularidad) }
                if let v = d.sleepEfficiency ?? (s.inBedMinutes > 0 ? s.efficiency : nil) {
                    metricRow("Eficiencia", "\(Int((v * 100).rounded()))", "%", .eficiencia)
                }
                if detailed { metricRow("Latencia", "\(Int(s.latencyMinutes.rounded()))", "min", .latencia) }
                metricRow("Despertares", "\(d.disturbances ?? s.disturbances)", "", .eficiencia)
            }
        }
    }

    private func metricRow(_ label: String, _ value: String, _ unit: String, _ kind: MetricKind) -> some View {
        RouteLink(.metric(kind)) {
            HStack(spacing: 10) {
                Text(label).dsFont(16).foregroundStyle(DS.t1)
                Spacer()
                HoyValue(value: value, unit: unit, size: 17)
                DSChevron()
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .dsRowInset(16)
    }

    @ViewBuilder
    private var naps: some View {
        let list = model.daytimeSleeps(on: summary?.day ?? model.selectedDay)
        if !list.isEmpty {
            DSSectionHeader("Sueño durante el día")
            VStack(spacing: 12) {
                ForEach(list) { n in
                    if n.id != list.first?.id { DSDivider() }
                    RouteLink(.sueno(.siestas)) { SuenoNapRow(nap: n) }
                }
            }
            .dsCard(padding: 16)
        }
    }
}

// MARK: - Night pieces

/// One minute of the night's pulse.
struct NightMinute: Identifiable {
    let date: Date
    let hr: Double
    var id: Date { date }
}

/// The night's pulse minute by minute: grey, with the selected stage's minutes in its colour over a soft fill; with no
/// stage chosen, the whole night is filled. Dashed lines mark falling asleep and waking, and a finger scrubs it.
struct NightHRChart: View {
    let session: SleepSession
    let minutes: [NightMinute]
    let highlight: SleepStage?
    var selected: Binding<Date?> = .constant(nil)

    /// Neutral tone of the line and fill when no stage is chosen.
    static let neutral = Color(hex: 0x8FA9C9)

    /// Pulse at `t`: the minute series when there is one, else the session's 5-minute trend.
    static func hr(at t: Date, minutes: [NightMinute], session s: SleepSession) -> Double? {
        if !minutes.isEmpty {
            return minutes.min { abs($0.date.timeIntervalSince(t)) < abs($1.date.timeIntervalSince(t)) }?.hr
        }
        let ts = Int(t.timeIntervalSince1970)
        return s.trend.filter { $0.hr != nil }.min { abs($0.ts - ts) < abs($1.ts - ts) }?.hr ?? nil
    }

    private var points: [NightMinute] {
        if !minutes.isEmpty { return minutes }
        return session.trend.compactMap { p in p.hr.map { NightMinute(date: Date(timeIntervalSince1970: TimeInterval(p.ts)), hr: $0) } }
    }

    var body: some View {
        let pts = points
        let start = Date(timeIntervalSince1970: TimeInterval(session.start))
        let end = Date(timeIntervalSince1970: TimeInterval(session.end))
        let inNight = pts.filter { $0.date >= start && $0.date <= end }
        let vals = (inNight.isEmpty ? pts : inNight).map(\.hr)
        let lo = max(20, (((vals.min() ?? 50) - 10) / 10).rounded(.down) * 10)
        let hi = (((pts.map(\.hr).max() ?? 90) + 5) / 10).rounded(.up) * 10
        let runs = highlight.map { h in StageRuns.runs(session).filter { $0.stage == h } } ?? []
        let tint = highlight.map(DS.stageInk) ?? Self.neutral
        let domainStart = min(pts.first?.date ?? start, start)
        let domainEnd = max(pts.last?.date ?? end, end)
        Chart {
            // Fill: the whole night, or only the chosen stage's stretches.
            if highlight == nil {
                ForEach(inNight) { p in
                    AreaMark(x: .value("Hora", p.date), y: .value("FC", p.hr), series: .value("s", "fill"), stacking: .unstacked)
                        .foregroundStyle(LinearGradient(colors: [tint.opacity(0.30), tint.opacity(0.0)], startPoint: .top, endPoint: .bottom))
                }
            } else {
                ForEach(runs) { r in
                    ForEach(pts.filter { $0.date >= r.start && $0.date <= r.end }) { p in
                        AreaMark(x: .value("Hora", p.date), y: .value("FC", p.hr), series: .value("s", "f\(r.id)"), stacking: .unstacked)
                            .foregroundStyle(LinearGradient(colors: [tint.opacity(0.34), tint.opacity(0.0)], startPoint: .top, endPoint: .bottom))
                    }
                }
            }
            // The pulse.
            ForEach(pts) { p in
                let night = p.date >= start && p.date <= end
                LineMark(x: .value("Hora", p.date), y: .value("FC", p.hr), series: .value("s", "line"))
                    .foregroundStyle(highlight == nil && night ? tint : Color.white.opacity(night ? 0.38 : 0.22))
                    .lineStyle(StrokeStyle(lineWidth: 1.1, lineJoin: .round))
            }
            if highlight != nil {
                ForEach(runs) { r in
                    ForEach(pts.filter { $0.date >= r.start && $0.date <= r.end }) { p in
                        LineMark(x: .value("Hora", p.date), y: .value("FC", p.hr), series: .value("s", "l\(r.id)"))
                            .foregroundStyle(tint)
                            .lineStyle(StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                    }
                }
            }
            // Asleep → awake.
            ForEach([start, end], id: \.self) { t in
                RuleMark(x: .value("Hora", t))
                    .foregroundStyle(DS.t2.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                PointMark(x: .value("Hora", t), y: .value("FC", lo))
                    .symbolSize(28)
                    .foregroundStyle(DS.t1)
            }
            if let t = selected.wrappedValue, let hr = Self.hr(at: t, minutes: minutes, session: session) {
                let st = StageRuns.stage(session, at: t)
                RuleMark(x: .value("Hora", t))
                    .foregroundStyle(DS.t1.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("Hora", t), y: .value("FC", hr))
                    .symbol {
                        Circle().strokeBorder(st.map(DS.stageInk) ?? Self.neutral, lineWidth: 2.5)
                            .background(Circle().fill(DS.card)).frame(width: 13, height: 13)
                    }
            }
        }
        .chartXScale(domain: domainStart...domainEnd)
        .chartYScale(domain: lo...hi)
        .chartPlotStyle { $0.clipped() }
        .chartYAxis {
            AxisMarks(position: .leading, values: .stride(by: 20)) { v in
                AxisValueLabel { Text("\(v.as(Int.self) ?? 0)").dsFont(11, .semibold, maxScale: 1.0).foregroundStyle(DS.t2) }
            }
        }
        .chartXAxis(.hidden)
        .chartScrub(selected)
        .chartOverlay { proxy in
            GeometryReader { geo in
                if let frame = proxy.plotFrame {
                    let plot = geo[frame]
                    ForEach([start, end], id: \.self) { t in
                        if let x = proxy.position(forX: t) {
                            Text(DSFmt.clock(t)).dsFont(13, .bold, maxScale: 1.0).foregroundStyle(DS.t1)
                                .fixedSize()
                                .position(x: plot.minX + x, y: plot.maxY + 14)
                        }
                    }
                }
            }
            .allowsHitTesting(false)
        }
        .animation(.easeInOut(duration: 0.2), value: highlight)
        .accessibilityLabel("Pulso durante la noche")
    }
}

/// A stage's share of the night against your typical share (dashed box), on a hatched track.
struct ShareRangeBar: View {
    let share: Double
    let typical: ClosedRange<Double>?
    let color: Color

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                Hatch().fill(Color.white.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .frame(height: 16)
                RoundedRectangle(cornerRadius: 4).fill(color)
                    .frame(width: max(4, w * CGFloat(min(1, share))), height: 16)
                if let typical {
                    let x0 = w * CGFloat(typical.lowerBound), x1 = w * CGFloat(typical.upperBound)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.white.opacity(0.08))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.white.opacity(0.75), style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                        .frame(width: max(6, x1 - x0), height: 24)
                        .offset(x: x0)
                }
            }
            .frame(height: 24)
        }
        .frame(height: 24)
        .accessibilityElement()
        .accessibilityLabel(typical.map { "\(Int((share * 100).rounded())) %, típico de \(Int(($0.lowerBound * 100).rounded())) a \(Int(($0.upperBound * 100).rounded())) %" }
                            ?? "\(Int((share * 100).rounded())) %")
    }
}

/// One stage across the night: filled where it happens, hatched elsewhere.
struct StageStrip: View {
    let session: SleepSession
    let stage: SleepStage
    let active: Bool

    var body: some View {
        SuenoStageStrip(session: session, filled: { $0 == stage }, color: active ? DS.stage(stage) : DS.fill2)
    }
}

/// Asleep (or awake) minutes as a strip.
struct AsleepStrip: View {
    let session: SleepSession
    let awake: Bool

    var body: some View {
        SuenoStageStrip(session: session, filled: { ($0 == .awake) == awake }, color: awake ? DS.t1 : DS.sueno, height: 14)
    }
}

/// Diagonal hatching for the "rest of the night" background.
struct Hatch: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        var x = rect.minX - rect.height
        while x < rect.maxX {
            p.move(to: CGPoint(x: x, y: rect.maxY))
            p.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            p.addLine(to: CGPoint(x: x + rect.height + 1.5, y: rect.minY))
            p.addLine(to: CGPoint(x: x + 1.5, y: rect.maxY))
            p.closeSubpath()
            x += 5
        }
        return p
    }
}

/// Consecutive minutes of the same stage.
enum StageRuns {
    /// The minute of `stage` nearest to `t` (its middle), or nil if the night has none.
    static func nearest(_ s: SleepSession, stage: SleepStage, to t: Date) -> Date? {
        let ts = Int(t.timeIntervalSince1970)
        var best: Int?
        for (i, st) in s.stages.enumerated() where st == stage {
            let mid = s.start + i * 60 + 30
            if best == nil || abs(mid - ts) < abs(best! - ts) { best = mid }
        }
        return best.map { Date(timeIntervalSince1970: TimeInterval($0)) }
    }

    /// Stage of the minute that holds `t` (nil outside the night).
    static func stage(_ s: SleepSession, at t: Date) -> SleepStage? {
        let i = (Int(t.timeIntervalSince1970) - s.start) / 60
        return s.stages.indices.contains(i) ? s.stages[i] : nil
    }

    struct Run: Identifiable {
        let id: Int
        let index: Int
        let minutes: Int
        let stage: SleepStage
        let start: Date
        let end: Date
    }

    static func runs(_ s: SleepSession) -> [Run] {
        var out: [Run] = []
        var i = 0
        while i < s.stages.count {
            let st = s.stages[i]
            var j = i
            while j + 1 < s.stages.count && s.stages[j + 1] == st { j += 1 }
            out.append(Run(id: i, index: i, minutes: j - i + 1, stage: st,
                           start: Date(timeIntervalSince1970: TimeInterval(s.start + i * 60)),
                           end: Date(timeIntervalSince1970: TimeInterval(s.start + (j + 1) * 60))))
            i = j + 1
        }
        return out
    }
}
