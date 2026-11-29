import SwiftUI
import Charts
import PulsoStore
import PulsoAnalytics
import PulsoIntelligence

// MARK: - 10 Explorador

struct RelationExplorerView: View {
    @EnvironmentObject var model: AppModel
    @State private var x: TrendMetric = .sleepHours
    @State private var y: TrendMetric = .recovery
    // Same day by default: a day's recovery already comes from the night that ends that morning.
    @State private var nextDay = false
    @State private var range = 180

    var body: some View {
        let days = model.days.filter { range == 0 || $0.day >= DayKey.shift(model.currentDayKey, days: -range) }
        let pairs = Relation.pairs(days: days.map(\.day), days.map { v(x, $0) }, days.map { v(y, $0) }, lagDays: nextDay ? 1 : 0)
        let fit = Relation.fit(pairs)
        DSScreen("Explorador", back: "Análisis") {
            DSGroup {
                DSRow(label: "Eje X") { picker($x) }.dsRowInset(14)
                DSRow(label: "Eje Y") { picker($y) }.dsRowInset(14)
                DSToggleRow(label: "Y del día siguiente", isOn: $nextDay).dsRowInset(14)
            }
            DSSegmented(options: [(90, "3 meses"), (180, "6 meses"), (0, "Todo")], selection: $range, height: 34)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(SaludTrends.shortTitle(y) + (nextDay ? " · día siguiente" : "")).dsFont(15, .semibold).foregroundStyle(DS.t2)
                    Spacer()
                    Text("\(pairs.count) días").dsFont(13).foregroundStyle(DS.t3)
                }
                if pairs.count >= 3 {
                    let xs = pairs.map(\.x)
                    Chart {
                        ForEach(Array(pairs.enumerated()), id: \.offset) { _, p in
                            PointMark(x: .value(x.title, p.x), y: .value(y.title, p.y)).symbolSize(26).foregroundStyle(DS.recarga.opacity(0.75))
                        }
                        if let f = fit, let lo = xs.min(), let hi = xs.max() {
                            LineMark(x: .value(x.title, lo), y: .value(y.title, f.slope * lo + f.intercept), series: .value("s", "fit")).foregroundStyle(DS.t1)
                            LineMark(x: .value(x.title, hi), y: .value(y.title, f.slope * hi + f.intercept), series: .value("s", "fit")).foregroundStyle(DS.t1)
                        }
                    }
                    .chartXScale(domain: .automatic(includesZero: false))
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartYAxis {
                        AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { v in
                            AxisGridLine().foregroundStyle(DS.sep)
                            AxisValueLabel { Text(axis(y, v.as(Double.self))).dsFont(11).foregroundStyle(DS.t3) }
                        }
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 5)) { v in
                            AxisValueLabel { Text(axis(x, v.as(Double.self))).dsFont(11).foregroundStyle(DS.t3) }
                        }
                    }
                    .frame(height: 260)
                    Text(x.title).dsFont(13).foregroundStyle(DS.t3).frame(maxWidth: .infinity)
                    if let f = fit {
                        let ci = Association.fisherInterval(r: f.r, n: f.n)
                        DSDivider()
                        HStack(spacing: 0) {
                            Text(headline(f, ci)).dsFont(16, .semibold)
                            Text(" · r = \(Fmt.dec(f.r, 2))").dsFont(16)
                        }
                        .foregroundStyle(DS.t1)
                        Text(sentence(f, ci)).dsFont(14).foregroundStyle(DS.t2).fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text("Aún no hay días con las dos métricas.").dsFont(14).foregroundStyle(DS.t2).frame(maxWidth: .infinity, minHeight: 120)
                }
            }
            .dsCard(padding: 16)
            SaludFootnote("Que dos cosas vayan juntas no significa que una cause la otra.")
        }
    }

    private func picker(_ sel: Binding<TrendMetric>) -> some View {
        Picker("", selection: sel) { ForEach(TrendMetric.allCases) { Text($0.title).tag($0) } }
            .pickerStyle(.menu).labelsHidden().tint(DS.t2)
    }

    private func axis(_ m: TrendMetric, _ v: Double?) -> String {
        guard let v else { return "" }
        return m.isDuration ? "\(Int(v.rounded())) h" : MetricFormat.value(v)
    }

    /// Durations are stored in minutes; the explorer speaks in hours.
    private func v(_ m: TrendMetric, _ d: DaySummary) -> Double? {
        m.value(d).map { m.isDuration ? $0 / 60 : $0 }
    }

    private func headline(_ f: Relation.Result, _ ci: ClosedRange<Double>?) -> String {
        guard f.n >= 10, let ci, !ci.contains(0) else { return f.n < 10 ? "Pocos datos" : "Sin relación clara" }
        return f.strength
    }

    private func sentence(_ f: Relation.Result, _ ci: ClosedRange<Double>?) -> String {
        guard f.n >= 10 else { return "Hacen falta al menos 10 días con las dos métricas." }
        guard let ci, !ci.contains(0) else { return "Con estos datos no se puede decir que vayan juntas." }
        let unit = x.isDuration ? "1 h más de \(x.title.lowercased())" : "una unidad más de \(x.title.lowercased())"
        return "Con \(unit), tu \(SaludTrends.shortTitle(y).lowercased())\(nextDay ? " del día siguiente" : "") es de media \(Fmt.dec(abs(f.slope))) \(y.unit.isEmpty ? "puntos" : y.unit) más \(f.slope > 0 ? "alta" : "baja")."
    }
}

// MARK: - 11 Informe mensual

struct MonthlyReportView: View {
    @EnvironmentObject var model: AppModel
    @State private var month = MonthlyReport.shiftMonth(String(DayKey.string(Date()).prefix(7)), 0)
    @State private var pdf: URL?

    var body: some View {
        let report = MonthlyReport.build(month: month, days: model.days, workouts: model.monthWorkouts(month))
        let current = String(model.currentDayKey.prefix(7))
        DSScreen("Informe mensual", back: "Análisis") {
            HStack {
                Button { month = MonthlyReport.shiftMonth(month, -1); pdf = nil } label: { DSCircleButton(icon: "chevron.left") }
                    .buttonStyle(.plain)
                Spacer()
                Text(Self.title(month)).dsFont(20, .semibold).foregroundStyle(DS.t1)
                Spacer()
                Button { month = MonthlyReport.shiftMonth(month, 1); pdf = nil } label: { DSCircleButton(icon: "chevron.right") }
                    .buttonStyle(.plain).disabled(month >= current).opacity(month >= current ? 0.4 : 1)
            }
            levels(report)
            if report.lines.contains(where: { $0.value != nil }) { table(report) }
            if report.workouts > 0 || report.bestDay != nil {
                VStack(alignment: .leading, spacing: 10) {
                    DSStatStrip(stats: [DSStat(label: "Entrenos", value: "\(report.workouts)"),
                                        DSStat(label: "Entrenando", value: DSFmt.duration(report.workoutMinutes))]
                                + (report.bestDay.map { [DSStat(label: "Mejor día", value: DSFmt.dayMonth($0))] } ?? [])
                                + (report.worstDay.map { [DSStat(label: "Peor día", value: DSFmt.dayMonth($0))] } ?? []))
                    if !report.topSports.isEmpty {
                        Text(report.topSports.map { "\($0.name) (\($0.count))" }.joined(separator: ", ")).dsFont(14).foregroundStyle(DS.t2)
                    }
                }
                .dsCard(padding: 16)
            }
            if let pdf {
                ShareLink(item: pdf) { Label("Compartir PDF", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }
                    .buttonStyle(DSButtonStyle(tint: DS.recarga, fullWidth: true))
            } else {
                Button { pdf = Self.renderPDF(report) } label: { Label("Crear PDF", systemImage: "doc.text").frame(maxWidth: .infinity) }
                    .buttonStyle(DSButtonStyle(tint: DS.recarga, fullWidth: true))
                    .disabled(report.daysWithData == 0)
            }
            SaludFootnote("Generado por Pulso con tus propios datos. No es un informe médico.")
        }
    }

    private func levels(_ r: MonthlyReport.Report) -> some View {
        let scores = model.days.filter { $0.day.hasPrefix(month) }.compactMap(\.recovery)
        let counts = DSLevel.allCases.map { l in scores.filter { DSLevel(score: $0) == l }.count }
        return VStack(alignment: .leading, spacing: 10) {
            Text("\(r.daysWithData) días con datos").dsFont(13).foregroundStyle(DS.t3)
            if !scores.isEmpty {
                Text("Días por Recarga").dsFont(15, .semibold).foregroundStyle(DS.t2)
                GeometryReader { g in
                    HStack(spacing: 4) {
                        ForEach(DSLevel.allCases.indices, id: \.self) { i in
                            if counts[i] > 0 {
                                Capsule().fill(DSLevel.allCases[i].mark)
                                    .frame(width: max(8, (g.size.width - 12) * CGFloat(counts[i]) / CGFloat(scores.count)))
                            }
                        }
                    }
                }
                .frame(height: 8)
                HStack(spacing: 0) {
                    ForEach(DSLevel.allCases.indices, id: \.self) { i in
                        VStack(alignment: .leading, spacing: 2) {
                            SaludLegend(mark: .dot(DSLevel.allCases[i].mark), text: DSLevel.allCases[i].word)
                            Text("\(counts[i])").dsFont(20, .semibold).foregroundStyle(DS.t1)
                        }
                        .padding(.leading, i == 0 ? 0 : 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .leading) { if i > 0 { Rectangle().fill(DS.sep).frame(width: 0.5) } }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dsCard(padding: 16)
    }

    private func table(_ r: MonthlyReport.Report) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("Métrica").frame(maxWidth: .infinity, alignment: .leading)
                Text("Este mes").frame(width: 92, alignment: .trailing)
                Text("vs. \(Self.monthName(MonthlyReport.shiftMonth(month, -1)))").frame(width: 96, alignment: .trailing)
            }
            .dsFont(13, .medium).foregroundStyle(DS.t3).padding(.bottom, 10)
            ForEach(r.lines.filter { $0.value != nil }) { l in
                DSDivider()
                HStack {
                    Text(l.title).dsFont(16).foregroundStyle(DS.t1).frame(maxWidth: .infinity, alignment: .leading)
                    Text(Self.fmt(l.value, l.unit)).dsFont(16, .semibold).foregroundStyle(DS.t1).frame(width: 92, alignment: .trailing)
                    Text(Self.delta(l)).dsFont(15, .semibold).foregroundStyle(Self.deltaColor(l)).frame(width: 96, alignment: .trailing)
                }
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(height: 44)
            }
        }
        .dsCard(padding: 16)
    }

    static func title(_ month: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "yyyy-MM"
        guard let d = f.date(from: month) else { return month }
        f.dateFormat = "LLLL yyyy"
        return f.string(from: d).capitalized
    }

    static func monthName(_ month: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "yyyy-MM"
        guard let d = f.date(from: month) else { return month }
        f.dateFormat = "LLLL"
        return f.string(from: d)
    }

    static func fmt(_ v: Double?, _ unit: String) -> String {
        guard let v else { return "–" }
        if unit == "min" || unit == "h" { return DSFmt.duration(unit == "h" ? v * 60 : v) }
        let s = abs(v) >= 1000 ? DSFmt.thousands(v) : (abs(v) < 20 && unit != "%" ? Fmt.dec(v) : "\(Int(v.rounded()))")
        return unit.isEmpty || unit.hasPrefix("/") || unit == "%" ? s : "\(s) \(unit)"
    }

    static func delta(_ l: MonthlyReport.Line) -> String {
        guard let d = l.delta else { return "–" }
        let a = abs(d)
        let s = (l.unit == "min") ? "\(Int(a.rounded())) min" : (a >= 100 ? DSFmt.thousands(a) : (a < 10 ? Fmt.dec(a) : "\(Int(a.rounded()))"))
        return (d >= 0 ? "+" : "−") + s
    }

    static func deltaColor(_ l: MonthlyReport.Line) -> Color {
        guard let d = l.delta, abs(d) > 1e-9 else { return DS.t2 }
        return (d > 0) == l.higherIsBetter ? DSLevel.buena.ink : DSLevel.baja.ink
    }

    @MainActor
    static func renderPDF(_ r: MonthlyReport.Report) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Pulso-informe-\(r.month).pdf")
        let renderer = ImageRenderer(content: MonthlyReportPage(report: r, light: true).frame(width: 595))
        renderer.proposedSize = ProposedViewSize(width: 595, height: nil)
        var ok = false
        renderer.render { size, draw in
            var box = CGRect(x: 0, y: 0, width: 595, height: max(842, size.height))
            guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
            ctx.beginPDFPage(nil)
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            ctx.fill(box)
            ctx.translateBy(x: 0, y: box.height - size.height)
            draw(ctx)
            ctx.endPDFPage()
            ctx.closePDF()
            ok = true
        }
        return ok ? url : nil
    }
}

/// The report itself (on screen in dark, in the PDF on white).
struct MonthlyReportPage: View {
    let report: MonthlyReport.Report
    let light: Bool

    private var fg: Color { light ? .black : .white }
    private var sub: Color { light ? Color(white: 0.4) : Theme.secondary }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("PULSO · INFORME MENSUAL").scaledFont(11, weight: .bold, relativeTo: .caption1).tracking(2).foregroundStyle(sub)
                Text(title).scaledFont(26, weight: .bold, relativeTo: .title1).foregroundStyle(fg)
                Text("\(report.daysWithData) días con datos").font(.caption).foregroundStyle(sub)
            }
            HStack(spacing: 10) {
                pill("\(report.greenDays)", "días en verde", .green)
                pill("\(report.redDays)", "días en rojo", .red)
                pill("\(report.workouts)", "entrenos", .blue)
                pill(Fmt.hm(report.workoutMinutes), "entrenando", .blue)
            }
            VStack(spacing: 0) {
                HStack {
                    Text("Métrica").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Este mes").frame(width: 80, alignment: .trailing)
                    Text("vs anterior").frame(width: 90, alignment: .trailing)
                }
                .font(.caption.bold()).foregroundStyle(sub).padding(.vertical, 6)
                ForEach(report.lines) { l in
                    HStack {
                        Text(l.title).frame(maxWidth: .infinity, alignment: .leading)
                        Text(fmt(l.value, l.unit)).frame(width: 80, alignment: .trailing).monospacedDigit()
                        Text(delta(l)).frame(width: 90, alignment: .trailing).monospacedDigit().foregroundStyle(deltaColor(l))
                    }
                    .font(.subheadline).foregroundStyle(fg)
                    .padding(.vertical, 6)
                    .overlay(alignment: .bottom) { Rectangle().fill(sub.opacity(0.2)).frame(height: 0.5) }
                }
            }
            if !report.topSports.isEmpty {
                Text("Deportes: " + report.topSports.map { "\($0.name) (\($0.count))" }.joined(separator: ", "))
                    .font(.subheadline).foregroundStyle(fg)
            }
            if let b = report.bestDay, let w = report.worstDay {
                Text("Mejor día: \(Fmt.shortDay(b)) · Peor día: \(Fmt.shortDay(w))").font(.subheadline).foregroundStyle(fg)
            }
            Text("Generado por Pulso con tus propios datos. No es un informe médico.").font(.caption2).foregroundStyle(sub)
        }
        .padding(24)
    }

    private var title: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "yyyy-MM"
        guard let d = f.date(from: report.month) else { return report.month }
        f.dateFormat = "LLLL yyyy"
        return f.string(from: d).capitalized
    }

    private func pill(_ v: String, _ k: String, _ c: Color) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.headline.monospacedDigit()).foregroundStyle(fg)
            Text(k).scaledFont(11, relativeTo: .caption1).foregroundStyle(sub)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(c.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
    }

    private func fmt(_ v: Double?, _ unit: String) -> String {
        guard let v else { return "–" }
        let s = abs(v) >= 1000 ? Fmt.thousands(v) : (abs(v) < 20 && unit != "%" ? Fmt.dec(v) : "\(Int(v.rounded()))")
        return unit.isEmpty || unit.hasPrefix("/") ? s : "\(s) \(unit)"
    }

    private func delta(_ l: MonthlyReport.Line) -> String {
        guard let d = l.delta else { return "–" }
        let a = abs(d)
        let s = a >= 100 ? Fmt.thousands(a) : (a < 10 ? Fmt.dec(a) : "\(Int(a.rounded()))")
        return (d >= 0 ? "+" : "−") + s
    }

    private func deltaColor(_ l: MonthlyReport.Line) -> Color {
        guard let d = l.delta, abs(d) > 1e-9 else { return sub }
        return (d > 0) == l.higherIsBetter ? .green : .orange
    }
}
