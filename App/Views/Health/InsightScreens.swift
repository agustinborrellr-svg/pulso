import SwiftUI
import Charts
import PulseStore
import PulseAnalytics
import PulseIntelligence
import PulseFeatures
import PulseIntegrations

// MARK: - 05 Comportamientos

/// What helps and what hurts your Recarga (with vs without), and what still needs days.
struct BehaviorsView: View {
    @EnvironmentObject var model: AppModel
    @State private var report: Behaviors.Report?

    var body: some View {
        DSScreen("Comportamientos", back: "Análisis") {
            if let r = report {
                if r.impact.isEmpty {
                    DSEmptyState(icon: "chart.bar.xaxis", title: "Aún sin comportamientos",
                                 message: "Cada uno aparece con al menos \(Behaviors.minEach) días con él y \(Behaviors.minEach) sin él.")
                } else {
                    HStack {
                        HStack(spacing: 3) { Image(systemName: "arrowtriangle.left.fill").font(.system(size: 7)); Text("Afecta") }
                            .foregroundStyle(DSLevel.baja.ink)
                        Spacer()
                        Text("Recarga, con frente a sin").foregroundStyle(DS.t2)
                        Spacer()
                        HStack(spacing: 3) { Text("Ayuda"); Image(systemName: "arrowtriangle.right.fill").font(.system(size: 7)) }
                            .foregroundStyle(DSLevel.buena.ink)
                    }
                    .dsFont(14, .semibold)
                    .padding(.horizontal, 4)
                    let scale = max(10, r.impact.map { abs($0.impactPct ?? 0) }.max() ?? 10)
                    VStack(spacing: 0) {
                        ForEach(Array(r.impact.enumerated()), id: \.element.id) { i, item in
                            if i > 0 { DSDivider() }
                            row(item, scale: scale)
                        }
                    }
                    .dsCard(padding: 16)
                }
                if !r.locked.isEmpty {
                    DSSectionHeader("Por desbloquear", note: "\(Behaviors.minEach) días con y \(Behaviors.minEach) sin")
                    DSGroup {
                        ForEach(r.locked) { item in
                            DSRow(label: item.label) {
                                HStack(spacing: 10) {
                                    count(item.yes, "con")
                                    count(item.no, "sin")
                                }
                            }
                            .dsRowInset(14)
                        }
                    }
                }
                SaludHowCard(text: "Para cada comportamiento se comparan las Recargas de los días con él y sin él (los del diario y el ejercicio cuentan para el día siguiente; los del sueño, para ese mismo día). El porcentaje es la diferencia respecto a los días sin él. Los automáticos usan tu propia mediana como corte para que los dos grupos se llenen.")
                SaludFootnote("Diario y ejercicio cuentan para el día siguiente; el sueño, para ese mismo día. Asociaciones, no causas.")
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .task { report = await model.loadBehaviorReport() }
    }

    private func row(_ item: Behaviors.Item, scale: Double) -> some View {
        let p = item.impactPct ?? 0
        let color: Color = item.helps == true ? DS.buena : (item.helps == false ? DS.baja : DS.fill2)
        let ink: Color = item.helps == true ? DSLevel.buena.ink : (item.helps == false ? DSLevel.baja.ink : DS.t2)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.label).dsFont(17, .medium).foregroundStyle(DS.t1).lineLimit(2)
                Spacer()
                Text(item.automatic ? "Pulse" : "Diario").dsFont(13).foregroundStyle(DS.t3)
            }
            HStack(spacing: 12) {
                GeometryReader { g in
                    let mid = g.size.width / 2
                    let w = min(mid, mid * abs(p) / scale)
                    ZStack(alignment: .leading) {
                        Capsule().fill(DS.fill).frame(height: 4)
                        RoundedRectangle(cornerRadius: 3).fill(color).frame(width: max(w, 3), height: 10).offset(x: p >= 0 ? mid : mid - w)
                        Rectangle().fill(DS.t2).frame(width: 1.5, height: 16).offset(x: mid - 0.75)
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 16)
                Text(SaludFmt.pct(p)).dsFont(18, .semibold).foregroundStyle(ink).frame(minWidth: 64, alignment: .trailing)
            }
            if let a = item.withMean, let b = item.withoutMean {
                Text("Con \(Int(a.rounded())) · sin \(Int(b.rounded())) · \(item.yes) y \(item.no) días").dsFont(13).foregroundStyle(DS.t3)
            }
        }
        .padding(.vertical, 12)
    }

    private func count(_ n: Int, _ k: String) -> some View {
        let done = n >= Behaviors.minEach
        return HStack(spacing: 3) {
            if done { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
            Text("\(min(n, Behaviors.minEach))/\(Behaviors.minEach) \(k)").dsFont(14, done ? .semibold : .regular)
        }
        .foregroundStyle(done ? DSLevel.buena.ink : DS.t2)
    }
}

// MARK: - 21 Ciclo menstrual

struct CycleCalendarView: View {
    @EnvironmentObject var model: AppModel
    @State private var month = String(DayKey.string(Date()).prefix(7))
    @State private var logging = false
    @State private var logDate = Date()

    var body: some View {
        let estimate = CycleTracker.estimate(model.days)
        let starts = model.cycleStarts + estimate.periodStarts
        let today = model.currentDayKey
        let map = CyclePhases.map(starts: starts, ovulations: estimate.ovulations, averageLength: estimate.averageCycleDays,
                                  through: MonthlyReport.shiftMonth(month, 1) + "-01", today: today)
        DSScreen("Ciclo menstrual", back: "Salud") {
            VStack(alignment: .leading, spacing: 4) {
                if let t = map[today] {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("Día \(t.cycleDay)").dsFont(30, .semibold).foregroundStyle(DS.t1)
                        Text(t.phase.label).dsFont(30, .semibold).foregroundStyle(DS.t2)
                    }
                    if let next = nextStart(map: map, after: today) {
                        Text("Próxima regla en unos \(next) días").dsFont(15).foregroundStyle(DS.t2)
                    }
                } else {
                    Text("Registra el primer día de tu regla para ver el calendario por fases.").dsFont(15).foregroundStyle(DS.t2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .dsCard(padding: 16)
            VStack(spacing: 12) {
                HStack {
                    Button { month = MonthlyReport.shiftMonth(month, -1) } label: { DSCircleButton(icon: "chevron.left", size: 32) }.buttonStyle(.plain)
                    Spacer()
                    Text(MonthlyReportView.monthName(month).capitalized).dsFont(18, .semibold).foregroundStyle(DS.t1)
                    Spacer()
                    Button { month = MonthlyReport.shiftMonth(month, 1) } label: { DSCircleButton(icon: "chevron.right", size: 32) }.buttonStyle(.plain)
                }
                grid(map: map, today: today)
                DSDivider()
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 12) {
                        ForEach(CyclePhases.Phase.allCases, id: \.self) { p in
                            HStack(spacing: 5) {
                                Capsule().fill(Self.color(p)).frame(width: 16, height: 8)
                                Text(p.label).dsFont(13).foregroundStyle(DS.t2).lineLimit(1)
                            }
                        }
                    }
                    Text("Más claro: previsto").dsFont(12.5).foregroundStyle(DS.t3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .dsCard(padding: 14)
            DSGroup {
                Button { logDate = Date(); logging = true } label: {
                    DSRow(icon: "drop", iconColor: DS.cor, label: "Registrar regla", subtitle: "Primer día de la regla") {
                        Image(systemName: "plus").font(.system(size: 14, weight: .bold)).foregroundStyle(DS.t1)
                            .frame(width: 30, height: 30).background(DS.fill2, in: Circle())
                    }
                }
                .buttonStyle(.plain)
            }
            if !model.cycleStarts.isEmpty {
                DSSectionHeader("Reglas registradas")
                DSGroup {
                    ForEach(model.cycleStarts.sorted().reversed(), id: \.self) { d in
                        DSRow(label: DSFmt.dayMonth(d)).dsRowInset(14)
                            .contextMenu { Button("Quitar este día", role: .destructive) { model.removeCycleStart(d) } }
                    }
                }
            }
            SaludFootnote("Las fases salen de las reglas que registras y de la temperatura nocturna. Orientativo: no sirve como método anticonceptivo.")
        }
        .sheet(isPresented: $logging) {
            VStack(spacing: 0) {
                HStack {
                    Button("Cancelar") { logging = false }.foregroundStyle(DS.t1)
                    Spacer()
                    Text("Registrar regla").dsFont(17, .semibold).foregroundStyle(DS.t1)
                    Spacer()
                    Button("Guardar") { model.addCycleStart(DayKey.string(logDate)); logging = false }.fontWeight(.semibold).foregroundStyle(DS.t1)
                }
                .dsFont(17).padding(.horizontal, DS.gutter).frame(height: 60)
                DatePicker("Primer día de la regla", selection: $logDate, in: ...Date(), displayedComponents: .date)
                    .datePickerStyle(.graphical).tint(DS.cor).padding(.horizontal, DS.gutter)
                Spacer()
            }
            .dsSheet(detents: [.large])
        }
    }

    static func color(_ p: CyclePhases.Phase) -> Color {
        switch p {
        case .menstrual: return DS.cor
        case .follicular: return DS.fill2
        case .ovulatory: return DS.cons
        case .luteal: return DS.sueno
        }
    }

    private func nextStart(map: [String: CyclePhases.Day], after today: String) -> Int? {
        for i in 1...60 where map[DayKey.shift(today, days: i)]?.cycleDay == 1 { return i }
        return nil
    }

    private func grid(map: [String: CyclePhases.Day], today: String) -> some View {
        let first = DayKey.date(month + "-01") ?? Date()
        let cal = Calendar.current
        let count = cal.range(of: .day, in: .month, for: first)?.count ?? 30
        let offset = (cal.component(.weekday, from: first) + 5) % 7
        return VStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(["L", "M", "X", "J", "V", "S", "D"], id: \.self) {
                    Text($0).dsFont(13, .medium).foregroundStyle(DS.t3).frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 8) {
                ForEach(0..<(offset + count), id: \.self) { i in
                    if i < offset {
                        Color.clear.frame(height: 36)
                    } else {
                        let n = i - offset + 1
                        let key = String(format: "%@-%02d", month, n)
                        let d = map[key]
                        let col = i % 7
                        let joinLeft = col > 0 && n > 1 && d != nil && map[DayKey.shift(key, days: -1)]?.phase == d?.phase
                        let joinRight = col < 6 && n < count && d != nil && map[DayKey.shift(key, days: 1)]?.phase == d?.phase
                        ZStack {
                            if let d {
                                UnevenRoundedRectangle(topLeadingRadius: joinLeft ? 0 : 18, bottomLeadingRadius: joinLeft ? 0 : 18,
                                                       bottomTrailingRadius: joinRight ? 0 : 18, topTrailingRadius: joinRight ? 0 : 18)
                                    .fill(Self.color(d.phase).opacity(d.predicted ? 0.35 : (d.phase == .follicular ? 0.9 : 0.6)))
                            }
                            if key == today { Circle().stroke(DS.t1, lineWidth: 2).frame(width: 34, height: 34) }
                            Text("\(n)").dsFont(16, .semibold).foregroundStyle(d == nil ? DS.t2 : DS.t1)
                            if d?.phase == .menstrual, d?.predicted == false {
                                Circle().fill(DS.cor).frame(width: 4, height: 4).offset(y: 12)
                            }
                        }
                        .frame(height: 36)
                    }
                }
            }
        }
    }
}

// MARK: - 18 / 19 / 20 Tensión arterial

struct BloodPressureView: View {
    @EnvironmentObject var model: AppModel
    /// Screenshot of the empty state (20) whatever the data.
    var forceEmpty = false
    @State private var range = 7
    @State private var adding = false

    static func color(_ c: BloodPressure.Category) -> Color {
        switch c {
        case .normal: return DSLevel.buena.ink
        case .elevated: return DSLevel.justa.ink
        case .stage1, .stage2, .crisis: return DSLevel.baja.ink
        }
    }

    var body: some View {
        let readings = forceEmpty ? [] : model.bloodPressure
        DSScreen("Tensión arterial", back: "Salud") {
            if readings.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "gauge.with.needle").font(.system(size: 34)).foregroundStyle(DS.t3)
                    Text("Sin lecturas").dsFont(20, .semibold).foregroundStyle(DS.t1)
                    Text("Mide tu tensión con un tensiómetro y apúntala aquí. Pulse te enseña la tendencia y te avisa si sube.")
                        .dsFont(16).foregroundStyle(DS.t2).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(.top, 70).padding(.bottom, 16).padding(.horizontal, 12)
                Button { adding = true } label: { Label("Añadir lectura", systemImage: "plus").frame(maxWidth: .infinity) }
                    .buttonStyle(DSButtonStyle(tint: DS.cor, fullWidth: true))
                SaludFootnote("La pulsera no tiene un sensor de tensión validado, así que no la inventa.")
            } else {
                content(readings)
            }
        }
        .sheet(isPresented: $adding) { BloodPressureNewSheet() }
    }

    @ViewBuilder
    private func content(_ readings: [BloodPressureReading]) -> some View {
        let avg = BloodPressure.average(readings, days: range)
        if let avg {
            let c = BloodPressure.category(systolic: avg.systolic, diastolic: avg.diastolic)
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        HoyValue(value: "\(avg.systolic)/\(avg.diastolic)", unit: "mmHg", size: 46)
                        SaludDotWord(text: c.label, color: Self.color(c), size: 16)
                    }
                    Spacer()
                    Text(range == 7 ? "Media de\nla semana" : "Media del\nperiodo").dsFont(13).foregroundStyle(DS.t3).multilineTextAlignment(.trailing)
                }
                scale(c)
            }
            .dsCard(padding: 16)
        }
        chart(readings)
        DSSectionHeader("Lecturas")
        DSGroup {
            ForEach(readings.sorted { $0.ts > $1.ts }.prefix(20)) { r in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HoyValue(value: "\(r.systolic)/\(r.diastolic)", unit: "mmHg", size: 17)
                        Text(Self.when(r.ts)).dsFont(14).foregroundStyle(DS.t2)
                    }
                    Spacer()
                    if let p = r.pulse { Text("\(p) lpm").dsFont(16).foregroundStyle(DS.t1) }
                }
                .padding(.horizontal, 14).frame(minHeight: 58)
                .contentShape(Rectangle())
                .contextMenu { Button("Borrar lectura", role: .destructive) { model.removeBloodPressure(r) } }
                .dsRowInset(14)
            }
        }
        Button { adding = true } label: { Label("Añadir lectura", systemImage: "plus").frame(maxWidth: .infinity) }
            .buttonStyle(DSButtonStyle(gray: true, fullWidth: true))
        SaludFootnote("La pulsera no mide la tensión: apúntala desde tu tensiómetro. Categorías de la AHA (2017). Si la media pasa de 140/90, consúltalo con tu médico.")
    }

    private func scale(_ c: BloodPressure.Category) -> some View {
        let labels = ["Normal", "Elevada", "Grado 1", "Grado 2"]
        let idx = min(c.rawValue, 3)
        return VStack(spacing: 6) {
            HStack(spacing: 4) {
                ForEach(0..<4, id: \.self) { i in
                    Capsule().fill(i == idx ? DSLevel(score: [90, 70, 50, 20][i]).mark : DS.fill2).frame(height: 5)
                        .overlay {
                            if i == idx { Circle().fill(DS.t1).overlay(Circle().stroke(DS.card, lineWidth: 2)).frame(width: 13, height: 13) }
                        }
                }
            }
            HStack(spacing: 4) {
                ForEach(0..<4, id: \.self) { i in
                    Text(labels[i]).dsFont(13, i == idx ? .semibold : .regular).foregroundStyle(i == idx ? DS.t1 : DS.t3).frame(maxWidth: .infinity)
                }
            }
        }
    }

    @ViewBuilder
    private func chart(_ readings: [BloodPressureReading]) -> some View {
        let from = Int(Date().timeIntervalSince1970) - range * 86400
        let daily = BloodPressure.daily(readings.filter { $0.ts >= from })
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(range == 7 ? "Últimos 7 días" : (range == 30 ? "Últimos 30 días" : "Últimos 6 meses")).dsFont(16, .semibold).foregroundStyle(DS.t2)
                Spacer()
                DSSegmented(options: [(7, "S"), (30, "M"), (182, "6M")], selection: $range, height: 32).frame(width: 150)
            }
            HStack(spacing: 12) {
                SaludLegend(mark: .dot(DS.cor), text: "Hoy")
                Text("Arriba, sistólica · abajo, diastólica").dsFont(13).foregroundStyle(DS.t2)
            }
            if daily.isEmpty {
                Text("Sin lecturas en este periodo").dsFont(14).foregroundStyle(DS.t3).frame(maxWidth: .infinity, minHeight: 120)
            } else {
                let last = daily.last?.day
                Chart {
                    ForEach(daily) { d in
                        let s = (d.systolic.lowerBound + d.systolic.upperBound) / 2
                        let di = (d.diastolic.lowerBound + d.diastolic.upperBound) / 2
                        let c = d.day == last ? DS.cor : DS.fill2
                        RuleMark(x: .value("Día", d.day), yStart: .value("Diastólica", di), yEnd: .value("Sistólica", s))
                            .lineStyle(StrokeStyle(lineWidth: 2.5)).foregroundStyle(c)
                        PointMark(x: .value("Día", d.day), y: .value("Sistólica", s)).symbolSize(70).foregroundStyle(c)
                        PointMark(x: .value("Día", d.day), y: .value("Diastólica", di)).symbolSize(70).foregroundStyle(c)
                    }
                }
                .scrubbable(daily.map { d in
                    let s = (d.systolic.lowerBound + d.systolic.upperBound) / 2
                    let di = (d.diastolic.lowerBound + d.diastolic.upperBound) / 2
                    return ScrubPoint(x: d.day, value: s, label: "/\(Int(di.rounded())) · " + DSFmt.dayMonth(d.day))
                }, color: DS.cor, format: { "\(Int($0.rounded()))" })
                .chartXScale(domain: daily.map(\.day))
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { v in
                        AxisGridLine().foregroundStyle(DS.sep)
                        AxisValueLabel { Text("\(v.as(Int.self) ?? 0)").dsFont(11).foregroundStyle(DS.t3) }
                    }
                }
                .chartXAxis {
                    AxisMarks { v in
                        AxisValueLabel {
                            let day = v.as(String.self) ?? ""
                            Text(day == model.currentDayKey ? "hoy" : Self.weekday(day)).dsFont(12, day == model.currentDayKey ? .bold : .regular)
                                .foregroundStyle(day == model.currentDayKey ? DS.t1 : DS.t3)
                        }
                    }
                }
                .frame(height: 200)
            }
        }
        .dsCard(padding: 16)
    }

    static func weekday(_ key: String) -> String {
        guard let d = DayKey.date(key) else { return "" }
        let f = FormatterCache.date("EEE", locale: "es_ES")
        return f.string(from: d).replacingOccurrences(of: ".", with: "")
    }

    /// "Hoy · 08:10", "Dom · 21:40", "8 nov · 08:05".
    static func when(_ ts: Int) -> String {
        let day = DayKey.string(ts: ts)
        let today = DayKey.string(Date())
        let label: String
        if day == today { label = "Hoy" } else if day >= DayKey.shift(today, days: -6) {
            let w = weekday(day)
            label = w.prefix(1).uppercased() + w.dropFirst()
        } else { label = DSFmt.dayMonth(day) }
        return "\(label) · \(Fmt.time(ts))"
    }
}

/// 19: new reading (sheet): three steppers, Cancelar / Guardar.
struct BloodPressureNewSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var sys = 120
    @State private var dia = 80
    @State private var pulse = 70

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button("Cancelar") { dismiss() }
                Spacer()
                Text("Nueva lectura").dsFont(17, .semibold)
                Spacer()
                Button("Guardar") {
                    model.addBloodPressure(BloodPressureReading(ts: Int(Date().timeIntervalSince1970), systolic: sys, diastolic: dia, pulse: pulse))
                    dismiss()
                }
                .fontWeight(.semibold)
            }
            .dsFont(17).foregroundStyle(DS.t1)
            .padding(.horizontal, DS.gutter).frame(height: 64)
            VStack(spacing: 0) {
                stepper("Sistólica (alta)", "\(sys)", $sys, 70...250)
                DSDivider(inset: 14)
                stepper("Diastólica (baja)", "\(dia)", $dia, 40...150)
                DSDivider(inset: 14)
                stepper("Pulso", "\(pulse) lpm", $pulse, 30...200)
            }
            .background(DS.fill.opacity(0.6), in: RoundedRectangle(cornerRadius: DS.radius, style: .continuous))
            .padding(.horizontal, DS.gutter)
            Text("Se guarda con la hora de ahora.").dsFont(14).foregroundStyle(DS.t2).padding(.horizontal, DS.gutter + 14).padding(.top, 10)
            Spacer()
        }
        .dsSheet(detents: [.medium])
    }

    private func stepper(_ label: String, _ value: String, _ v: Binding<Int>, _ r: ClosedRange<Int>) -> some View {
        HStack(spacing: 12) {
            Text(label).dsFont(16).foregroundStyle(DS.t1)
            Spacer()
            Text(value).dsFont(16, .semibold).foregroundStyle(DS.t1)
            SaludStepper(value: v, range: r)
        }
        .padding(.horizontal, 14).frame(minHeight: 56)
    }
}

/// «− | +» capsule.
struct SaludStepper: View {
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        HStack(spacing: 0) {
            Button { value = max(range.lowerBound, value - 1) } label: { Image(systemName: "minus").frame(width: 44, height: 32) }
                .accessibilityLabel("Menos")
            Rectangle().fill(DS.sep).frame(width: 1, height: 18)
            Button { value = min(range.upperBound, value + 1) } label: { Image(systemName: "plus").frame(width: 44, height: 32) }
                .accessibilityLabel("Más")
        }
        .font(.system(size: 14, weight: .semibold)).foregroundStyle(DS.t1)
        .buttonStyle(.plain)
        .background(DS.fill2, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

// MARK: - Period averages (trend view)

/// The daily line with each month's average drawn over it and the change from the month before.
struct PeriodAveragesChart: View {
    let metric: TrendMetric
    let days: [DaySummary]

    var body: some View {
        let pts = days.compactMap { d in metric.value(d).map { (day: d.day, value: $0) } }
        let segs = PeriodAverages.segments(pts)
        if segs.count >= 2 {
            PCard {
                CardHeader(title: "Media por mes", subtitle: "Y su cambio frente al mes anterior")
                Chart {
                    ForEach(pts, id: \.day) { p in
                        LineMark(x: .value("Día", DayKey.date(p.day) ?? Date()), y: .value(metric.title, p.value), series: .value("s", "día"))
                            .foregroundStyle(Color.white.opacity(0.18))
                            .lineStyle(StrokeStyle(lineWidth: 1))
                    }
                    ForEach(segs) { s in
                        let color = changeColor(s)
                        RuleMark(xStart: .value("de", DayKey.date(s.start) ?? Date()), xEnd: .value("a", DayKey.date(s.end) ?? Date()),
                                 y: .value("media", s.mean))
                            .foregroundStyle(color)
                            .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                            .annotation(position: .top, alignment: .leading, spacing: 4) {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(metric.format(s.mean)).font(.caption.bold().monospacedDigit()).foregroundStyle(.white)
                                    if let c = s.changePct {
                                        Text((c >= 0 ? "+" : "−") + "\(Int(abs(c).rounded())) %").font(.caption2.bold()).foregroundStyle(color)
                                    }
                                }
                            }
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis {
                    AxisMarks(values: .stride(by: .month)) { v in
                        AxisValueLabel(format: .dateTime.month(.abbreviated), centered: true)
                            .foregroundStyle(Theme.secondary)
                    }
                }
                .frame(height: 220)
            }
        }
    }

    private func changeColor(_ s: PeriodAverages.Segment) -> Color {
        guard let c = s.changePct, abs(c) >= 3, let hib = metric.higherIsBetter else { return .white }
        return (c > 0) == hib ? Theme.better : Theme.worse
    }
}

// MARK: - Double tap

/// What a double tap on the strap does, with the extra actions (voice, scan, web call, Shortcut).
struct DoubleTapView: View {
    @EnvironmentObject var model: AppModel
    @State private var url = ""
    @State private var shortcut = ""
    @State private var testResult: String?

    var body: some View {
        Form {
            Section {
                Picker("Acción", selection: binding(\.doubleTap)) {
                    ForEach(DoubleTapAction.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } footer: {
                Text("Si está sonando una alarma, el doble toque siempre la pospone o la apaga. Pulse solo recibe el toque mientras está conectada a la pulsera (en primer o segundo plano).")
            }
            switch model.settings.doubleTap {
            case .toggleWorkout:
                Section {
                    Picker("Deporte", selection: binding(\.quickSport)) {
                        ForEach(SportCatalog.names, id: \.self) { Text($0).tag($0) }
                    }
                }
            case .webhook:
                Section {
                    TextField("https://…", text: $url)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit { save() }
                    Picker("Método", selection: binding(\.tapMethod)) {
                        ForEach(DoubleTapWebhook.Method.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    Button("Guardar y probar") {
                        save()
                        model.fireTapWebhook()
                        testResult = "Enviado: la pulsera vibra 1 vez si ha ido bien y 3 si ha fallado."
                    }
                    if let testResult { Text(testResult).font(.caption).foregroundStyle(Theme.secondary) }
                } header: {
                    Text("Dirección web")
                } footer: {
                    Text("Ideas: un webhook de Home Assistant para abrir la puerta o encender una luz, un applet de IFTTT, un aviso a tu móvil o al de alguien con ntfy o un bot de Telegram. Con POST se envía {\"event\":\"double_tap\", \"ts\", \"heart_rate\"}. La dirección se guarda solo en tu iPhone.")
                }
            case .shortcut:
                Section {
                    TextField("Nombre exacto del atajo", text: $shortcut)
                        .textInputAutocapitalization(.never)
                        .onSubmit { save() }
                    Button("Guardar y probar") {
                        save()
                        model.runTapShortcut()
                    }
                } header: {
                    Text("Atajo")
                } footer: {
                    Text("iOS solo deja ejecutar Atajos con la app delante: si Pulse está en segundo plano te llega un aviso y al tocarlo se ejecuta. Con un atajo puedes mandar un mensaje, abrir HomeKit, poner una escena…")
                }
            case .speakStatus:
                Section {
                    Button("Probar") { model.speakStatus() }
                } footer: {
                    Text("Te dice tu recuperación, el esfuerzo del día y tu pulso por los auriculares o el altavoz, sin sacar el móvil.")
                }
            case .scan:
                Section {} footer: {
                    Text("Un minuto quieto: la pulsera vibra al empezar y al terminar, y oyes el resultado. Se guarda en el historial de Escanear.")
                }
            default:
                EmptyView()
            }
            Section {
                LabeledContent("Último doble toque recibido") {
                    Text(model.lastDoubleTapAt.map { Fmt.relative($0) } ?? "ninguno aún")
                }
            } footer: {
                Text("Si tocas dos veces y aquí no cambia, tu pulsera no está mandando el gesto (todavía no está confirmado en la 5.0).")
            }
        }
        .pulseList()
        .pulseTitle("Doble toque")
        .onAppear {
            url = model.settings.tapURL
            shortcut = model.settings.tapShortcut
        }
        .onDisappear { save() }
    }

    private func save() {
        var s = model.settings
        s.tapURL = url
        s.tapShortcut = shortcut
        if s != model.settings { model.saveSettings(s) }
    }

    private func binding<T>(_ key: WritableKeyPath<FeatureSettings, T>) -> Binding<T> {
        Binding(get: { model.settings[keyPath: key] }, set: { v in
            var s = model.settings
            s[keyPath: key] = v
            model.saveSettings(s)
        })
    }
}
