import SwiftUI
import PulsoStore
import PulsoAnalytics

// Studio D-salud 22 (ritmo de envejecimiento) and 23 (each habit of Edad Pulso), on the DS metric template. The weekly
// history is Edad Pulso recomputed as of each of the last 26 Mondays (as `AppModel.refreshPulsoAge` does for the trend).

/// Edad Pulso as of each of the last 26 Mondays (oldest first).
@MainActor
final class SaludAgeHistory: ObservableObject {
    @Published var weeks: [(day: String, result: PulsoAge.Result)] = []

    func load(_ model: AppModel) async {
        guard weeks.isEmpty else { return }
        let days = model.days, profile = model.profile
        let monday = AppModel.weekStart(model.currentDayKey)
        let now = Int(Date().timeIntervalSince1970)
        let workouts = (try? model.db.workouts(from: now - 400 * 86400, to: now + 86400)) ?? []
        let out = await Task.detached(priority: .userInitiated) { () -> [(day: String, result: PulsoAge.Result)] in
            (0..<26).reversed().map { w in
                let end = DayKey.shift(monday, days: -7 * w)
                return (end, PulsoAge.compute(days: days.filter { $0.day <= end }, profile: profile, today: end, workouts: workouts))
            }
        }.value
        weeks = out
    }

    func series(_ value: (PulsoAge.Result) -> Double?) -> [DSPeriod: [DSPoint]] {
        let pts = weeks.compactMap { w in value(w.result).flatMap { v in DayKey.date(w.day).map { DSPoint(date: $0, value: v) } } }
        let cut = Date().addingTimeInterval(-31 * 86400)
        return [.halfYear: pts, .month: pts.filter { $0.date >= cut }]
    }
}

/// 22: «Ritmo de envejecimiento».
struct SaludPaceView: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var history = SaludAgeHistory()

    var body: some View {
        DSMetricDetail(spec: spec)
            .task { await history.load(model) }
    }

    private var spec: DSMetricSpec {
        let r = model.pulsoAge ?? PulsoAge.compute(days: [], profile: model.profile, today: AppModel.weekStart(model.currentDayKey))
        var s = DSMetricSpec(title: "Ritmo de envejecimiento", value: r.pace.map { ($0 < 0 ? "−" : "") + Fmt.dec(abs($0)) } ?? "–",
                             unit: r.pace == nil ? "" : "x")
        s.subtitle = "Edad Pulso · cada lunes"
        s.back = "Salud"
        s.color = DS.bien
        if let p = r.pace {
            s.level = p < 0.95 ? .excelente : (p <= 1.05 ? .buena : .justa)
            s.levelText = p < 0.95 ? "Más lento que el calendario" : (p <= 1.05 ? "Al ritmo del calendario" : "Más rápido que el calendario")
            s.rangeBar = DSRangeBar(stretches: [.init(to: 0.5, color: DS.cons.opacity(0.6)), .init(to: 1, color: DS.fill2)],
                                    marker: (min(max(p, -1), 3) + 1) / 4,
                                    labels: [(0.02, "−1x"), (0.25, "0x"), (0.5, "1x"), (0.75, "2x"), (0.97, "3x")])
        } else {
            s.message = "Necesita al menos tres semanas de datos para comparar tu último mes con tus 6 meses."
        }
        s.side = [("Calendario", "1,0x")] + (r.recentAge.map { [("Último mes", Fmt.dec($0))] } ?? [])
        s.periods = [.month, .halfYear]
        s.initialPeriod = .halfYear
        s.series = history.series { $0.pace }
        s.format = { ($0 < 0 ? "−" : "") + Fmt.dec(abs($0)) + "x" }
        s.unitWord = "semanas"
        s.endLabel = "Este lunes"
        s.factorsTitle = "Qué lo mueve"
        s.factorsNote = "último mes frente a 6 meses"
        s.factorsAxis = ("Lo acelera", "Lo frena")
        s.factors = r.items.compactMap { it -> DSFactor? in
            guard let y = it.years, let ry = it.recentYears else { return nil }
            let d = y - ry // positive: the last month is better than your 6 months → slows the pace
            let a = abs(d)
            return DSFactor(icon: SaludHabits.icon(it.key), iconColor: SaludHabits.color(it.key), title: SaludHabits.name(it.key),
                            subtitle: it.recent.map { _ in SaludHabits.recentText(it) }, effect: max(-1, min(1, d / 0.6)),
                            word: a >= 0.4 ? "Fuerte" : (a >= 0.15 ? "Moderado" : (a >= 0.05 ? "Débil" : "Nada")))
        }
        .sorted { abs($0.effect) > abs($1.effect) }
        s.whatIs = "Proyecta tu Edad Pulso dentro de 6 meses si mantienes tu último mes. 1x es el ritmo del calendario: por debajo, envejeces más despacio que él."
        s.footnote = "Necesita al menos tres semanas de datos."
        return s
    }
}

/// 23: one habit of Edad Pulso (`PulsoAge.Item.key`).
struct SaludHabitView: View {
    @EnvironmentObject var model: AppModel
    let key: String
    @StateObject private var history = SaludAgeHistory()

    var body: some View {
        let r = model.pulsoAge ?? PulsoAge.compute(days: [], profile: model.profile, today: AppModel.weekStart(model.currentDayKey))
        if let item = r.items.first(where: { $0.key == key }) {
            DSMetricDetail(spec: spec(item, items: r.items)) {
                if let m = SaludHabits.trend(key) {
                    DSGroup {
                        SaludTrendLink(metric: m) {
                            SaludLinkRow(icon: "chart.xyaxis.line", title: "Ver tendencia",
                                         subtitle: "\(m.title) en \(["sleepHours", "regularity"].contains(key) ? "Sueño" : (key == "rhr" ? "Hoy" : "Actividad"))")
                        }
                    }
                }
            }
            .task { await history.load(model) }
        } else {
            DSScreen(SaludHabits.name(key), back: "Salud") {
                DSEmptyState(icon: "hourglass", title: "Sin datos todavía", message: "Este hábito aparece con unas semanas de datos.")
            }
        }
    }

    private func spec(_ item: PulsoAge.Item, items: [PulsoAge.Item]) -> DSMetricSpec {
        let y = item.counted ? item.years : nil
        var s = DSMetricSpec(title: SaludHabits.name(key), value: y.map { SaludFmt.years($0) } ?? "–", unit: y == nil ? "" : "años")
        s.subtitle = "Edad Pulso · \(item.group == "Fitness" ? "Forma física" : item.group)"
        s.back = "Salud"
        s.color = SaludHabits.color(key)
        if !item.counted {
            s.levelText = SaludHabits.subtitle(item, items: items)
            s.level = .buena
        } else if let y {
            s.level = y <= 0.05 ? .buena : .justa
            s.levelText = abs(y) < 0.05 ? "No suma ni quita" : (y < 0 ? "Te quita años" : "Te suma años")
        }
        s.side = [("6 meses", SaludHabits.value(item, item.longTerm)), ("Último mes", SaludHabits.value(item, item.recent))]
        if let pos = item.position(item.longTerm) {
            let n = item.neutralPosition
            s.rangeTitle = SaludHabits.scaleTitle(key)
            s.rangeBar = DSRangeBar(stretches: [.init(to: max(n, 0.02), color: DS.justa.opacity(0.7)), .init(to: 1, color: DS.buena.opacity(0.8))],
                                    marker: pos,
                                    labels: [(0.04, SaludHabits.scale(item, item.poor)), (min(max(n, 0.2), 0.8), "\(SaludHabits.scale(item, item.neutral)) · neutro"),
                                             (0.95, SaludHabits.scale(item, item.optimal))])
        }
        s.periods = [.month, .halfYear]
        s.initialPeriod = .halfYear
        s.series = history.series { r in r.items.first { $0.key == key }?.recent }
        s.mean = item.neutral
        s.format = { SaludHabits.scale(item, $0) }
        s.unitWord = "semanas"
        s.endLabel = "Esta semana"
        s.whatIs = SaludHabits.advice(key)
        s.footnote = "Basado en: \(item.source)."
        return s
    }
}

extension SaludHabits {
    static func recentText(_ item: PulsoAge.Item) -> String {
        let v = value(item, item.recent)
        switch item.key {
        case "sleepHours", "regularity", "rhr": return v + " de media"
        case "steps": return v + " al día"
        case "vo2max": return v
        default: return v + " a la semana"
        }
    }

    /// Short label for a point of the scale ("5 h", "40 %", "7 000").
    static func scale(_ item: PulsoAge.Item, _ v: Double) -> String {
        switch item.unit {
        case "h": return DSFmt.duration(v)
        case "%": return "\(Int(v.rounded())) %"
        case "pasos": return DSFmt.thousands(v)
        case "lpm": return "\(Int(v.rounded()))"
        default: return Fmt.dec(v)
        }
    }

    static func scaleTitle(_ key: String) -> String {
        switch key {
        case "zonesLight": return "Por semana, en zonas 1-3"
        case "zonesHard": return "Por semana, en zonas 4-5"
        case "strength": return "Por semana, de fuerza"
        case "steps": return "Pasos al día"
        case "sleepHours": return "Horas de sueño por noche"
        case "regularity": return "Regularidad del sueño"
        case "vo2max": return "VO₂ máx frente a tu edad y sexo"
        default: return "FC en reposo"
        }
    }

    static func advice(_ key: String) -> String {
        switch key {
        case "sleepHours": return "Lo mejor son 7-8 horas. Cada hora por debajo de 7 sube el riesgo un 6 %; dormir 9 horas o más también lo sube."
        case "regularity": return "Acostarte y levantarte a horas parecidas, también el fin de semana. La regularidad predice la salud a largo plazo incluso más que las horas."
        case "zonesLight": return "Se recomiendan 150 minutos por semana de actividad moderada (zonas 1-3); hasta unos 600 el beneficio sigue creciendo. Solo cuenta dentro de actividades, y el aeróbico suma una vez: el mejor de pasos, zonas 1-3 o zonas 4-5."
        case "zonesHard": return "75 minutos por semana de actividad intensa (zonas 4-5) equivalen a 150 moderados. Con unos 15 minutos ya se nota. El aeróbico suma una vez: el mejor de pasos, zonas 1-3 o zonas 4-5."
        case "steps": return "El beneficio crece hasta unos 7.000 pasos al día; a partir de ahí añade poco. El aeróbico suma una vez: el mejor de pasos, zonas 1-3 o zonas 4-5."
        case "strength": return "Lo ideal son 30-60 minutos por semana de fuerza (dos sesiones). Mucho más no añade beneficio."
        case "vo2max": return "Comparado con la media de tu edad y sexo. Sube con entrenos aeróbicos e intervalos; es lo que más predice salud a largo plazo."
        default: return "Un pulso en reposo más bajo suele indicar mejor forma. Baja con ejercicio aeróbico, buen sueño y menos alcohol."
        }
    }
}

// MARK: - 17 Informe de salud

/// Preview of the printable report (the real pages, small), what it includes, and share.
struct SaludHealthReportView: View {
    @EnvironmentObject var model: AppModel
    @State private var report: HealthReport.Report?
    @State private var url: URL?
    @State private var page: Int? = 0

    var body: some View {
        DSScreen("Informe de salud", back: "Salud") {
            if let report {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(Array(HealthReportPage.Kind.allCases.enumerated()), id: \.offset) { i, k in
                            HealthReportPage(report: report, profile: model.profile, kind: k)
                                .frame(width: HealthReportPDF.page.width, height: HealthReportPDF.page.height)
                                .background(Color.white)
                                .environment(\.colorScheme, .light)
                                .scaleEffect(0.47, anchor: .topLeading)
                                .frame(width: HealthReportPDF.page.width * 0.47, height: HealthReportPDF.page.height * 0.47, alignment: .topLeading)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .id(i)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $page)
                HStack(spacing: 8) {
                    ForEach(0..<HealthReportPage.Kind.allCases.count, id: \.self) { i in
                        Circle().fill(i == (page ?? 0) ? DS.t1 : DS.fill2).frame(width: 7, height: 7)
                    }
                }
                .frame(maxWidth: .infinity)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 300)
            }
            DSSectionHeader("Qué incluye", note: "4 páginas A4")
            DSGroup {
                DSRow(label: "Resumen de 30 días", subtitle: "Cada constante con tu rango de 6 meses").dsRowInset(14)
                DSRow(label: "Respiración, FC en reposo y VFC", subtitle: "Noche a noche, 30 días").dsRowInset(14)
                DSRow(label: "Sueño y actividad aeróbica", subtitle: "Horas, siestas y minutos en zonas altas").dsRowInset(14)
                DSRow(label: "Medias por mes", subtitle: "180 días y tus actividades más registradas").dsRowInset(14)
            }
            if let url {
                ShareLink(item: url) { Label("Compartir PDF", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }
                    .buttonStyle(DSButtonStyle(tint: DS.cor, fullWidth: true))
            } else {
                Button {
                    if let report { url = HealthReportPDF.render(report, profile: model.profile) }
                } label: { Label("Crear PDF", systemImage: "doc.text").frame(maxWidth: .infinity) }
                    .buttonStyle(DSButtonStyle(tint: DS.cor, fullWidth: true))
                    .disabled(report == nil)
            }
            SaludFootnote("Para tu médico, especialista o entrenador. Pulso no es un dispositivo médico.")
        }
        .task { if report == nil { report = model.healthReport() } }
    }
}
