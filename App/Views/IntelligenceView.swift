import SwiftUI
import Charts
import PulseStore
import PulseIntelligence

enum SignalBar {
    /// A signal's value in the unit people read.
    static func format(_ key: String, _ v: Double) -> String {
        switch key {
        case "hrv": return "\(Int(v.rounded())) ms"
        case "rhr": return "\(Int(v.rounded())) lpm"
        case "resp": return String(format: "%.1f rpm", locale: Locale(identifier: "es_ES"), v)
        default:
            if abs(v) > 5 { return String(format: "%.1f °C", locale: Locale(identifier: "es_ES"), v) }
            return (v >= 0.05 ? "+" : (v <= -0.05 ? "−" : "")) + String(format: "%.1f °C", locale: Locale(identifier: "es_ES"), abs(v))
        }
    }
}

// MARK: - 09 Métrica de Análisis

/// Template of the 20 Análisis metrics (studio D-salud 09): value, confidence/type/n, history (when the report keeps
/// one), what moved it (coherence), how it is calculated and what it is.
struct MetricDetailView: View {
    @EnvironmentObject var model: AppModel
    let metric: MetricResult
    @State private var period = 30

    var body: some View {
        let r = model.intelligence
        let section = r?.sections.first { $0.metrics.contains { $0.id == metric.id } }?.title
        let guide = MetricGuide.of(metric.id)
        DSScreen(metric.name, subtitle: [section.map { $0 == "Hoy" ? "Tu estado" : $0 }, "versión \(metric.version)"].compactMap { $0 }.joined(separator: " · "),
                 back: "Análisis") {
            hero(guide)
            if let r { history(r) }
            if metric.id == "coherence", let p = r?.lastNight?.point ?? r?.deviation.last {
                DSSectionHeader("Qué la ha movido", note: "anoche, en σ")
                VStack(spacing: 14) { ForEach(p.signals, id: \.key) { SaludSignalRow(signal: $0) } }.dsCard(padding: 16)
            }
            DSSectionHeader("Cómo se calcula")
            VStack(alignment: .leading, spacing: 0) {
                let rows: [(String, String, Bool)] = [("Fórmula", metric.formula, true)]
                    + (guide.map { [("Datos necesarios", $0.data, false), ("Periodo", $0.period, false), ("Limitaciones", $0.limitations, false)] } ?? [])
                    + (needText.map { [("Necesita", $0, false)] } ?? [])
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    if i > 0 { DSDivider().padding(.vertical, 10) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.0).dsFont(13, .semibold).foregroundStyle(DS.t3)
                        Text(row.1).font(row.2 ? .system(size: 13, design: .monospaced) : .system(size: 15))
                            .foregroundStyle(row.2 ? DS.t2 : DS.t1).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .dsCard(padding: 16)
            DSSectionHeader("Qué es")
            DSWhatIs(text: guide?.interpretation ?? metric.summary, footnote: "Solo con tus datos. No es un diagnóstico.")
        }
    }

    private var needText: String? {
        if case .insufficient(let why) = metric.status { return why }
        return nil
    }

    private var isScore: Bool { metric.unit == "/100" || metric.unit == "/ 100" || metric.id == "coherence" }

    private func hero(_ guide: MetricGuide?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                if metric.isAvailable, let v = metric.value {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(MetricFormat.value(v)).dsFont(48, .semibold).foregroundStyle(DS.t1).lineLimit(1).minimumScaleFactor(0.5)
                        Text(metric.id == "coherence" ? "/ 100" : metric.unit).dsFont(17).foregroundStyle(DS.t2).lineLimit(1)
                    }
                } else {
                    Text("–").dsFont(48, .semibold).foregroundStyle(DS.t3)
                }
                if metric.id == "coherence", let v = metric.value {
                    SaludDotWord(text: SaludIntel.coherenceWord(v), color: SaludIntel.coherenceInk(v), size: 16)
                } else {
                    Text(metric.summary).dsFont(14).foregroundStyle(DS.t2).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            DSSideTable(rows: [("Confianza", metric.isLocked ? "Faltan datos" : metric.confidence.label.capitalized)]
                        + (guide.map { [("Tipo", $0.kind.label)] } ?? []) + [("Datos (n)", "\(metric.sampleSize)")], width: 160)
        }
        .dsCard(padding: 16)
    }

    /// The metric's own series in the report, as (day, value).
    private func series(_ r: IntelligenceReport) -> [(String, Double)] {
        switch metric.id {
        case "coherence": return r.deviation.map { ($0.day, $0.coherence) }
        case "physDebt": return r.deviation.map { ($0.day, $0.debt) }
        case "recoveryVelocity", "recoveryEfficiency", "recoveryConsistency", "adaptation":
            return r.events.filter { !$0.chained }.compactMap { e in e.nightsAtLeast.map { (e.day, $0) } }
        case "hrr60": return r.hrrDrops.map { ($0.day, $0.drop) }
        case "forecast", "predictability", "surprise":
            return (r.outlook?.evaluation?.predictions ?? []).map { ($0.day, $0.observed) }
        default: return []
        }
    }

    @ViewBuilder
    private func history(_ r: IntelligenceReport) -> some View {
        let all = series(r)
        if all.count >= 3 {
            let from = DayKey.shift(model.currentDayKey, days: -period)
            let pts = all.filter { $0.0 > from }
            VStack(alignment: .leading, spacing: 10) {
                DSSegmented(options: [(7, "7 d"), (30, "30 d"), (182, "6 m")], selection: $period).frame(width: 168)
                if metric.id == "coherence" {
                    HStack(spacing: 12) {
                        SaludLegend(mark: .dot(DSLevel.buena.mark), text: "Típica")
                        SaludLegend(mark: .dot(DSLevel.justa.mark), text: "Algo inusual")
                        SaludLegend(mark: .dot(DSLevel.baja.mark), text: "Muy inusual")
                    }
                }
                if pts.isEmpty {
                    Text("Sin datos en este periodo").dsFont(13).foregroundStyle(DS.t3).frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    chart(pts)
                    HStack {
                        Text("Hace \(period == 182 ? "6 meses" : "\(period) días")")
                        Spacer()
                        Text(metric.id == "coherence" ? "Anoche" : DSFmt.dayMonth(pts.last?.0 ?? "")).foregroundStyle(DS.t1).fontWeight(.bold)
                    }
                    .dsFont(12.5).foregroundStyle(DS.t3).padding(.trailing, 30)
                    DSDivider()
                    DSStatStrip(stats: stats(pts.map(\.1)))
                }
            }
            .dsCard(padding: 14)
        }
    }

    @ViewBuilder
    private func chart(_ pts: [(String, Double)]) -> some View {
        if metric.id == "coherence" {
            Chart {
                ForEach(pts, id: \.0) { p in
                    BarMark(x: .value("Noche", p.0), y: .value("Coherencia", max(2, p.1)), width: .ratio(0.6))
                        .foregroundStyle(SaludIntel.coherenceMark(p.1).opacity(p.0 == pts.last?.0 ? 1 : 0.75))
                        .cornerRadius(2)
                }
            }
            .chartYScale(domain: 0...100)
            .chartXScale(domain: pts.map(\.0))
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .trailing, values: [10, 50, 100]) { v in
                    AxisGridLine().foregroundStyle(DS.sep)
                    AxisValueLabel { Text("\(v.as(Int.self) ?? 0)").dsFont(11).foregroundStyle(DS.t3) }
                }
            }
            .frame(height: 150)
        } else {
            DSLineChart(points: pts.compactMap { p in DayKey.date(p.0).map { DSPoint(date: $0, value: p.1) } }, color: DS.recarga,
                        format: { MetricFormat.value($0) }, selection: .constant(nil))
                .frame(height: 160)
        }
    }

    private func stats(_ v: [Double]) -> [DSStat] {
        if metric.id == "coherence" {
            return [DSStat(label: "Típicas", value: "\(v.filter { $0 >= 50 }.count)"),
                    DSStat(label: "Algo inusuales", value: "\(v.filter { $0 >= 10 && $0 < 50 }.count)"),
                    DSStat(label: "Muy inusuales", value: "\(v.filter { $0 < 10 }.count)", unit: "de \(v.count)")]
        }
        return [DSStat(label: "Más alta", value: v.max().map { MetricFormat.value($0) } ?? "–"),
                DSStat(label: "Más baja", value: v.min().map { MetricFormat.value($0) } ?? "–"),
                DSStat(label: "Datos", value: "\(v.count)")]
    }
}

// MARK: - 04 Simulador

/// What-if for tomorrow: sleep and today's effort sliders, the habits the model has learnt, what weighs.
struct WhatIfView: View {
    @EnvironmentObject var model: AppModel
    @State private var sleep = 7.5
    @State private var strain = 10.0
    @State private var habits = [false, false, false]
    @State private var loaded = false

    private static let habitLabels = ["Alcohol", "Cafeína por la tarde", "Cena tarde"]

    var body: some View {
        DSScreen("Simulador", back: "Análisis") {
            if let o = model.intelligence?.outlook {
                let f = RecoveryModel.scenario(o, sleepHours: sleep, alcohol: habits[0], caffeine: habits[1], lateMeal: habits[2], strain: strain)
                let base = o.model.forecast(o.todayInputs)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Recarga esperada mañana").dsFont(15, .semibold).foregroundStyle(DS.t2)
                    Text("\(Int(f.value.rounded()))").dsFont(52, .semibold).foregroundStyle(DS.t1)
                    HStack {
                        DSLevelWord(level: DSLevel(score: f.value), size: 15)
                        Spacer()
                        let diff = f.value - base.value
                        if abs(diff) >= 1 {
                            HStack(spacing: 4) {
                                Image(systemName: diff > 0 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill").font(.system(size: 8))
                                Text("\(Int(abs(diff).rounded())) \(diff > 0 ? "sobre" : "bajo") lo habitual").dsFont(15, .semibold)
                            }
                            .foregroundStyle(diff > 0 ? DSLevel.buena.ink : DSLevel.baja.ink)
                        }
                    }
                    SaludIntervalBar(value: f.value, interval: f.interval).padding(.top, 4)
                    Text("El rango cubre 8 de cada 10 errores pasados del modelo." + (o.evaluation.map { " Probado en \($0.tested) días." } ?? " Aún sin validar."))
                        .dsFont(13).foregroundStyle(DS.t3).fixedSize(horizontal: false, vertical: true)
                }
                .dsCard(padding: 16)
                DSSectionHeader("Esta noche")
                VStack(alignment: .leading, spacing: 14) {
                    slider("Dormir", DSFmt.duration(sleep * 60), $sleep, 4...10, 0.25, DS.sueno, ("4 h", "10 h"))
                    slider("Esfuerzo de hoy", Fmt.dec(strain), $strain, 0...21, 0.5, DS.act, ("0", "21"))
                }
                .dsCard(padding: 16)
                DSGroup {
                    ForEach(0..<3, id: \.self) { i in
                        if o.model.usesHabit(i) {
                            DSToggleRow(label: Self.habitLabels[i], isOn: $habits[i])
                        } else {
                            DSToggleRow(label: Self.habitLabels[i],
                                        subtitle: "Necesita \(RecoveryModel.minHabitDays) días con · llevas \(i < o.model.habitDays.count ? o.model.habitDays[i] : 0)",
                                        isOn: .constant(false))
                                .disabled(true)
                        }
                    }
                }
                let parts = Array(o.model.contributions(inputs(o)).prefix(5))
                if !parts.isEmpty {
                    DSSectionHeader("Qué pesa", note: "frente a un día medio tuyo")
                    VStack(spacing: 0) {
                        ForEach(Array(parts.enumerated()), id: \.offset) { i, c in
                            if i > 0 { DSDivider() }
                            HStack(spacing: 10) {
                                Text(c.name).dsFont(15).foregroundStyle(DS.t1).lineLimit(1)
                                Spacer()
                                DSDivergentBar(effect: c.points / 10).frame(width: 70, height: 12)
                                Text(SaludFmt.points(c.points)).dsFont(15, .semibold)
                                    .foregroundStyle(abs(c.points) < 0.5 ? DS.t2 : (c.points > 0 ? DSLevel.buena.ink : DSLevel.baja.ink))
                                    .frame(width: 36, alignment: .trailing)
                            }
                            .frame(minHeight: 46)
                        }
                    }
                    .dsCard(padding: 14)
                }
                if let m = model.intelligence?.metric("forecast") {
                    SaludHowCard(text: (MetricGuide.of(m.id)?.definition ?? m.summary) + "\n\n" + m.formula)
                }
                SaludFootnote("Asociaciones de tus datos, no causas: orienta, no garantiza.")
            } else {
                DSEmptyState(icon: "slider.horizontal.3", title: "Aún no hay modelo",
                             message: "Hacen falta unas tres semanas de días con Recarga para que el simulador aprenda cómo respondes.")
            }
        }
        .onAppear {
            guard !loaded, let o = model.intelligence?.outlook else { return }
            loaded = true
            sleep = (o.usualSleepHours * 4).rounded() / 4
            strain = o.todayInputs[1]
            habits = (0..<3).map { o.model.usesHabit($0) && o.todayInputs[RecoveryModel.firstHabitFeature + $0] > 0 }
        }
    }

    private func slider(_ title: String, _ value: String, _ v: Binding<Double>, _ r: ClosedRange<Double>, _ step: Double,
                        _ tint: Color, _ ends: (String, String)) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).dsFont(16).foregroundStyle(DS.t1)
                Spacer()
                Text(value).dsFont(18, .semibold).foregroundStyle(DS.t1)
            }
            Slider(value: v, in: r, step: step).tint(tint)
            HStack { Text(ends.0); Spacer(); Text(ends.1) }.dsFont(12.5).foregroundStyle(DS.t3)
        }
    }

    private func inputs(_ o: RecoveryModel.Outlook) -> [Double] {
        var x = o.todayInputs
        x[1] = strain
        x[4] = sleep
        for i in 0..<3 { x[RecoveryModel.firstHabitFeature + i] = habits[i] ? 1 : 0 }
        return x
    }
}

/// The same "Cómo se calcula" on every analysis: definition, formula, data, period, n, confidence, reading, limits.
struct HowCalculated: View {
    let id: String
    var formula: String?
    var n: Int?
    var confidence: String?
    var need: String?
    var startsOpen = false
    @State private var open: Bool?

    init(id: String, formula: String? = nil, n: Int? = nil, confidence: String? = nil, need: String? = nil, startsOpen: Bool = false) {
        self.id = id
        self.formula = formula
        self.n = n
        self.confidence = confidence
        self.need = need
        self.startsOpen = startsOpen
    }

    init(metric m: MetricResult, startsOpen: Bool = false) {
        var need: String?
        if case .insufficient(let why) = m.status { need = why }
        self.init(id: m.id, formula: m.formula, n: m.sampleSize,
                  confidence: m.confidenceNote ?? "\(m.confidence.label.capitalized) (según cuántos datos hay)", need: need, startsOpen: startsOpen)
    }

    var body: some View {
        let g = MetricGuide.of(id)
        DisclosureGroup(isExpanded: Binding(get: { open ?? startsOpen }, set: { open = $0 })) {
            VStack(alignment: .leading, spacing: 8) {
                if let g {
                    HStack(spacing: 6) {
                        Text(g.kind.label).font(.caption2.weight(.bold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Theme.link.opacity(0.18), in: Capsule()).foregroundStyle(Theme.link)
                        Text(g.kind.explanation).dsFont(11, relativeTo: .caption2).foregroundStyle(DS.t3)
                    }
                    row("Definición", g.definition)
                }
                if let formula { row("Fórmula", formula, mono: true) }
                if let g {
                    row("Datos necesarios", g.data)
                    row("Periodo", g.period)
                }
                if let n { row("Observaciones (n)", "\(n)") }
                if let confidence { row("Confianza", confidence) }
                if let g {
                    row("Cómo leerlo", g.interpretation)
                    row("Limitaciones", g.limitations)
                }
                if let need { row("Necesita", need) }
            }
            .padding(.top, 6)
        } label: {
            Text("Cómo se calcula").dsFont(12, .semibold, relativeTo: .caption1).foregroundStyle(Theme.link)
        }
        .tint(Theme.link)
    }

    private func row(_ k: String, _ v: String, mono: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Caps(k, size: 9, color: DS.t3, weight: .semibold)
            Text(v).font(mono ? .caption2.monospaced() : .caption).foregroundStyle(DS.t2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

enum MetricFormat {
    static func value(_ v: Double) -> String {
        if abs(v) >= 1000 { return Int(v.rounded()).formatted() }
        if abs(v - v.rounded()) < 0.05 { return String(Int(v.rounded())) }
        return String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")
    }
}

