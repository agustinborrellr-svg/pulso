import SwiftUI
import Charts
import PulseStore
import PulseAnalytics

/// Análisis (studio D-salud 02 / 12 / 13 / 24): DS nav bar «‹ Salud · Análisis» and the segmented
/// «Inteligencia · Tendencias». `initialMode` 1 = Inteligencia, 0 = Tendencias.
struct TrendsView: View {
    @State private var mode: Int
    var forceLearning = false

    init(initialMode: Int = 1, forceLearning: Bool = false) {
        _mode = State(initialValue: initialMode)
        self.forceLearning = forceLearning
    }

    var body: some View {
        DSScreen("Análisis", back: "Salud") {
            DSSegmented(options: [(1, "Inteligencia"), (0, "Tendencias")], selection: $mode, height: 34)
            if mode == 1 {
                IntelligenceContent(forceLearning: forceLearning)
            } else {
                TrendsContent()
            }
        }
    }
}

/// «Tendencias»: 7 / 30 / 90 / 365 days, more metrics, notable changes, the five main trends and more.
struct TrendsContent: View {
    @EnvironmentObject var model: AppModel
    @State private var range: TrendRange = .month
    @AppStorage("trends.extra") private var extraRaw = ""

    private var extra: Binding<[TrendMetric]> {
        Binding(
            get: { extraRaw.split(separator: ",").compactMap { TrendMetric(rawValue: String($0)) } },
            set: { extraRaw = $0.map(\.rawValue).joined(separator: ",") }
        )
    }

    var body: some View {
        DSSegmented(options: TrendRange.allCases.map { ($0, "\($0.rawValue)") }, selection: $range)
        SaludMetricsMenu(extra: extra)
        if model.days.isEmpty {
            DSEmptyState(icon: "chart.xyaxis.line", title: "Sin datos todavía",
                         message: "Las tendencias aparecen cuando la pulsera haya registrado algunos días o importes tu historial.")
        } else {
            SaludNotableChanges()
            DSSectionHeader("Principales")
            ForEach(TrendMetric.main) { SaludTrendCard(metric: $0, range: range) }
            let added = extra.wrappedValue.filter { !TrendMetric.main.contains($0) }
            ForEach(TrendMetric.Group.allCases, id: \.self) { g in
                let inGroup = added.filter { $0.group == g }
                if !inGroup.isEmpty {
                    DSSectionHeader(g == .recovery ? "Recarga" : g.rawValue)
                    ForEach(inGroup) { m in
                        SaludTrendCard(metric: m, range: range) {
                            withAnimation(.easeInOut(duration: 0.25)) { extra.wrappedValue.removeAll { $0 == m } }
                        }
                    }
                }
            }
            DSSectionHeader("Más")
            DSGroup {
                NavigationLink {
                    DSScreen("Comparar", back: "Análisis") { CompareTrendsCard(range: range) }
                } label: {
                    SaludLinkRow(icon: "chart.line.uptrend.xyaxis", title: "Comparar dos métricas", subtitle: "Superpuestas en la misma escala")
                }
                .buttonStyle(.plain)
                RouteLink(.metric(.carga)) {
                    SaludLinkRow(icon: "gauge.with.needle", iconColor: DS.act, title: "Carga de entrenamiento", subtitle: "Aguda 7 días · crónica 28 · en Actividad")
                }
                RouteLink(.salud(.comportamientos)) {
                    SaludLinkRow(icon: "chart.bar.xaxis", title: "Qué te afecta", subtitle: "Tu diario frente a la Recarga del día siguiente")
                }
            }
            let week = WeeklySummary.compute(model.days, endDay: DayKey.string(Date()))
            if week.recovery != nil || week.sleepMinutes != nil {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Últimos 7 días").dsFont(15, .semibold).foregroundStyle(DS.t2)
                    Text(week.text.prefix(1).uppercased() + week.text.dropFirst()).dsFont(16).foregroundStyle(DS.t1)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .dsCard(padding: 16)
            }
        }
    }
}

enum SaludTrends {
    /// The metric's detail route in its owner area, when it has one.
    static func route(_ m: TrendMetric) -> MetricKind? {
        switch m {
        case .recovery: return .recarga
        case .hrv: return .hrv
        case .rhr: return .rhr
        case .respRate: return .resp
        case .spo2: return .spo2
        case .skinTemp: return .temp
        case .strain: return .esfuerzo
        case .sleepPerformance: return .calificacion
        case .regularity: return .regularidad
        case .efficiency: return .eficiencia
        case .steps: return .pasos
        case .calories: return .calorias
        case .vo2max: return .vo2max
        case .stress: return .estres
        case .zonesLight, .zonesHard: return .zonas
        default: return nil
        }
    }

    static func color(_ m: TrendMetric) -> Color {
        switch m {
        case .recovery: return DS.recarga
        case .hrv, .rhr: return DS.cor
        case .strain: return DS.act
        default:
            switch m.group {
            case .recovery: return DS.cons
            case .sleep: return DS.sueno
            case .strain: return DS.act
            case .stress: return DS.bien
            }
        }
    }

    static func shortTitle(_ m: TrendMetric) -> String {
        switch m {
        case .recovery: return "Recarga"
        case .hrv: return "VFC"
        case .rhr: return "FC en reposo"
        case .strain: return "Esfuerzo"
        case .spo2: return "SpO₂"
        default: return m.title
        }
    }
}

/// A trend metric opens its owner area's detail, or the generic DS detail when no area has one.
struct SaludTrendLink<Label: View>: View {
    let metric: TrendMetric
    @ViewBuilder var label: Label

    var body: some View {
        if let k = SaludTrends.route(metric) {
            NavigationLink(value: Route.metric(k)) { label }.buttonStyle(.plain)
        } else {
            NavigationLink {
                DSTrendMetricDetail(metric: metric, title: SaludTrends.shortTitle(metric), back: "Análisis", color: SaludTrends.color(metric))
            } label: { label }
            .buttonStyle(.plain)
        }
    }
}

/// «Más métricas»: every metric by group, ticks the ones on screen (main ones greyed).
struct SaludMetricsMenu: View {
    @Binding var extra: [TrendMetric]

    var body: some View {
        Menu {
            ForEach(TrendMetric.Group.allCases, id: \.self) { g in
                Section(g == .recovery ? "Recuperación" : g.rawValue) {
                    ForEach(TrendMetric.allCases.filter { $0.group == g }) { m in
                        let main = TrendMetric.main.contains(m)
                        Button {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                if let i = extra.firstIndex(of: m) { extra.remove(at: i) } else { extra.append(m) }
                            }
                        } label: {
                            if main || extra.contains(m) { Label(SaludTrends.shortTitle(m), systemImage: "checkmark") } else { Text(m.title) }
                        }
                        .disabled(main)
                    }
                }
            }
            if !extra.isEmpty {
                Button(role: .destructive) { withAnimation { extra.removeAll() } } label: {
                    Label("Volver a las principales", systemImage: "arrow.uturn.backward")
                }
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "plus").font(.system(size: 17)).foregroundStyle(DS.t2).frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Más métricas").dsFont(16).foregroundStyle(DS.t1)
                    Text(extra.isEmpty ? "Recarga, sueño, esfuerzo y estrés" : "\(extra.count) añadida\(extra.count == 1 ? "" : "s")")
                        .dsFont(13).foregroundStyle(DS.t2)
                }
                Spacer()
                Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold)).foregroundStyle(DS.t3)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 60)
            .background(DS.card, in: RoundedRectangle(cornerRadius: DS.radius, style: .continuous))
        }
        .accessibilityLabel("Añadir o quitar métricas")
    }
}

/// Metrics whose last 7 days moved beyond their normal swing vs the 28 days before.
struct SaludNotableChanges: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let candidates = TrendMetric.allCases.filter { $0.aggregate == .average && $0 != .spo2 }
        let all = candidates.compactMap { m in
            TrendExplorer.recentChange(days: model.days, value: { m.value($0) }, today: model.currentDayKey).map { (m, $0) }
        }
        let notable = all.filter(\.1.isNotable).sorted { abs($0.1.delta) / $0.1.threshold > abs($1.1.delta) / $1.1.threshold }
        DSSectionHeader("Cambios destacados", note: "7 días frente a 28")
        if notable.isEmpty {
            Text(all.isEmpty ? "Hacen falta al menos 4 de los últimos 7 días y 14 de los 28 anteriores."
                             : "Nada fuera de tu variación normal.")
                .dsFont(15).foregroundStyle(DS.t2).frame(maxWidth: .infinity, alignment: .leading).dsCard(padding: 16)
        } else {
            DSGroup {
                ForEach(Array(notable.prefix(5)), id: \.0) { row in
                    SaludTrendLink(metric: row.0) {
                        DSRow(icon: row.0.icon, iconColor: SaludTrends.color(row.0), label: SaludTrends.shortTitle(row.0), chevron: true) {
                            SaludChange(metric: row.0, now: row.1.recent, before: row.1.baseline, absolute: true)
                        }
                    }
                }
            }
        }
    }
}

/// «▲ 6 %» / «▼ 2 lpm» coloured by whether the change is good for you.
struct SaludChange: View {
    let metric: TrendMetric
    let now: Double
    let before: Double
    var absolute = false

    var body: some View {
        let d = now - before
        let good = metric.higherIsBetter.map { (d > 0) == $0 }
        let color = good.map { $0 ? DSLevel.buena.ink : DSLevel.baja.ink } ?? DS.t2
        HStack(spacing: 4) {
            Image(systemName: d >= 0 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill").font(.system(size: 8))
            Text(text(d)).dsFont(15, .semibold)
        }
        .foregroundStyle(color)
    }

    private func text(_ d: Double) -> String {
        if metric.isDuration { return DSFmt.duration(abs(d)) }
        if absolute, ["lpm", "rpm", "ms"].contains(metric.unit) { return "\(MetricFormat.value(abs(d))) \(metric.unit)" }
        switch metric {
        case .strain, .respRate, .stress: return Fmt.dec(abs(d))
        case .skinTemp: return "\(Fmt.dec(abs(d), 2)) °C"
        default:
            guard before != 0 else { return "" }
            return "\(Int(abs(d / before * 100).rounded())) %"
        }
    }
}

/// One trend over the chosen range: average, change, chart with your band (lines) or bars; opens the metric.
struct SaludTrendCard: View {
    @EnvironmentObject var model: AppModel
    let metric: TrendMetric
    let range: TrendRange
    var onRemove: (() -> Void)?

    var body: some View {
        let w = TrendExplorer.window(days: model.days, value: { metric.value($0) }, range: range,
                                     today: model.currentDayKey, aggregate: metric.aggregate)
        let color = SaludTrends.color(metric)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                SaludTrendLink(metric: metric) {
                    HStack(spacing: 6) {
                        Image(systemName: metric.icon).font(.system(size: 13)).foregroundStyle(color)
                        Text(SaludTrends.shortTitle(metric)).dsFont(15, .semibold).foregroundStyle(DS.t2).lineLimit(1)
                        Spacer(minLength: 6)
                        Text("media · \(range.rawValue) días").dsFont(13).foregroundStyle(DS.t3)
                        DSChevron()
                    }
                    .contentShape(Rectangle())
                }
                if let onRemove {
                    Button(action: onRemove) {
                        Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(DS.t3).frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Quitar \(metric.title)")
                }
            }
            if w.values.isEmpty {
                Text("Sin datos en los \(range.title).").dsFont(14).foregroundStyle(DS.t2).frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    HoyValue(value: metric.format(w.summary), unit: metric.isDuration ? "" : (metric.unit == "Calorías" ? "kcal" : metric.unit), size: 28)
                    if let now = w.summary, let before = w.previous { SaludChange(metric: metric, now: now, before: before).scaleEffect(0.9, anchor: .leading) }
                }
                chart(w, color)
                HStack {
                    Text("Hace \(range.rawValue) días")
                    Spacer()
                    Text("Hoy").foregroundStyle(DS.t1).fontWeight(.bold)
                }
                .dsFont(12.5).foregroundStyle(DS.t3)
            }
        }
        .dsCard(padding: 14)
    }

    @ViewBuilder
    private func chart(_ w: TrendWindow, _ color: Color) -> some View {
        let pts = w.points.compactMap { s in s.value.flatMap { v in DayKey.date(s.day).map { DSPoint(date: $0, value: v) } } }
        let values = pts.map(\.value)
        if metric.kind == .line, pts.count >= 2 {
            let mean = values.reduce(0, +) / Double(values.count)
            let sd = sqrt(values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(max(values.count - 1, 1)))
            DSLineChart(points: pts, color: color, normal: (mean - sd)...(mean + sd), format: { metric.format($0) }, selection: .constant(nil))
                .frame(height: 96)
        } else {
            let avg = values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
            let last = pts.last?.date
            Chart {
                ForEach(pts) { p in
                    BarMark(x: .value("Día", p.date, unit: range == .year ? .weekOfYear : .day), y: .value(metric.title, p.value), width: .ratio(0.55))
                        .foregroundStyle(p.date == last ? color : DS.fill2)
                        .cornerRadius(2)
                }
                if let avg {
                    RuleMark(y: .value("Media", avg)).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3])).foregroundStyle(DS.t2)
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: 70)
        }
    }
}
