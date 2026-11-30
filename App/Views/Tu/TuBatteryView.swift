import SwiftUI
import Charts
import PulsoFeatures

/// Batería de la pulsera (studio E-tu 05, metric template): level now, how long a charge lasts, the level over
/// 24 h / 7 d / 30 d (the battery log keeps 30 days) and what spends it. All from `BatteryLog`; nothing when empty.
struct TuBatteryView: View {
    @EnvironmentObject var model: AppModel
    @State private var period: DSPeriod = .week

    var body: some View {
        let log = TuBatteryData.log(model)
        let drain = BatteryLog.drain(log)
        let charges = TuBatteryData.charges(log)
        let level = model.battery ?? log.last?.pct
        DSScreen("Batería", subtitle: TuBand.name(model), back: "Pulsera") {
            hero(level: level, drain: drain, charges: charges)
            if log.count >= 2 {
                chartCard(log: log, charges: charges)
            } else {
                DSEmptyState(icon: "battery.50percent", title: "Aún sin historial",
                             message: "Pulso apunta el nivel de batería en cada descarga. En unas horas con la pulsera conectada verás aquí la curva.")
            }
            if let d = drain, let live = d.liveHourly, let idle = d.idleHourly {
                spending(d, live: live, idle: idle)
            }
            DSGroup {
                RouteLink(.tu(.avisos)) {
                    DSRow(icon: "battery.25percent", label: "Aviso de batería baja",
                          value: model.alertPrefs.isOn(.batteryLow) ? "\(model.alertPrefs.batteryThreshold) %" : "No", chevron: true)
                }
            }
            .padding(.top, 6)
            DSSectionHeader("Qué es")
            DSWhatIs(text: "Cada vez que Pulso descarga, apunta el nivel de batería y si el pulso en directo estaba encendido. Con eso calcula a qué ritmo se gasta desde la última carga y cuánto te durará una carga completa. El pulso en directo es lo que más gasta: Pulso lo enciende solo cuando hace falta.",
                     footnote: nil)
        }
    }

    // MARK: Hero

    private func hero(level: Double?, drain: BatteryLog.Drain?, charges: [Int]) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(level.map { "\(Int($0))" } ?? "–").dsFont(64, .semibold, relativeTo: .largeTitle, maxScale: 1.2)
                        .foregroundStyle(DS.t1)
                    Text("%").dsFont(22, .medium).foregroundStyle(DS.t2)
                }
                if model.charging == true {
                    Label("Cargando", systemImage: "bolt.fill").dsFont(14, .semibold).foregroundStyle(DSLevel.buena.ink)
                } else if let level, let d = drain, d.perDay > 0 {
                    Text("unos \(Int((level / d.perDay).rounded())) días más").dsFont(15).foregroundStyle(DS.t2)
                }
            }
            Spacer(minLength: 0)
            let rows = sideRows(drain: drain, charges: charges)
            if !rows.isEmpty { DSSideTable(rows: rows, width: 170) }
        }
        .dsCard(padding: 16)
        .accessibilityElement(children: .combine)
    }

    private func sideRows(drain: BatteryLog.Drain?, charges: [Int]) -> [(String, String)] {
        var rows: [(String, String)] = []
        if let d = drain, d.daysPerCharge.isFinite { rows.append(("Te dura", "\(Fmt.one(min(d.daysPerCharge, 99))) días")) }
        if let last = charges.last {
            let date = Date(timeIntervalSince1970: TimeInterval(last))
            rows.append(("Última carga", TuBatteryData.dayMonth(date)))
            let days = Int(Date().timeIntervalSince(date) / 86_400)
            rows.append(("Desde entonces", days == 0 ? "hoy" : "\(days) \(days == 1 ? "día" : "días")"))
        }
        return rows
    }

    // MARK: Chart

    private func chartCard(log: [BatteryLog.Point], charges: [Int]) -> some View {
        let now = Int(Date().timeIntervalSince1970)
        let from = now - period.days * 86_400
        // Keep the reading just before the window so the line starts at its left edge.
        let firstIn = log.firstIndex { $0.t >= from } ?? log.count
        let pts = Array(log[max(0, firstIn - 1)...])
        let threshold = Double(model.alertPrefs.batteryThreshold)
        let chargeIn = charges.last { $0 >= from }
        let stats = TuBatteryData.stats(log: log, from: from, to: now, charges: charges, days: period.days)
        return VStack(alignment: .leading, spacing: 12) {
            DSSegmented(options: [(DSPeriod.day, "24 h"), (DSPeriod.week, "7 d"), (DSPeriod.month, "30 d")], selection: $period)
            HStack(spacing: 14) {
                legend(color: DS.t2, "Nivel")
                if pts.contains(where: \.live) { legend(color: DS.cor, "Pulso en directo") }
            }
            Chart {
                ForEach(pts, id: \.t) { p in
                    AreaMark(x: .value("Hora", date(max(p.t, from))), y: .value("Nivel", p.pct))
                        .foregroundStyle(DS.t1.opacity(0.06))
                    LineMark(x: .value("Hora", date(max(p.t, from))), y: .value("Nivel", p.pct))
                        .foregroundStyle(DS.t2)
                        .lineStyle(StrokeStyle(lineWidth: 1.6))
                }
                ForEach(pts.filter { $0.live && $0.t >= from }, id: \.t) { p in
                    PointMark(x: .value("Hora", date(p.t)), y: .value("Nivel", p.pct))
                        .foregroundStyle(DS.cor)
                        .symbolSize(18)
                }
                RuleMark(y: .value("Aviso", threshold))
                    .foregroundStyle(DSLevel.justa.mark.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .annotation(position: .top, alignment: .leading) {
                        Text("aviso \(Int(threshold)) %").dsFont(11, .semibold).foregroundStyle(DSLevel.justa.ink)
                    }
                if let c = chargeIn, let p = log.first(where: { $0.t == c }) {
                    PointMark(x: .value("Hora", date(c)), y: .value("Nivel", p.pct))
                        .symbol { Circle().strokeBorder(DS.t1, lineWidth: 1.5).background(Circle().fill(DS.card)).frame(width: 9, height: 9) }
                        .annotation(position: .top, spacing: 4) {
                            Text("\(TuBatteryData.dayMonth(date(c))) · cargada").dsFont(12, .semibold).foregroundStyle(DS.bg)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(DS.t1, in: Capsule())
                        }
                }
                if let last = pts.last {
                    PointMark(x: .value("Hora", date(last.t)), y: .value("Nivel", last.pct))
                        .foregroundStyle(DS.t1).symbolSize(28)
                }
            }
            .chartXScale(domain: date(from)...date(now))
            .chartYScale(domain: 0...122)
            .chartYAxis {
                AxisMarks(position: .trailing, values: [25.0, 50, 75, 100]) { v in
                    AxisGridLine().foregroundStyle(DS.sep)
                    AxisValueLabel { if let d = v.as(Double.self) { Text("\(Int(d)) %").dsFont(10.5).foregroundStyle(DS.t3) } }
                }
            }
            .chartXAxis {
                AxisMarks(values: xTicks(from: from, to: now)) { v in
                    AxisValueLabel {
                        if let d = v.as(Date.self) {
                            Text(xLabel(d)).dsFont(10.5).foregroundStyle(Calendar.current.isDateInToday(d) && period.days > 1 ? DS.t1 : DS.t3)
                        }
                    }
                }
            }
            .chartPlotStyle { $0.padding(.top, 4) }
            .frame(height: 200)
            .accessibilityLabel("Nivel de batería")
            if !stats.isEmpty {
                DSDivider()
                DSStatStrip(stats: stats)
            }
        }
        .dsCard(padding: 14)
    }

    private func legend(color: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            Capsule().fill(color).frame(width: 12, height: 3)
            Text(text).dsFont(12.5).foregroundStyle(DS.t2)
        }
    }

    private func date(_ t: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(t)) }

    /// Every 6 h for 24 h; each day (7 d) or each week back from today (30 d).
    private func xTicks(from: Int, to: Int) -> [Date] {
        let cal = Calendar.current
        if period.days == 1 {
            var out: [Date] = []
            var d = cal.date(bySetting: .minute, value: 0, of: date(from)) ?? date(from)
            while cal.component(.hour, from: d) % 6 != 0 { d = d.addingTimeInterval(3600) }
            while d <= date(to) { if d >= date(from) { out.append(d) }; d = d.addingTimeInterval(6 * 3600) }
            return out
        }
        let step = period.days > 7 ? 7 : 1
        let today = cal.startOfDay(for: date(to))
        let ticks = stride(from: 0, through: period.days - 1, by: step).map { today.addingTimeInterval(-Double($0) * 86_400) }
        return Array(ticks.filter { $0 >= date(from) }.reversed())
    }

    private func xLabel(_ d: Date) -> String {
        if period.days == 1 { return Fmt.clock(d) }
        return Calendar.current.isDateInToday(d) ? "Hoy" : "\(Calendar.current.component(.day, from: d))"
    }

    // MARK: Qué la gasta

    private func spending(_ d: BatteryLog.Drain, live: Double, idle: Double) -> some View {
        let idleHours = max(0, d.hours - d.liveHours)
        let liveDrop = live * d.liveHours
        let idleDrop = idle * idleHours
        let total = max(liveDrop + idleDrop, 0.001)
        return VStack(alignment: .leading, spacing: DS.stack) {
            DSSectionHeader("Qué la gasta", note: "desde la carga")
            DSGroup {
                spendRow(icon: "heart.fill", color: DS.cor, title: "Pulso en directo",
                         sub: "\(DSFmt.duration(d.liveHours * 60)) · \(Fmt.one(live)) %/h", share: liveDrop / total)
                spendRow(icon: "applewatch", color: DS.t2, title: "Resto del tiempo",
                         sub: "\(DSFmt.duration(idleHours * 60)) · \(Fmt.one(idle)) %/h", share: idleDrop / total)
            }
        }
    }

    private func spendRow(icon: String, color: Color, title: String, sub: String, share: Double) -> some View {
        DSRow(icon: icon, iconColor: color, label: title, subtitle: sub) {
            VStack(alignment: .trailing, spacing: 6) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(DS.fill2)
                        Capsule().fill(color).frame(width: max(4, g.size.width * share))
                    }
                }
                .frame(width: 90, height: 5)
                Text("\(Int((share * 100).rounded())) %").dsFont(16, .semibold).foregroundStyle(DS.t1)
            }
        }
    }
}

/// Reading the battery log: charges, per-day drops and the stat strip.
enum TuBatteryData {
    /// The stored log, sorted. CI screenshots (demo data, no strap) get a simulated week so the screen can be
    /// checked; a real install never does.
    @MainActor static func log(_ model: AppModel) -> [BatteryLog.Point] {
        let real = model.batteryLog.sorted { $0.t < $1.t }
        if real.isEmpty, AppMode.screenshots, model.demoActive { return demo(end: model.battery ?? 72) }
        return real
    }

    /// Times where the level rose 2 points or more over the lowest reading since the previous charge
    /// (the same rule as `BatteryLog.drain`), at the top of each rise.
    static func charges(_ log: [BatteryLog.Point]) -> [Int] {
        guard var low = log.first?.pct else { return [] }
        var out: [Int] = []
        var rising = false
        for (i, p) in log.enumerated() where i > 0 {
            if p.pct - low >= 2 {
                if rising, let last = out.indices.last { out[last] = p.t } else { out.append(p.t) }
                rising = true
                low = p.pct
            } else {
                if p.pct < low { rising = false }
                low = min(low, p.pct)
            }
        }
        return out
    }

    /// Media %/día, día de más gasto and number of charges in the window.
    static func stats(log: [BatteryLog.Point], from: Int, to: Int, charges: [Int], days: Int) -> [DSStat] {
        var drop = 0.0, hours = 0.0
        var perDay: [Date: Double] = [:]
        let cal = Calendar.current
        for (a, b) in zip(log, log.dropFirst()) where b.t > from {
            let d = max(0, a.pct - b.pct)
            drop += d
            hours += Double(b.t - max(a.t, from)) / 3600
            perDay[cal.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(b.t))), default: 0] += d
        }
        var out: [DSStat] = []
        if hours >= 6, drop >= 1 {
            out.append(DSStat(label: "Media", value: Fmt.one(drop / hours * 24), unit: "%/día"))
        }
        if days > 1, let top = perDay.max(by: { $0.value < $1.value }), top.value >= 1 {
            let f = DateFormatter()
            f.locale = Locale(identifier: "es_ES")
            f.dateFormat = "EEE d"
            out.append(DSStat(label: "Más gasto", value: f.string(from: top.key).replacingOccurrences(of: ".", with: ""),
                              unit: "· \(Int(top.value.rounded())) %"))
        }
        out.append(DSStat(label: "Cargas", value: "\(charges.filter { $0 >= from && $0 <= to }.count)"))
        return out
    }

    static func dayMonth(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "d MMM"
        return f.string(from: d).replacingOccurrences(of: ".", with: "")
    }

    /// Screenshot-only series: a discharge, a charge 3 days ago and the current discharge down to `end`.
    private static func demo(end: Double) -> [BatteryLog.Point] {
        let now = Int(Date().timeIntervalSince1970)
        let chargeAt = now - 3 * 86_400 - 5 * 3600
        var out: [BatteryLog.Point] = []
        var t = now - 9 * 86_400
        var pct = 74.0
        while t < chargeAt - 3 * 3600 {
            let live = (t / 3600) % 24 == 18
            out.append(.init(t: t, pct: pct, live: live))
            pct -= live ? 1.6 : 0.36
            t += 3600
        }
        out.append(.init(t: chargeAt, pct: 100, live: false))
        let steps = (now - chargeAt) / 3600
        for i in 1...steps {
            let live = i % 24 == 10
            out.append(.init(t: chargeAt + i * 3600, pct: 100 - (100 - end) * Double(i) / Double(steps), live: live))
        }
        return out
    }
}
