import SwiftUI
import PulsoStore
import PulsoAnalytics
import PulsoIntelligence
import PulsoECG

/// Tab «Salud» (studio D-salud 01): Edad Pulso and its pace, Análisis in three lines, the health monitor of last night,
/// what adds and takes years, heart (ECG, blood pressure) and more. Only real data: a block without data is left out.
struct HealthView: View {
    @EnvironmentObject var model: AppModel
    @State private var behaviors: Behaviors.Report?

    var body: some View {
        let result = model.pulsoAge ?? PulsoAge.compute(days: [], profile: model.profile, today: AppModel.weekStart(model.currentDayKey))
        DSTabScreen(spacing: DS.stack) {
            header
        } content: {
            ageSection(result)
            analisis
            monitor
            habits(result)
            heart
            more
            SaludFootnote("La Edad Pulso es una estimación calculada en tu iPhone. Pulso no es un dispositivo médico.")
        }
        .task(id: model.intelligence?.generated) { behaviors = model.behaviorReport() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(SaludDates.today(model.currentDayKey)).dsFont(14, .medium).foregroundStyle(DS.t2)
                Spacer()
                if let b = model.battery {
                    RouteLink(.metric(.bateria)) {
                        HStack(spacing: 4) {
                            Image(systemName: "applewatch").font(.system(size: 12))
                            Text("\(Int(b.rounded())) %").dsFont(14, .medium)
                        }
                        .foregroundStyle(DS.t2)
                    }
                }
            }
            DSLargeTitle("Salud")
        }
        .padding(.top, 6)
    }

    // MARK: Edad Pulso

    @ViewBuilder
    private func ageSection(_ r: PulsoAge.Result) -> some View {
        NavigationLink(value: Route.metric(.edadPulso)) { DSSectionHeader("Edad Pulso", chevron: true) }.buttonStyle(.plain)
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(value: Route.metric(.edadPulso)) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        HoyValue(value: r.pulsoAge.map { Fmt.dec($0) } ?? "–", unit: r.pulsoAge == nil ? "" : "años", size: 40)
                        Spacer()
                        Text("Se actualiza cada lunes").dsFont(12.5).foregroundStyle(DS.t3)
                    }
                    if let d = r.difference {
                        HStack(spacing: 5) {
                            Image(systemName: d <= 0 ? "arrowtriangle.down.fill" : "arrowtriangle.up.fill").font(.system(size: 8))
                            Text(abs(d) < 0.05 ? "Como tu edad real" : "\(Fmt.dec(abs(d))) años más \(d < 0 ? "joven" : "mayor")")
                                .dsFont(15, .medium)
                        }
                        .foregroundStyle(d <= 0 ? DS.cons : DSLevel.justa.ink)
                        SaludAgeScale(pulso: r.pulsoAge ?? r.age, real: r.age)
                    } else {
                        Text("Hacen falta unas semanas de datos para calcularla.").dsFont(14).foregroundStyle(DS.t2)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            DSDivider()
            NavigationLink(value: Route.metric(.ritmoEnvejecimiento)) {
                HStack(spacing: 10) {
                    Image(systemName: "tortoise.fill").font(.system(size: 14)).foregroundStyle(DS.t2)
                    Text("Ritmo de envejecimiento").dsFont(16).foregroundStyle(DS.t1)
                    Spacer()
                    Text(r.pace.map { SaludFmt.pace($0) } ?? "Pronto").dsFont(18, .semibold)
                        .foregroundStyle(r.pace.map { $0 < 1 ? DS.cons : DSLevel.justa.ink } ?? DS.t3)
                    DSChevron()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .dsCard(padding: 16)
    }

    // MARK: Análisis

    @ViewBuilder
    private var analisis: some View {
        NavigationLink(value: Route.salud(.analisis)) { DSSectionHeader("Análisis", chevron: true) }.buttonStyle(.plain)
        let r = model.intelligence
        let point = r?.lastNight?.point ?? r?.deviation.last
        let outlook = r?.outlook
        let finding = behaviors.flatMap { IntelDiscoveries.findings($0).first }
        RouteLink(.salud(.analisis)) {
            VStack(spacing: 0) {
                if let p = point {
                    line("Anoche") { SaludDotWord(text: IntelNightCard.verdict(p.coherence), color: SaludIntel.coherenceInk(p.coherence)) }
                }
                if let o = outlook {
                    if point != nil { DSDivider() }
                    line("Mañana") {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(Int(o.model.forecast(o.todayInputs).value.rounded()))").dsFont(18, .semibold).foregroundStyle(DS.t1)
                            Text("Recarga prevista").dsFont(14).foregroundStyle(DS.t2)
                        }
                    }
                }
                if let f = finding, let p = f.impactPct {
                    if point != nil || outlook != nil { DSDivider() }
                    line("Descubrimiento") {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(f.label).dsFont(14).foregroundStyle(DS.t1).lineLimit(1)
                            Text(SaludFmt.pct(p)).dsFont(18, .semibold).foregroundStyle(p >= 0 ? DSLevel.buena.ink : DSLevel.baja.ink)
                        }
                    }
                }
                if point == nil && outlook == nil && finding == nil {
                    line("Anoche") { Text(r == nil ? "Calculando…" : "Aún aprendiendo tu patrón").dsFont(15).foregroundStyle(DS.t2) }
                }
            }
            .dsCard(padding: 0)
        }
    }

    private func line<V: View>(_ title: String, @ViewBuilder value: () -> V) -> some View {
        HStack {
            Text(title).dsFont(14).foregroundStyle(DS.t2)
            Spacer(minLength: 10)
            value()
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
    }

    // MARK: Monitor

    @ViewBuilder
    private var monitor: some View {
        let all = model.vitalReadings()
        let readings = HoyMonitor.order.compactMap { id in all.first { $0.id == id } }
        let stress = model.selected?.stressPoints.last?.v
        if !readings.isEmpty {
            let off = readings.filter { $0.level == .orange || $0.level == .red }
            NavigationLink(value: Route.hoy(.monitor)) {
                DSSectionHeader("Monitor de salud", chevron: true) {
                    if readings.allSatisfy({ $0.level == .none }) {
                        Text("Calibrando").dsFont(13, .semibold).foregroundStyle(DS.t3)
                    } else if off.isEmpty {
                        SaludDotWord(text: "Todo en rango", color: DSLevel.buena.ink, size: 13)
                    } else {
                        SaludDotWord(text: "\(off.count) fuera de rango", color: DSLevel.justa.ink, size: 13)
                    }
                }
            }
            .buttonStyle(.plain)
            VStack(spacing: 0) {
                ForEach(readings) { r in
                    NavigationLink(value: Route.metric(SaludVitals.kind(r.id))) { SaludVitalRow(reading: r) }.buttonStyle(.plain)
                    DSDivider(inset: 48)
                }
                if let s = stress {
                    NavigationLink(value: Route.metric(.estres)) { SaludStressRow(value: s) }.buttonStyle(.plain)
                    DSDivider(inset: 14)
                }
                HStack {
                    Text("\(readings.first?.when ?? "Anoche"), frente a tu normal")
                    Spacer()
                    if let ts = model.lastSync.map({ Int($0.timeIntervalSince1970) }) { Text("sync \(Fmt.time(ts))") }
                }
                .dsFont(12.5).foregroundStyle(DS.t3)
                .padding(.horizontal, 14).padding(.vertical, 12)
            }
            .dsCard(padding: 0)
        }
    }

    // MARK: Habits

    @ViewBuilder
    private func habits(_ r: PulsoAge.Result) -> some View {
        let items = r.items.filter { $0.years != nil || $0.longTerm != nil }
        if !items.isEmpty {
            DSSectionHeader("Qué te suma y te quita años")
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    SaludLegend(mark: .dot(DSLevel.buena.mark), text: "Te quita años")
                    SaludLegend(mark: .dot(DSLevel.justa.mark), text: "Te suma años")
                    Spacer()
                    Text("6 meses").dsFont(12.5).foregroundStyle(DS.t3)
                }
                .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 4)
                ForEach(["Sueño", "Esfuerzo", "Fitness"], id: \.self) { g in
                    let inGroup = items.filter { $0.group == g }
                    if !inGroup.isEmpty {
                        Text(g == "Fitness" ? "Forma física" : g).dsFont(13, .semibold).foregroundStyle(DS.t3)
                            .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 2)
                        ForEach(inGroup) { item in
                            NavigationLink(value: Route.metric(.habito(item.key))) { SaludHabitRow(item: item, items: items) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.bottom, 6)
            .dsCard(padding: 0)
        }
    }

    // MARK: Heart and more

    @ViewBuilder
    private var heart: some View {
        DSSectionHeader("Corazón")
        let last = model.ecgRecordings.max { $0.start < $1.start }
        let bp = BloodPressure.average(model.bloodPressure, days: 7)
        DSGroup {
            RouteLink(.salud(.ecg)) {
                SaludLinkRow(icon: "waveform.path.ecg", iconColor: DS.cor, title: "Electrocardiograma",
                             subtitle: last.map { "Último: \(DSFmt.dayMonth(DayKey.string(ts: $0.start))) · \(SaludECG.title($0).lowercased())" }
                                 ?? "Importa del Apple Watch o mira una demostración")
            }
            RouteLink(.salud(.tension)) {
                SaludLinkRow(icon: "gauge.with.needle", iconColor: DS.cor, title: "Tensión arterial",
                             subtitle: bp == nil ? "Apunta las lecturas de tu tensiómetro" : "Media de la semana",
                             value: bp.map { "\($0.systolic)/\($0.diastolic)" })
            }
        }
    }

    @ViewBuilder
    private var more: some View {
        DSSectionHeader("Más")
        DSGroup {
            RouteLink(.salud(.tendencias)) { SaludLinkRow(icon: "chart.xyaxis.line", title: "Tendencias", subtitle: "7 días a 1 año, cualquier métrica") }
            RouteLink(.salud(.comportamientos)) {
                SaludLinkRow(icon: "chart.bar.xaxis", title: "Qué ayuda y qué afecta", subtitle: "Tus comportamientos frente a tu Recarga")
            }
            RouteLink(.metric(.vo2max)) { SaludLinkRow(icon: "lungs.fill", title: "VO₂ máx y nivel cardiovascular", subtitle: "En Actividad") }
            if model.profile.cycleTracking {
                RouteLink(.salud(.ciclo)) { SaludLinkRow(icon: "drop", iconColor: DS.cor, title: "Ciclo menstrual", subtitle: "Fases y próxima regla") }
            }
            RouteLink(.salud(.informeSalud)) { SaludLinkRow(icon: "doc.text", title: "Informe de salud", subtitle: "PDF de 30 y 180 días para tu médico") }
        }
    }
}

/// «Pulso ● ─── | Real»: where your Edad Pulso sits against your real age.
struct SaludAgeScale: View {
    let pulso: Double
    let real: Double

    var body: some View {
        let lo = min(pulso, real) - 4, hi = max(pulso, real) + 4
        let x = { (v: Double) in (v - lo) / (hi - lo) }
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .topLeading) {
                Capsule().fill(DS.fill).frame(height: 4).offset(y: 6)
                Capsule().fill(DS.fill2).frame(width: abs(x(real) - x(pulso)) * w, height: 4)
                    .offset(x: min(x(real), x(pulso)) * w, y: 6)
                Circle().fill(DS.bien).overlay(Circle().stroke(DS.card, lineWidth: 2)).frame(width: 12, height: 12)
                    .offset(x: x(pulso) * w - 6, y: 2)
                Rectangle().fill(DS.t2).frame(width: 1.5, height: 14).offset(x: x(real) * w, y: 1)
                Text("Pulso").dsFont(12, .medium).foregroundStyle(DS.t2).fixedSize()
                    .position(x: x(pulso) * w, y: 26)
                Text("Real \(Fmt.dec(real))").dsFont(12).foregroundStyle(DS.t3).fixedSize()
                    .position(x: x(real) * w, y: 26)
            }
        }
        .frame(height: 34)
        .padding(.horizontal, 8)
        .accessibilityHidden(true)
    }
}

/// One vital of the Salud monitor: icon, name, band with last night's dot, value.
struct SaludVitalRow: View {
    let reading: VitalReading

    var body: some View {
        let r = reading
        let lv = DSLevel(r.level)
        let color = SaludVitals.color(r.id)
        HStack(spacing: 12) {
            Image(systemName: SaludVitals.icon(r.id)).font(.system(size: 15)).foregroundStyle(color).frame(width: 22)
            Text(SaludVitals.name(r.id)).dsFont(16).foregroundStyle(DS.t1).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 6)
            if let outer = r.outer, let range = r.range {
                let lo = outer.lowerBound - (outer.upperBound - outer.lowerBound) * 0.1
                let hi = outer.upperBound + (outer.upperBound - outer.lowerBound) * 0.1
                let p = { (v: Double) in (v - lo) / max(hi - lo, 0.001) }
                SaludBandTrack(band: p(range.lowerBound)...p(range.upperBound), dot: p(r.raw),
                               dotColor: lv.map { $0 == .buena ? color : $0.ink } ?? DS.t2, bandColor: color.opacity(0.28))
                    .frame(width: 74)
            }
            HoyValue(value: r.asDeviation ? r.monitorValue : r.value, unit: r.unit, size: 17,
                     color: lv.map { $0 == .buena ? DS.t1 : $0.ink } ?? DS.t1)
                .frame(minWidth: 70, alignment: .trailing)
            DSChevron()
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 50)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct SaludStressRow: View {
    let value: Double

    var body: some View {
        let lv = DSLevel(stress: value)
        HStack(spacing: 12) {
            Image(systemName: "wind").font(.system(size: 15)).foregroundStyle(DS.bien).frame(width: 22)
            Text("Estrés").dsFont(16).foregroundStyle(DS.t1)
            Spacer(minLength: 6)
            SaludBandTrack(band: 0...(1 / 3), dot: value / 3, dotColor: lv == .buena ? DS.t1 : lv.ink, bandColor: DS.bien.opacity(0.28))
                .frame(width: 74)
            HoyValue(value: Fmt.dec(value), unit: "/ 3", size: 17).frame(minWidth: 70, alignment: .trailing)
            DSChevron()
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 50)
        .contentShape(Rectangle())
    }
}

enum SaludVitals {
    static func kind(_ id: String) -> MetricKind {
        switch id {
        case "hrv": return .hrv
        case "rhr": return .rhr
        case "resp": return .resp
        case "spo2": return .spo2
        default: return .temp
        }
    }

    static func icon(_ id: String) -> String { HoyMonitor.icons[id] ?? "heart.fill" }

    static func color(_ id: String) -> Color { id == "hrv" || id == "rhr" ? DS.cor : DS.cons }

    static func name(_ id: String) -> String {
        switch id {
        case "hrv": return "VFC"
        case "rhr": return "FC en reposo"
        case "resp": return "Respiración"
        case "spo2": return "SpO₂"
        default: return "Temp. piel"
        }
    }
}

/// One habit of Edad Pulso: icon, name, your 6-month value, a small bar (years) and the years.
struct SaludHabitRow: View {
    let item: PulsoAge.Item
    let items: [PulsoAge.Item]

    var body: some View {
        let y = item.counted ? item.years : nil
        HStack(spacing: 12) {
            Image(systemName: SaludHabits.icon(item.key)).font(.system(size: 15)).foregroundStyle(SaludHabits.color(item.key)).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(SaludHabits.name(item.key)).dsFont(16).foregroundStyle(item.counted ? DS.t1 : DS.t2)
                Text(SaludHabits.subtitle(item, items: items)).dsFont(13).foregroundStyle(DS.t2).lineLimit(1)
            }
            Spacer(minLength: 6)
            if let y {
                SaludYearsBar(years: y).frame(width: 64, height: 12)
            }
            Text(y.map { SaludFmt.years($0) } ?? "–").dsFont(16, .semibold)
                .foregroundStyle(y.map { SaludHabits.ink($0) } ?? DS.t3)
                .frame(minWidth: 44, alignment: .trailing)
            DSChevron()
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 58)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Bar from a centre tick: left (green) takes years off, right (amber) adds them. ±2 years fill a side.
struct SaludYearsBar: View {
    let years: Double

    var body: some View {
        GeometryReader { g in
            let half = g.size.width / 2
            let w = half * CGFloat(min(abs(years) / 2, 1))
            ZStack(alignment: .leading) {
                Rectangle().fill(DS.sep).frame(height: 1).frame(maxHeight: .infinity)
                RoundedRectangle(cornerRadius: 2).fill(years < 0 ? DSLevel.buena.mark : DSLevel.justa.mark)
                    .frame(width: max(w, 3), height: 6)
                    .offset(x: years < 0 ? half - w : half)
                Rectangle().fill(DS.t2).frame(width: 1.5, height: 12).offset(x: half - 0.75)
            }
        }
        .accessibilityHidden(true)
    }
}

enum SaludHabits {
    static func name(_ key: String) -> String {
        switch key {
        case "sleepHours": return "Horas de sueño"
        case "regularity": return "Regularidad"
        case "zonesLight": return "Zonas 1-3"
        case "zonesHard": return "Zonas 4-5"
        case "strength": return "Fuerza"
        case "steps": return "Pasos"
        case "vo2max": return "VO₂ máx"
        case "rhr": return "FC en reposo"
        default: return key
        }
    }

    static func icon(_ key: String) -> String {
        switch key {
        case "sleepHours", "regularity": return "moon.fill"
        case "zonesLight", "zonesHard": return "clock"
        case "strength": return "dumbbell.fill"
        case "steps": return "shoeprints.fill"
        case "vo2max": return "lungs.fill"
        default: return "heart.fill"
        }
    }

    static func color(_ key: String) -> Color {
        switch key {
        case "sleepHours", "regularity": return DS.sueno
        case "vo2max", "rhr": return DS.cor
        default: return DS.act
        }
    }

    static func ink(_ years: Double) -> Color {
        abs(years) < 0.05 ? DS.t2 : (years < 0 ? DSLevel.buena.ink : DSLevel.justa.ink)
    }

    /// The habit's value in words ("7 h 05 de media", "2 h 40 a la semana", "9 850 al día").
    static func value(_ item: PulsoAge.Item, _ v: Double?) -> String {
        guard let v else { return "sin datos" }
        switch item.unit {
        case "h": return DSFmt.duration(v)
        case "%": return "\(Int(v.rounded())) %"
        case "pasos": return DSFmt.thousands(v)
        case "lpm": return "\(Int(v.rounded())) lpm"
        default: return "\(Fmt.dec(v)) \(item.unit)"
        }
    }

    static func subtitle(_ item: PulsoAge.Item, items: [PulsoAge.Item]) -> String {
        if !item.counted {
            let best = items.first { $0.counted && ["steps", "zonesLight", "zonesHard"].contains($0.key) }
            return "No suma" + (best.map { " · ya cuenta \(name($0.key))" } ?? "")
        }
        guard let v = item.longTerm else { return "Sin datos de 6 meses" }
        switch item.key {
        case "sleepHours", "regularity", "rhr": return value(item, v) + " de media"
        case "steps": return value(item, v) + " al día"
        case "vo2max": return value(item, v)
        default: return value(item, v) + " a la semana"
        }
    }

    /// Where its trend lives (Actividad or Sueño).
    static func trend(_ key: String) -> TrendMetric? {
        switch key {
        case "sleepHours": return .sleepHours
        case "regularity": return .regularity
        case "zonesLight": return .zonesLight
        case "zonesHard": return .zonesHard
        case "steps": return .steps
        case "vo2max": return .vo2max
        case "rhr": return .rhr
        default: return nil
        }
    }
}

enum SaludDates {
    /// "Lun 16 nov".
    static func today(_ key: String) -> String {
        guard let d = DayKey.date(key) else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "EEE d MMM"
        let s = f.string(from: d).replacingOccurrences(of: ".", with: "")
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    /// "Lunes, 16 nov".
    static func long(_ key: String) -> String {
        guard let d = DayKey.date(key) else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "EEEE, d MMM"
        let s = f.string(from: d).replacingOccurrences(of: ".", with: "")
        return s.prefix(1).uppercased() + s.dropFirst()
    }
}

extension SaludFmt {
    /// "−1,0x".
    static func pace(_ p: Double) -> String { (p < 0 ? "−" : "") + Fmt.dec(abs(p)) + "x" }
}

enum SaludECG {
    static func title(_ r: ECGRecording) -> String {
        if r.source == .simulated { return "Demostración" }
        return (r.rhythm.flatMap(Rhythm.init(rawValue:)) ?? .inconclusive).title
    }
}

struct AgeOrbHero: View {
    let result: PulsoAge.Result

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                ParticleOrb()
                    .frame(width: 250, height: 250)
                VStack(spacing: 4) {
                    Text(result.pulsoAge.map { Fmt.dec($0) } ?? "–")
                        .scaledFont(50, weight: .bold, relativeTo: .largeTitle, maxScale: 1.3)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    Caps("Edad Pulso", size: 13)
                    if let d = result.difference {
                        Text(abs(d) < 0.05 ? "como tu edad real" : "\(Fmt.dec(abs(d))) años \(d > 0 ? "mayor" : "menor")")
                            .scaledFont(17, weight: .semibold, relativeTo: .body)
                            .foregroundStyle(d > 0 ? Theme.worse : Theme.better)
                    } else {
                        Text("Faltan datos").font(.subheadline).foregroundStyle(Theme.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            HStack(spacing: 18) {
                VStack(spacing: 2) {
                    Text("\(Int(result.age))").scaledFont(20, weight: .bold).monospacedDigit().foregroundStyle(.white)
                    Caps("Edad real", size: 10, color: Theme.secondary)
                }
                if let now = result.recentAge {
                    VStack(spacing: 2) {
                        Text(Fmt.dec(now)).scaledFont(20, weight: .bold).monospacedDigit()
                            .foregroundStyle(now < (result.pulsoAge ?? now) ? Theme.better : (now > (result.pulsoAge ?? now) ? Theme.worse : .white))
                        Caps("Con tu último mes", size: 10, color: Theme.secondary)
                    }
                }
            }
            Text("Con tus últimos 6 meses · se actualiza cada lunes")
                .font(.caption)
                .foregroundStyle(Theme.secondary)
        }
        .padding(.vertical, 6)
    }
}

/// Dark sphere with drifting specks and a warm rim.
struct ParticleOrb: View {
    private struct Speck {
        let angle: Double, radius: Double, size: Double, speed: Double, warm: Bool
    }

    private static let specks: [Speck] = {
        var g = SystemRandomNumberGenerator()
        return (0..<140).map { _ in
            let r = sqrt(Double.random(in: 0...1, using: &g))
            return Speck(angle: Double.random(in: 0..<(2 * .pi), using: &g), radius: r, size: Double.random(in: 0.8...2.6, using: &g),
                         speed: Double.random(in: 0.02...0.09, using: &g), warm: r > 0.62 && Bool.random(using: &g))
        }
    }()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            Canvas { gc, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let R = min(size.width, size.height) / 2
                let wobble = { (a: Double) -> Double in 1 + 0.035 * sin(a * 3 + t * 0.6) + 0.025 * sin(a * 5 - t * 0.4) }
                var blob = Path()
                for i in 0...120 {
                    let a = Double(i) / 120 * 2 * .pi
                    let p = CGPoint(x: c.x + cos(a) * R * 0.92 * wobble(a), y: c.y + sin(a) * R * 0.92 * wobble(a))
                    if i == 0 { blob.move(to: p) } else { blob.addLine(to: p) }
                }
                blob.closeSubpath()
                gc.fill(blob, with: .radialGradient(Gradient(colors: [Color.black, Color(red: 0.05, green: 0.06, blue: 0.08),
                                                                      Color(red: 0.55, green: 0.33, blue: 0.12), Color(red: 0.95, green: 0.62, blue: 0.30)]),
                                                    center: CGPoint(x: c.x, y: c.y - R * 0.15), startRadius: 0, endRadius: R))
                gc.stroke(blob, with: .linearGradient(Gradient(colors: [Color(red: 0.55, green: 0.70, blue: 0.95).opacity(0.7), Color.orange.opacity(0.8)]),
                                                      startPoint: CGPoint(x: c.x, y: c.y - R), endPoint: CGPoint(x: c.x, y: c.y + R)), lineWidth: 1.5)
                for s in Self.specks {
                    let a = s.angle + t * s.speed
                    let r = s.radius * R * 0.86
                    let p = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r * 0.96)
                    let rect = CGRect(x: p.x - s.size / 2, y: p.y - s.size / 2, width: s.size, height: s.size)
                    let twinkle = 0.5 + 0.5 * sin(t * 2 + s.angle * 7)
                    gc.fill(Path(ellipseIn: rect), with: .color((s.warm ? Color.orange : Color.white).opacity(0.35 + 0.55 * twinkle)))
                }
            }
        }
        .shadow(color: Color.orange.opacity(0.25), radius: 30)
    }
}

/// Gradient bar from poor (orange) to optimal (green) with ▼ recent and △ six-month markers.
struct HabitRangeBar: View {
    let item: PulsoAge.Item
    let text: String

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .topLeading) {
                HStack(spacing: 3) {
                    ForEach(0..<10, id: \.self) { i in
                        Rectangle().fill(color((Double(i) + 0.5) / 10)).frame(height: 4)
                    }
                }
                .offset(y: 26)
                if let p = item.position(item.longTerm) {
                    VStack(spacing: 2) {
                        Text(text).scaledFont(13, weight: .bold, relativeTo: .caption1).monospacedDigit().foregroundStyle(.white).fixedSize()
                        Image(systemName: "arrowtriangle.down.fill").scaledFont(11, relativeTo: .caption1).foregroundStyle(.white)
                    }
                    .position(x: min(max(p * w, 40), w - 40), y: 12)
                }
                if let p = item.position(item.recent) {
                    Image(systemName: "arrowtriangle.up").scaledFont(11, relativeTo: .caption1).foregroundStyle(Theme.secondary)
                        .position(x: p * w, y: 40)
                }
                // What each end of the scale means: the value that adds years (orange) and the one that takes them off (green).
                HStack {
                    Text(Self.scale(item, item.poor)).foregroundStyle(color(0))
                    Spacer()
                    Text(Self.scale(item, item.optimal)).foregroundStyle(color(1))
                }
                .scaledFont(12, weight: .bold, relativeTo: .caption1)
                .monospacedDigit()
                .padding(.horizontal, 4)
                .offset(y: 50) // under the last-month marker, so they never overlap
            }
        }
    }

    /// Short label for an end of the scale ("5h", "40 %", "16K", "70").
    static func scale(_ item: PulsoAge.Item, _ v: Double) -> String {
        switch item.unit {
        case "h": return v.truncatingRemainder(dividingBy: 60) == 0 ? "\(Int(v / 60))h" : "\(Fmt.hmm(v))h" // minutes
        case "%": return "\(Int(v.rounded())) %"
        case "pasos": return v >= 1000 ? "\(Int((v / 1000).rounded()))K" : "\(Int(v.rounded()))"
        case "lpm": return "\(Int(v.rounded())) lpm"
        default: return Fmt.dec(v)
        }
    }

    /// Orange below the neutral point, grey around it (adds nothing), green above.
    private func color(_ t: Double) -> Color {
        let n = item.neutralPosition
        if abs(t - n) < 0.06 { return Color(white: 0.55) }
        if t < n {
            let k = t / max(n, 0.01) // 0 = poor end
            return Color(red: 0.96 - 0.45 * k, green: 0.65 - 0.25 * k, blue: 0.14 + 0.06 * k)
        }
        let k = (t - n) / max(1 - n, 0.01)
        return Color(red: 0.20 + 0.2 * k * 0, green: 0.45 + 0.45 * k, blue: 0.38 + 0.2 * k)
    }
}

