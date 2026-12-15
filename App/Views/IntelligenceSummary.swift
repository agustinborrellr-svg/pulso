import SwiftUI
import Charts
import PulseStore
import PulseAnalytics
import PulseIntelligence

// MARK: - «Inteligencia» (studio D-salud 02, 24)

/// Análisis › Inteligencia: last night against your normal, tomorrow, discoveries, your patterns and the tools. While
/// there is too little data, the «aprendiendo» state (24) with what unlocks next.
struct IntelligenceContent: View {
    @EnvironmentObject var model: AppModel
    @State private var behaviors: Behaviors.Report?
    /// Screenshot of the empty state (24) whatever the data.
    var forceLearning = false

    var body: some View {
        VStack(alignment: .leading, spacing: DS.stack) {
            if let r = model.intelligence {
                if forceLearning || (r.deviation.isEmpty && r.outlook == nil) {
                    IntelLearning(report: r)
                } else {
                    IntelNightCard(report: r)
                    IntelTomorrowCard(report: r)
                    IntelDiscoveries(report: behaviors)
                    IntelLoadPatternCard(report: r)
                    IntelSchedulePatternCard()
                    IntelWeekdayPatternCard()
                    IntelToolsRow(report: r)
                    SaludFootnote("Solo con tus datos y comparado solo contigo. Asociaciones, no causas; no es un diagnóstico.")
                }
            } else {
                DSEmptyState(icon: "sparkles", title: "Calculando tu análisis", message: "Aparece en unos segundos.")
            }
        }
        .task(id: model.intelligence?.generated) { behaviors = await model.loadBehaviorReport() }
    }
}

/// 24: the first days, before any analysis is ready.
struct IntelLearning: View {
    @EnvironmentObject var model: AppModel
    let report: IntelligenceReport

    var body: some View {
        let nights = model.days.filter { $0.sleepMinutes != nil }.count
        let locked = report.sections.flatMap(\.metrics).filter(\.isLocked).sorted { progress($0) > progress($1) }
        VStack(spacing: 8) {
            Image(systemName: "chart.line.uptrend.xyaxis").font(.system(size: 26, weight: .light)).foregroundStyle(DS.t3)
            Text("Aún aprendiendo tu patrón").dsFont(20, .semibold).foregroundStyle(DS.t1)
            Text("Con unas noches más, Pulse sabrá qué es normal para ti. Llevas \(nights) \(nights == 1 ? "noche" : "noches") con la pulsera.")
                .dsFont(16).foregroundStyle(DS.t1).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22).padding(.horizontal, 16)
        .background(DS.card, in: RoundedRectangle(cornerRadius: DS.radius, style: .continuous))
        if !locked.isEmpty {
            DSSectionHeader("Lo próximo que se activa")
            SaludLockedCard(metrics: Array(locked.prefix(4)), title: "Noches o días que llevas")
        }
        SaludFootnote("Nada se inventa: cada análisis aparece cuando hay datos para que sea fiable.")
    }

    private func progress(_ m: MetricResult) -> Double {
        m.unlock.map { Double($0.have) / Double(max($0.need, 1)) } ?? 0
    }
}

enum SaludIntel {
    static func coherenceInk(_ c: Double) -> Color { c >= 50 ? DSLevel.buena.ink : (c >= 10 ? DSLevel.justa.ink : DSLevel.baja.ink) }
    static func coherenceMark(_ c: Double) -> Color { c >= 50 ? DSLevel.buena.mark : (c >= 10 ? DSLevel.justa.mark : DSLevel.baja.mark) }
    static func coherenceWord(_ c: Double) -> String { c >= 50 ? "Noche típica" : (c >= 10 ? "Algo inusual" : "Muy inusual") }

    static func route(section: String) -> Route? {
        switch section {
        case "Respuesta a la carga": return .salud(.respuestaCarga)
        case "Sueño y ritmo": return .salud(.suenoRitmo)
        case "Hábitos y predicción": return .salud(.habitosPrediccion)
        case "Hoy": return .salud(.tuEstado)
        default: return nil
        }
    }
}

// MARK: Last night

struct IntelNightCard: View {
    let report: IntelligenceReport

    var body: some View {
        let night = report.lastNight
        let point = night?.point ?? report.deviation.last
        let isLastNight = night?.point != nil
        NavigationLink(value: Route.salud(.tuEstado)) {
            DSSectionHeader(isLastNight || point == nil ? "Anoche frente a tu normal" : "Tu última noche completa", chevron: true)
        }
        .buttonStyle(.plain)
        NavigationLink(value: Route.salud(.tuEstado)) {
            VStack(alignment: .leading, spacing: 14) {
                if let p = point {
                    VStack(alignment: .leading, spacing: 6) {
                        SaludDotWord(text: Self.verdict(p.coherence) + (isLastNight ? " para ti" : ""), color: SaludIntel.coherenceInk(p.coherence), size: 14)
                        Text(Self.standout(p)).dsFont(16).foregroundStyle(DS.t1).fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                        if !isLastNight, let night {
                            Text(night.hasNight && !night.missing.isEmpty
                                 ? "A la de anoche le falta: \(night.missing.map(Self.lowerFirst).joined(separator: ", "))."
                                 : "De anoche aún no hay datos de la pulsera.")
                                .dsFont(13).foregroundStyle(DS.t3)
                        }
                    }
                    ForEach(p.signals, id: \.key) { SaludSignalRow(signal: $0) }
                    HStack(spacing: 14) {
                        SaludLegend(mark: .box(DS.fill2), text: "Tu normal · 8 de cada 10 noches")
                        SaludLegend(mark: .dot(DS.t1), text: "Anoche")
                    }
                } else {
                    Text("Aún aprendiendo tu patrón").dsFont(18, .semibold).foregroundStyle(DS.t1)
                    Text(report.metric("coherence")?.summary ?? "Con unas noches más Pulse sabrá qué es normal para ti.")
                        .dsFont(14).foregroundStyle(DS.t2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .dsCard(padding: 16)
        }
        .buttonStyle(.plain)
    }

    /// "Respiración" → "respiración", but "FC en reposo" and "VFC" keep their capitals.
    static func lowerFirst(_ s: String) -> String {
        guard let f = s.first else { return s }
        if s.dropFirst().first?.isUppercase == true { return s }
        return f.lowercased() + s.dropFirst()
    }

    static func verdict(_ coherence: Double) -> String {
        coherence >= 50 ? "Noche normal" : (coherence >= 10 ? "Noche algo inusual" : "Noche muy inusual")
    }

    static func standout(_ p: Deviation.Point) -> String {
        guard let s = p.signals.filter({ abs($0.z) >= 1 }).max(by: { abs($0.z) < abs($1.z) }) else {
            return "Todas tus señales de anoche estaban dentro de lo habitual."
        }
        let dir = s.z > 0 ? "más alta" : "más baja"
        return "Lo que más se sale: tu \(lowerFirst(s.label)), \(dir) de lo habitual." + (s.adverse ? "" : " Buena señal.")
    }
}

// MARK: Tomorrow

struct IntelTomorrowCard: View {
    let report: IntelligenceReport

    struct Lever {
        let icon: String
        let title: String
        let points: Int
    }

    var body: some View {
        if let o = report.outlook {
            let f = o.model.forecast(o.todayInputs)
            let levers = Self.levers(o)
            NavigationLink(value: Route.salud(.simulador)) { DSSectionHeader("Mañana", chevron: true) }.buttonStyle(.plain)
            NavigationLink(value: Route.salud(.simulador)) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("\(Int(f.value.rounded()))").dsFont(32, .semibold).foregroundStyle(DS.t1)
                                Text("Recarga").dsFont(15).foregroundStyle(DS.t2)
                            }
                            DSLevelWord(level: DSLevel(score: f.value), size: 14)
                        }
                        Spacer()
                        Text("si duermes tus\n\(DSFmt.duration(o.usualSleepHours * 60)) habituales").dsFont(12.5).foregroundStyle(DS.t3)
                            .multilineTextAlignment(.trailing)
                    }
                    SaludIntervalBar(value: f.value, interval: f.interval)
                    DSDivider()
                    Text("Qué la cambia esta noche").dsFont(13, .semibold).foregroundStyle(DS.t2)
                    if levers.isEmpty {
                        Text("Ninguno de los cambios que puedes hacer esta noche mueve la previsión más de un punto.")
                            .dsFont(14).foregroundStyle(DS.t2).fixedSize(horizontal: false, vertical: true)
                    } else {
                        ForEach(levers, id: \.title) { l in
                            HStack(spacing: 10) {
                                Image(systemName: l.icon).font(.system(size: 14)).foregroundStyle(l.icon == "moon.fill" ? DS.sueno : DS.t2).frame(width: 22)
                                Text(l.title).dsFont(15).foregroundStyle(DS.t1)
                                Spacer()
                                Text(String(format: "%+d", l.points).replacingOccurrences(of: "-", with: "−")).dsFont(15, .semibold)
                                    .foregroundStyle(l.points > 0 ? DSLevel.buena.ink : DSLevel.baja.ink)
                            }
                        }
                    }
                    Text(Self.honesty(o)).dsFont(12.5).foregroundStyle(DS.t3).fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                .dsCard(padding: 16)
            }
            .buttonStyle(.plain)
        } else if let m = report.metric("forecast") {
            DSSectionHeader("Mañana")
            Text(m.summary).dsFont(14).foregroundStyle(DS.t2).frame(maxWidth: .infinity, alignment: .leading).dsCard(padding: 16)
        }
    }

    static func levers(_ o: RecoveryModel.Outlook) -> [Lever] {
        let x = o.todayInputs
        let base = o.model.forecast(x).value
        let on = (0..<3).map { x[RecoveryModel.firstHabitFeature + $0] > 0 }
        func run(_ sleep: Double, _ h: [Bool]) -> Double {
            RecoveryModel.scenario(o, sleepHours: sleep, alcohol: h[0], caffeine: h[1], lateMeal: h[2]).value
        }
        var out: [Lever] = []
        let more = o.usualSleepHours + 1
        let sleep = Int((run(more, on) - base).rounded())
        if sleep >= 1 { out.append(Lever(icon: "moon.fill", title: "Dormir 1 h más (\(DSFmt.duration(more * 60)))", points: sleep)) }
        let habits = [("Si tomas alcohol", "drop"), ("Si tomas cafeína por la tarde", "cup.and.saucer"), ("Si cenas tarde", "calendar")]
        for i in 0..<3 where o.model.usesHabit(i) && !on[i] {
            var h = on
            h[i] = true
            let d = Int((run(o.usualSleepHours, h) - base).rounded())
            if d <= -1 { out.append(Lever(icon: habits[i].1, title: habits[i].0, points: d)) }
        }
        return out
    }

    static func honesty(_ o: RecoveryModel.Outlook) -> String {
        guard let ev = o.evaluation else { return "Aún sin validar con tus días: tómalo como orientación." }
        return ev.predictability > 0.05
            ? "Probado en \(ev.tested) días: acierta mejor que tu media de la semana."
            : "Probado en \(ev.tested) días: aún no acierta mejor que tu media de la semana. Tómalo como orientación."
    }
}

/// 0…100 track with the forecast range and the centre dot, labelled 0 · low · high · 100.
struct SaludIntervalBar: View {
    let value: Double
    let interval: ClosedRange<Double>

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { g in
                let w = g.size.width
                let x = { (v: Double) in CGFloat(min(max(v, 0), 100) / 100) * w }
                ZStack(alignment: .leading) {
                    Capsule().fill(DS.fill).frame(height: 4)
                    RoundedRectangle(cornerRadius: 4).fill(DS.recarga.opacity(0.30))
                        .frame(width: max(8, x(interval.upperBound) - x(interval.lowerBound)), height: 12)
                        .offset(x: x(interval.lowerBound))
                    Circle().fill(DS.recarga).overlay(Circle().stroke(DS.card, lineWidth: 2)).frame(width: 12, height: 12)
                        .offset(x: x(value) - 6)
                }
                .frame(height: g.size.height)
                .animation(.snappy, value: value)
            }
            .frame(height: 14)
            GeometryReader { g in
                let w = g.size.width
                ForEach([0, interval.lowerBound, interval.upperBound, 100].indices, id: \.self) { i in
                    let v = [0, interval.lowerBound, interval.upperBound, 100][i]
                    Text("\(Int(v.rounded()))").dsFont(12).foregroundStyle(DS.t3).fixedSize()
                        .position(x: min(max(CGFloat(v / 100) * w, 8), w - 12), y: 7)
                }
            }
            .frame(height: 14)
        }
        .accessibilityElement()
        .accessibilityLabel("Previsión \(Int(value.rounded())), entre \(Int(interval.lowerBound)) y \(Int(interval.upperBound))")
    }
}

// MARK: Discoveries

struct IntelDiscoveries: View {
    let report: Behaviors.Report?

    var body: some View {
        if let report {
            let items = Self.findings(report)
            NavigationLink(value: Route.salud(.comportamientos)) { DSSectionHeader("Descubrimientos", chevron: true) }.buttonStyle(.plain)
            if items.isEmpty {
                NavigationLink(value: Route.salud(.comportamientos)) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Pulse compara tus días con y sin cada comportamiento. Cada uno aparece con al menos \(Behaviors.minEach) días de cada.")
                            .dsFont(14).foregroundStyle(DS.t2).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                        ForEach(report.locked.prefix(3)) { it in
                            HStack {
                                Image(systemName: "lock.fill").font(.system(size: 11)).foregroundStyle(DS.t3)
                                Text(it.label).dsFont(15).foregroundStyle(DS.t1).lineLimit(1)
                                Spacer()
                                Text("\(min(it.yes, Behaviors.minEach))/\(Behaviors.minEach) con").dsFont(13).foregroundStyle(DS.t2)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .dsCard(padding: 16)
                }
                .buttonStyle(.plain)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(items) { it in
                            NavigationLink(value: Route.salud(.comportamientos)) { DiscoveryCard(item: it) }
                                .buttonStyle(.plain)
                                .containerRelativeFrame(.horizontal) { w, _ in w * 0.78 }
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .contentMargins(.horizontal, DS.gutter, for: .scrollContent)
                .padding(.horizontal, -DS.gutter)
            }
        }
    }

    static func findings(_ r: Behaviors.Report) -> [Behaviors.Item] {
        let clear = r.impact.filter { it in
            guard it.helps != nil, let p = it.impactPct, let a = it.withMean, let b = it.withoutMean else { return false }
            return (a - b) * p > 0
        }
        return Array(clear.sorted { abs($0.impactPct ?? 0) > abs($1.impactPct ?? 0) }.prefix(6))
    }
}

struct DiscoveryCard: View {
    let item: Behaviors.Item
    static let sameDay: Set<String> = ["auto.sleepScore", "auto.wakeConsistent", "auto.bedConsistent"]

    var body: some View {
        let p = item.impactPct ?? 0
        let tint = p >= 0 ? DSLevel.buena : DSLevel.baja
        VStack(alignment: .leading, spacing: 8) {
            Text(item.automatic ? "Detectado por Pulse" : "De tu diario").dsFont(12.5).foregroundStyle(DS.t3)
            Text(item.label).dsFont(17, .semibold).foregroundStyle(DS.t1).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(SaludFmt.pct(p)).dsFont(26, .semibold).foregroundStyle(tint.ink)
                Text("de Recarga \(Self.sameDay.contains(item.key) ? "ese día" : "al día siguiente")").dsFont(13).foregroundStyle(DS.t2)
            }
            Spacer(minLength: 0)
            bar("Con", item.withMean ?? 0, tint.mark)
            bar("Sin", item.withoutMean ?? 0, DS.fill2)
            Text("\(item.yes) días con · \(item.no) sin").dsFont(12.5).foregroundStyle(DS.t3)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DS.card, in: RoundedRectangle(cornerRadius: DS.radius, style: .continuous))
    }

    private func bar(_ k: String, _ v: Double, _ c: Color) -> some View {
        HStack(spacing: 8) {
            Text(k).dsFont(13).foregroundStyle(DS.t2).frame(width: 28, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(DS.fill)
                    Capsule().fill(c).frame(width: max(4, g.size.width * CGFloat(min(max(v, 0), 100) / 100)))
                }
            }
            .frame(height: 6)
            Text("\(Int(v.rounded()))").dsFont(13, .semibold).foregroundStyle(DS.t1).frame(width: 28, alignment: .trailing)
        }
    }
}

// MARK: Patterns

/// The demanding days of the last weeks and how many nights each took (bars), your usual (dashed), the latest in orange.
struct SaludLoadChart: View {
    let events: [LoadResponse.Event]
    let median: Double

    var body: some View {
        let last = events.last
        VStack(alignment: .leading, spacing: 6) {
            Chart {
                ForEach(events, id: \.day) { e in
                    BarMark(x: .value("Día", e.day), y: .value("Noches", max(0.12, e.nightsAtLeast ?? 0)), width: .ratio(0.5))
                        .foregroundStyle(e.day == last?.day ? DS.act : DS.fill2)
                        .cornerRadius(2)
                }
                RuleMark(y: .value("Lo habitual", max(0.1, median)))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3])).foregroundStyle(DS.t2)
            }
            .chartYScale(domain: 0...Double(LoadResponse.maxNights))
            .chartXScale(domain: events.map(\.day))
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .trailing, values: [0, 2, 4]) { v in
                    AxisGridLine().foregroundStyle(DS.sep)
                    AxisValueLabel { Text("\(v.as(Int.self) ?? 0) n").dsFont(11).foregroundStyle(DS.t3) }
                }
            }
            .frame(height: 120)
            SaludXLabels(days: events.map(\.day), endLabel: last.map { DSFmt.dayMonth($0.day) } ?? "")
            HStack(spacing: 14) {
                SaludLegend(mark: .dash, text: "Lo habitual en ti")
                if let last { SaludLegend(mark: .dot(DS.act), text: "\(DSFmt.dayMonth(last.day)) · \(last.sport.lowercased())") }
            }
            .padding(.top, 4)
        }
    }
}

/// Three date labels under a chart: first, middle and the last one in bold.
struct SaludXLabels: View {
    let days: [String]
    var endLabel: String

    var body: some View {
        HStack {
            Text(days.first.map { DSFmt.dayMonth($0) } ?? "")
            Spacer()
            if days.count > 4 { Text(DSFmt.dayMonth(days[days.count / 2])) }
            Spacer()
            Text(endLabel).foregroundStyle(DS.t1).fontWeight(.bold)
        }
        .dsFont(12.5).foregroundStyle(DS.t3)
        .padding(.trailing, 30)
        .lineLimit(1)
    }
}

struct IntelLoadPatternCard: View {
    let report: IntelligenceReport

    var body: some View {
        let m = report.metric("recoveryVelocity")
        let events = Self.events(report)
        NavigationLink(value: Route.salud(.respuestaCarga)) { DSSectionHeader("Tras un día exigente", chevron: true) }.buttonStyle(.plain)
        NavigationLink(value: Route.salud(.respuestaCarga)) {
            VStack(alignment: .leading, spacing: 8) {
                if let m, m.isAvailable, let med = m.value, events.count >= 3 {
                    HoyValue(value: MetricFormat.value(med), unit: med == 1 ? "noche" : "noches", size: 26)
                    Text("hasta que tus constantes vuelven a tu normal").dsFont(14).foregroundStyle(DS.t2)
                    SaludLoadChart(events: events, median: med).padding(.top, 6)
                } else {
                    Text(m?.summary ?? "Aparece tras unos días exigentes con las noches siguientes medidas.")
                        .dsFont(14).foregroundStyle(DS.t2).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .dsCard(padding: 16)
        }
        .buttonStyle(.plain)
    }

    static func events(_ r: IntelligenceReport) -> [LoadResponse.Event] {
        Array(r.events.filter { !$0.chained && $0.nightsAtLeast != nil }.suffix(10))
    }
}

/// Bed and wake of the last nights as floating bars (latest in violet) and your usual times dashed.
struct SaludScheduleChart: View {
    let nights: [(String, Double, Double)]
    let bed: Double
    let wake: Double

    var body: some View {
        let last = nights.last?.0
        VStack(alignment: .leading, spacing: 6) {
            Chart {
                ForEach(nights, id: \.0) { n in
                    BarMark(x: .value("Noche", n.0), yStart: .value("Dormir", n.1), yEnd: .value("Despertar", n.2), width: .ratio(0.45))
                        .foregroundStyle(n.0 == last ? DS.sueno : DS.fill2)
                        .cornerRadius(3)
                }
                RuleMark(y: .value("Acostarte", bed)).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3])).foregroundStyle(DS.t2)
                RuleMark(y: .value("Levantarte", wake)).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3])).foregroundStyle(DS.t2)
            }
            .chartYScale(domain: .automatic(includesZero: false, reversed: true))
            .chartXScale(domain: nights.map(\.0))
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { v in
                    AxisGridLine().foregroundStyle(DS.sep)
                    AxisValueLabel {
                        Text(String(IntelSchedulePatternCard.clock((v.as(Double.self) ?? 0).rounded()).prefix(2))).dsFont(11).foregroundStyle(DS.t3)
                    }
                }
            }
            .frame(height: 150)
            SaludXLabels(days: nights.map(\.0), endLabel: "Anoche")
        }
    }
}

struct IntelSchedulePatternCard: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let nights = Self.nights(model.days)
        if nights.count >= 5, let bed = Stats.median(nights.map(\.1)), let wake = Stats.median(nights.map(\.2)) {
            NavigationLink(value: Route.salud(.suenoRitmo)) {
                DSSectionHeader("Tu horario de sueño", chevron: true, note: "últimas \(nights.count) noches")
            }
            .buttonStyle(.plain)
            NavigationLink(value: Route.salud(.suenoRitmo)) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Sueles acostarte hacia las \(Self.clock(bed)) y levantarte hacia las \(Self.clock(wake)).")
                        .dsFont(16).foregroundStyle(DS.t1).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                    SaludScheduleChart(nights: nights, bed: bed, wake: wake)
                    HStack(spacing: 14) {
                        SaludLegend(mark: .dash, text: "Tu hora habitual")
                        SaludLegend(mark: .dot(DS.sueno), text: "Anoche")
                    }
                }
                .dsCard(padding: 16)
            }
            .buttonStyle(.plain)
        }
    }

    static func nights(_ days: [DaySummary]) -> [(String, Double, Double)] {
        days.suffix(14).compactMap { d in
            guard let a = d.sleepStart, let b = d.sleepEnd else { return nil }
            return (d.day, hours(a), hours(b))
        }
    }

    static func hours(_ ts: Int) -> Double {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(ts)))
        var h = Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
        if h < 18 { h += 24 }
        return h
    }

    static func clock(_ h: Double) -> String {
        let m = Int((h * 60).rounded()) % (24 * 60)
        return String(format: "%02d:%02d", m / 60, m % 60)
    }
}

struct IntelWeekdayPatternCard: View {
    @EnvironmentObject var model: AppModel
    static let letters = ["L", "M", "X", "J", "V", "S", "D"]
    static let names = ["lunes", "martes", "miércoles", "jueves", "viernes", "sábados", "domingos"]
    static let minEach = 3

    var body: some View {
        if let means = Self.means(model.days) {
            DSSectionHeader("Según el día de la semana", note: "Recarga · 90 días")
            VStack(alignment: .leading, spacing: 12) {
                Text(Self.sentence(means)).dsFont(16).foregroundStyle(DS.t1).fixedSize(horizontal: false, vertical: true)
                Chart {
                    ForEach(0..<7, id: \.self) { i in
                        BarMark(x: .value("Día", Self.letters[i]), y: .value("Recarga", means[i]), width: .ratio(0.55))
                            .foregroundStyle(DSLevel(score: means[i]).mark)
                            .cornerRadius(3)
                            .annotation(position: .top, spacing: 4) {
                                Text("\(Int(means[i].rounded()))").dsFont(11, .semibold).foregroundStyle(DSLevel(score: means[i]).ink)
                            }
                    }
                }
                .chartYScale(domain: 0...100)
                .chartXScale(domain: Self.letters)
                .chartYAxis(.hidden)
                .chartXAxis {
                    AxisMarks { v in AxisValueLabel { Text(v.as(String.self) ?? "").dsFont(12).foregroundStyle(DS.t3) } }
                }
                .frame(height: 120)
            }
            .dsCard(padding: 16)
        }
    }

    static func means(_ days: [DaySummary], calendar: Calendar = .current) -> [Double]? {
        var by = [[Double]](repeating: [], count: 7)
        guard let last = days.last?.day else { return nil }
        let from = DayKey.shift(last, days: -90, calendar: calendar)
        for d in days where d.day > from {
            guard let r = d.recovery, let date = DayKey.date(d.day, calendar: calendar) else { continue }
            by[(calendar.component(.weekday, from: date) + 5) % 7].append(r)
        }
        guard by.allSatisfy({ $0.count >= minEach }) else { return nil }
        return by.map { $0.reduce(0, +) / Double($0.count) }
    }

    static func sentence(_ m: [Double]) -> String {
        guard let hi = m.indices.max(by: { m[$0] < m[$1] }), let lo = m.indices.min(by: { m[$0] < m[$1] }) else { return "" }
        if m[hi] - m[lo] >= 5 { return "Amaneces mejor los \(names[hi]) y peor los \(names[lo])." }
        return "Tu Recarga es parecida todos los días de la semana."
    }
}

// MARK: Tools

struct IntelToolsRow: View {
    let report: IntelligenceReport

    var body: some View {
        let all = report.sections.flatMap(\.metrics)
        DSSectionHeader("Herramientas")
        DSGroup {
            RouteLink(.salud(.simulador)) { SaludLinkRow(icon: "slider.horizontal.3", title: "Simulador", subtitle: "Qué pasa mañana si…") }
            RouteLink(.salud(.explorador)) { SaludLinkRow(icon: "chart.dots.scatter", title: "Explorador", subtitle: "Cruza dos métricas") }
            RouteLink(.hoy(.calendario)) { SaludLinkRow(icon: "calendar", title: "Calendario y récords", subtitle: "Tus días por Recarga") }
            RouteLink(.salud(.informeMensual)) { SaludLinkRow(icon: "doc.text", title: "Informe mensual", subtitle: "Resumen del mes en PDF") }
            RouteLink(.salud(.todasMetricas)) {
                SaludLinkRow(icon: "square.grid.2x2", title: "Todas las métricas", subtitle: "Cada análisis con su fórmula",
                             value: "\(all.filter { !$0.isLocked }.count) de \(all.count)")
            }
        }
    }
}

/// One area of the analysis reduced to its headline number and one sentence.
struct IntelArea: Identifiable {
    let section: String
    let title: String
    let value: String
    let caption: String
    var id: String { title }

    static func rows(_ r: IntelligenceReport) -> [IntelArea] {
        var out: [IntelArea] = []
        func section(_ t: String) -> IntelligenceReport.Section? { r.sections.first { $0.title == t } }
        if let s = section("Respuesta a la carga") {
            let m = r.metric("recoveryVelocity").flatMap { $0.isAvailable ? $0 : nil } ?? s.metrics.first(where: \.isAvailable)
            out.append(IntelArea(section: s.title, title: "Cómo asimilas el esfuerzo", value: m.map(headline) ?? "Pronto",
                                 caption: m == nil ? lockedText(s) : "Lo que tardas en volver a tu normal"))
        }
        if let s = section("Sueño y ritmo") {
            let m = s.metrics.first(where: \.isAvailable)
            let more = s.metrics.filter(\.isAvailable).count - 1
            out.append(IntelArea(section: s.title, title: "Sueño y ritmo", value: m.map(headline) ?? "Pronto",
                                 caption: m.map { $0.name + (more > 0 ? " y \(more) análisis más" : "") } ?? lockedText(s)))
        }
        if let s = section("Hábitos y predicción") {
            let clear = r.habits.filter(\.isClear).sorted { abs($0.recoveryDelta) > abs($1.recoveryDelta) }
            let value: String, caption: String
            if let h = clear.first {
                value = SaludFmt.pct(h.recoveryDelta)
                caption = h.label + (clear.count > 1 ? ", y \(clear.count - 1) hábitos más con efecto claro" : "")
            } else if !r.habits.isEmpty {
                value = "Sin efecto claro"
                caption = "Ningún hábito de tu diario cambia tu Recarga de forma clara."
            } else {
                value = "Pronto"
                caption = "Registra el diario unos días."
            }
            out.append(IntelArea(section: s.title, title: "Lo que más te afecta", value: value, caption: caption))
        }
        return out
    }

    static func headline(_ m: MetricResult) -> String {
        guard let v = m.value else { return "–" }
        if m.unit == "noches" && v < 1 { return "< 1 noche" }
        let unit = m.unit.count <= 8 ? " " + m.unit : ""
        return MetricFormat.value(v) + unit
    }

    static func lockedText(_ s: IntelligenceReport.Section) -> String {
        "\(s.metrics.filter { !$0.isLocked }.count) de \(s.metrics.count) análisis listos"
    }
}

// MARK: - 03 Tu estado

struct IntelTodayView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let d = model.today ?? model.days.last(where: { $0.recovery != nil })
        DSScreen("Tu estado", subtitle: d.map { SaludDates.long($0.day) }, back: "Análisis") {
            if let d { summary(d) }
            if let d { SaludWaterfall(day: d) }
            if let r = model.intelligence {
                coherence(r)
                let metrics = r.sections.first { $0.title == "Hoy" }?.metrics.filter { $0.id != "coherence" } ?? []
                let ready = metrics.filter { !$0.isLocked }
                if !ready.isEmpty {
                    DSSectionHeader("Más de hoy")
                    ForEach(ready) { SaludMetricCard(metric: $0) }
                }
                SaludLockedCard(metrics: metrics.filter(\.isLocked))
            }
            SaludFootnote("Calculado solo con tus datos y comparado solo contigo.")
        }
    }

    private func summary(_ d: DaySummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Hoy, en resumen").dsFont(15, .semibold).foregroundStyle(DS.t2)
            HStack(spacing: 0) {
                big(Fmt.int(d.recovery), "Recarga", first: true)
                big(Fmt.one(model.liveDayStrain ?? d.strain), "Esfuerzo")
                big(Fmt.hmm(d.sleepMinutes), "Sueño")
            }
            if d.recovery != nil {
                let a = model.coachAdvice(for: d)
                DSDivider()
                VStack(alignment: .leading, spacing: 3) {
                    Text(a.headline).dsFont(16).foregroundStyle(DS.t1).fixedSize(horizontal: false, vertical: true)
                    Text("Esfuerzo recomendado hoy: \(Int(a.strainTarget.lowerBound))–\(Int(a.strainTarget.upperBound))").dsFont(14).foregroundStyle(DS.t2)
                }
            }
        }
        .dsCard(padding: 16)
    }

    private func big(_ v: String, _ k: String, first: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(v).dsFont(28, .semibold).foregroundStyle(DS.t1)
            Text(k).dsFont(13).foregroundStyle(DS.t2)
        }
        .padding(.leading, first ? 0 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .leading) { if !first { Rectangle().fill(DS.sep).frame(width: 0.5) } }
    }

    @ViewBuilder
    private func coherence(_ r: IntelligenceReport) -> some View {
        if let p = r.lastNight?.point ?? r.deviation.last {
            NavigationLink(value: Route.metric(.intel("coherence"))) { DSSectionHeader("Coherencia de anoche", chevron: true) }.buttonStyle(.plain)
            NavigationLink(value: Route.metric(.intel("coherence"))) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        HoyValue(value: "\(Int(p.coherence.rounded()))", unit: "/ 100", size: 30)
                        SaludDotWord(text: SaludIntel.coherenceWord(p.coherence) + " para ti", color: SaludIntel.coherenceInk(p.coherence), size: 14)
                    }
                    Spacer()
                    Text("frente a tus\n\(p.baselineNights) noches anteriores").dsFont(13).foregroundStyle(DS.t3).multilineTextAlignment(.trailing)
                }
                .dsCard(padding: 16)
            }
            .buttonStyle(.plain)
        }
    }
}

/// «Por qué este 67»: from a normal day for you, factor by factor (`RecoveryWaterfall`).
struct SaludWaterfall: View {
    let day: DaySummary

    var body: some View {
        let steps = RecoveryWaterfall.steps(day.contributors)
        if let score = day.recovery, !steps.isEmpty {
            DSSectionHeader("Por qué este \(Int(score))", note: "desde un día normal")
            VStack(spacing: 0) {
                row("Día normal", from: 0, to: RecoveryWaterfall.neutral, color: DS.fill2, value: "\(Int(RecoveryWaterfall.neutral))", valueColor: DS.t1)
                ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                    let from = i == 0 ? RecoveryWaterfall.neutral : steps[i - 1].total
                    row(s.label, from: from, to: s.total, color: s.points >= 0 ? DS.buena : DS.baja,
                        value: SaludFmt.points(s.points), valueColor: s.points >= 0 ? DSLevel.buena.ink : DSLevel.baja.ink)
                }
                row("Hoy", from: 0, to: steps.last?.total ?? score, color: DS.recarga, value: "\(Int(score))", valueColor: DS.t1, bold: true)
            }
            .dsCard(padding: 16)
        }
    }

    private func row(_ label: String, from: Double, to: Double, color: Color, value: String, valueColor: Color, bold: Bool = false) -> some View {
        HStack(spacing: 10) {
            Text(label).dsFont(15, bold ? .semibold : .regular).foregroundStyle(bold ? DS.t1 : DS.t2).lineLimit(1).minimumScaleFactor(0.75)
                .frame(width: 132, alignment: .leading)
            GeometryReader { g in
                let w = g.size.width
                let a = CGFloat(min(from, to) / 100) * w, b = CGFloat(max(from, to) / 100) * w
                RoundedRectangle(cornerRadius: 3).fill(color).frame(width: max(5, b - a), height: 12).offset(x: a)
                    .frame(maxHeight: .infinity)
            }
            Text(value).dsFont(15, .semibold).foregroundStyle(valueColor).frame(width: 36, alignment: .trailing)
        }
        .frame(height: 34)
    }
}

// MARK: - 06 / 07 sections

struct IntelSectionView: View {
    @EnvironmentObject var model: AppModel
    let title: String

    var body: some View {
        let r = model.intelligence
        let section = r?.sections.first { $0.title == title }
        DSScreen(title, subtitle: Self.subtitle(title), back: "Análisis") {
            if let r, let section {
                switch title {
                case "Respuesta a la carga": load(r, section)
                case "Sueño y ritmo": rhythm(section)
                default: habits(r, section)
                }
            } else {
                DSEmptyState(icon: "sparkles", title: "Calculando", message: "Tu análisis aparece en unos segundos.")
            }
        }
    }

    static func subtitle(_ t: String) -> String? {
        switch t {
        case "Respuesta a la carga": return "Tras un día exigente"
        case "Sueño y ritmo": return "Horarios y regularidad"
        case "Hábitos y predicción": return "Tu diario y tu Recarga"
        default: return nil
        }
    }

    @ViewBuilder
    private func list(_ metrics: [MetricResult]) -> some View {
        let ready = metrics.filter { !$0.isLocked }
        if !ready.isEmpty {
            DSSectionHeader("Métricas")
            ForEach(ready) { SaludMetricCard(metric: $0) }
        }
        SaludLockedCard(metrics: metrics.filter(\.isLocked))
    }

    @ViewBuilder
    private func load(_ r: IntelligenceReport, _ s: IntelligenceReport.Section) -> some View {
        let m = r.metric("recoveryVelocity")
        let events = IntelLoadPatternCard.events(r)
        if let m, m.isAvailable, let med = m.value {
            NavigationLink(value: Route.metric(.intel(m.id))) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(m.name).dsFont(15, .semibold).foregroundStyle(DS.t2)
                        Spacer()
                        DSChevron()
                    }
                    HoyValue(value: MetricFormat.value(med), unit: m.unit, size: 30)
                    SaludDotWord(text: "Confianza \(m.confidence.label)", color: SaludConfidence.color(m), size: 14)
                    if events.count >= 3 { SaludLoadChart(events: events, median: med).padding(.top, 8) }
                }
                .dsCard(padding: 16)
            }
            .buttonStyle(.plain)
        }
        if !r.fingerprints.isEmpty {
            DSSectionHeader("Tu huella de respuesta", note: "medianas")
            VStack(spacing: 0) {
                ForEach(Array(r.fingerprints.enumerated()), id: \.element.id) { i, f in
                    if i > 0 { DSDivider().padding(.vertical, 10) }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(f.sport) · \(f.intensity)").dsFont(16, .semibold).foregroundStyle(DS.t1)
                            Spacer()
                            Text("\(f.count) sesiones").dsFont(13).foregroundStyle(DS.t3)
                        }
                        DSStatStrip(stats: [
                            DSStat(label: "Recuperas", value: f.recoveryNights.map { Fmt.dec($0) } ?? "–", unit: f.recoveryNights == nil ? "" : "noches"),
                            DSStat(label: "VFC", value: f.hrvChangePct.map { SaludFmt.pct($0) } ?? "–"),
                            DSStat(label: "FC reposo", value: f.rhrChange.map { abs($0) < 0.5 ? "0" : SaludFmt.points($0) } ?? "–"),
                            DSStat(label: "Coste", value: Fmt.dec(f.cost)),
                        ])
                    }
                }
            }
            .dsCard(padding: 16)
        }
        list(s.metrics.filter { $0.id != "recoveryVelocity" })
    }

    @ViewBuilder
    private func rhythm(_ s: IntelligenceReport.Section) -> some View {
        let nights = IntelSchedulePatternCard.nights(model.days)
        if nights.count >= 5, let bed = Stats.median(nights.map(\.1)), let wake = Stats.median(nights.map(\.2)) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Tu horario de sueño").dsFont(15, .semibold).foregroundStyle(DS.t2)
                    Spacer()
                    Text("últimas \(nights.count) noches").dsFont(13).foregroundStyle(DS.t3)
                }
                SaludScheduleChart(nights: nights, bed: bed, wake: wake)
                DSDivider()
                DSStatStrip(stats: [DSStat(label: "Te acuestas", value: IntelSchedulePatternCard.clock(bed)),
                                    DSStat(label: "Te levantas", value: IntelSchedulePatternCard.clock(wake))]
                            + (Self.weekendShift(model.days).map { [DSStat(label: "Fin de semana", value: $0)] } ?? []))
            }
            .dsCard(padding: 16)
        }
        list(s.metrics)
    }

    /// How much later you get up at the weekend than on weekdays (median of the last 28 nights), when both have ≥ 3.
    static func weekendShift(_ days: [DaySummary]) -> String? {
        var weekend: [Double] = [], week: [Double] = []
        for d in days.suffix(28) {
            guard let end = d.sleepEnd else { continue }
            let wd = Calendar.current.component(.weekday, from: Date(timeIntervalSince1970: TimeInterval(end)))
            let h = IntelSchedulePatternCard.hours(end)
            if wd == 1 || wd == 7 { weekend.append(h) } else { week.append(h) }
        }
        guard weekend.count >= 3, week.count >= 3, let a = Stats.median(weekend), let b = Stats.median(week) else { return nil }
        let m = (a - b) * 60
        guard abs(m) >= 5 else { return "igual" }
        return (m >= 0 ? "+" : "−") + DSFmt.duration(abs(m))
    }

    @ViewBuilder
    private func habits(_ r: IntelligenceReport, _ s: IntelligenceReport.Section) -> some View {
        let items = r.habits.sorted { abs($0.recoveryDelta) > abs($1.recoveryDelta) }
        if !items.isEmpty {
            DSSectionHeader("Lo que más te afecta", note: "Recarga del día siguiente")
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, h in
                    if i > 0 { DSDivider() }
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(h.label).dsFont(15).foregroundStyle(DS.t1)
                            Text("\(h.withCount) días con · \(h.withoutCount) sin").dsFont(12.5).foregroundStyle(DS.t3)
                        }
                        Spacer()
                        Text(h.isClear ? SaludFmt.points(h.recoveryDelta) : "no claro").dsFont(15, .semibold)
                            .foregroundStyle(!h.isClear ? DS.t3 : (h.recoveryDelta >= 0 ? DSLevel.buena.ink : DSLevel.baja.ink))
                    }
                    .frame(minHeight: 52)
                }
            }
            .dsCard(padding: 14)
        }
        DSGroup {
            RouteLink(.salud(.comportamientos)) {
                SaludLinkRow(icon: "chart.bar.xaxis", title: "Comportamientos", subtitle: "Qué ayuda y qué afecta a tu Recarga")
            }
        }
        list(s.metrics)
    }
}

// MARK: - 08 Todas las métricas

struct IntelMoreView: View {
    @EnvironmentObject var model: AppModel
    @State private var exportURL: URL?

    var body: some View {
        DSScreen("Todas las métricas", back: "Análisis") {
            if let r = model.intelligence {
                let all = r.sections.flatMap(\.metrics)
                let ready = all.filter { !$0.isLocked }.count
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(ready)").dsFont(32, .semibold).foregroundStyle(DS.t1)
                        Text("de \(all.count) listos").dsFont(16).foregroundStyle(DS.t2)
                    }
                    Text("Cada análisis se activa cuando hay datos para que sea fiable").dsFont(14).foregroundStyle(DS.t2)
                    SaludProgress(value: Double(ready) / Double(max(all.count, 1)), color: DS.t1).padding(.top, 4)
                }
                .dsCard(padding: 16)
                DSSectionHeader("Por área")
                let point = r.lastNight?.point ?? r.deviation.last
                DSGroup {
                    RouteLink(.salud(.tuEstado)) {
                        SaludLinkRow(icon: "sun.max", title: "Tu estado", subtitle: "Coherencia, deuda fisiológica, previsión y coste cardíaco",
                                     value: point.map { SaludIntel.coherenceWord($0.coherence) } ?? "Pronto")
                    }
                    ForEach(IntelArea.rows(r)) { a in
                        if let route = SaludIntel.route(section: a.section) {
                            RouteLink(route) {
                                SaludLinkRow(icon: a.section == "Sueño y ritmo" ? "moon.stars" : (a.section == "Respuesta a la carga" ? "figure.run" : "checklist"),
                                             title: a.title, subtitle: a.caption, value: a.value)
                            }
                        }
                    }
                }
                DSGroup {
                    RouteLink(.salud(.comportamientos)) {
                        SaludLinkRow(icon: "chart.bar.xaxis", title: "Comportamientos", subtitle: "Qué ayuda y qué afecta a tu Recarga")
                    }
                }
                let locked = all.filter(\.isLocked).sorted { p($0) > p($1) }
                if !locked.isEmpty {
                    DSSectionHeader("Por desbloquear")
                    SaludLockedCard(metrics: Array(locked.prefix(8)), title: "Lo que llevas")
                }
                DSSectionHeader("Tus datos")
                DSGroup {
                    if let url = exportURL {
                        ShareLink(item: url) { DSRow(icon: "square.and.arrow.up", label: "Compartir el análisis", subtitle: "CSV listo") }
                            .buttonStyle(.plain)
                    } else {
                        Button { exportURL = model.exportIntelligence() } label: {
                            DSRow(icon: "square.and.arrow.up", label: "Exportar el análisis", subtitle: "CSV con cada métrica y su fórmula")
                        }
                        .buttonStyle(.plain)
                    }
                }
                SaludFootnote("Asociaciones, no causas, y no es un diagnóstico. Sin datos suficientes, se dice en vez de inventar un valor.")
            } else {
                DSEmptyState(icon: "sparkles", title: "Calculando", message: "Tu análisis aparece en unos segundos.")
            }
        }
    }

    private func p(_ m: MetricResult) -> Double { m.unlock.map { Double($0.have) / Double(max($0.need, 1)) } ?? 0 }
}
