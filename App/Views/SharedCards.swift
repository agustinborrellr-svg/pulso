import SwiftUI
import Charts
import PulseStore
import PulseAnalytics
import PulseFeatures
import PulseIntelligence

/// Cards from the first home screen that other screens still use.

/// "Why is my recovery X?" — every contributor with its signed impact.
struct RecoveryBreakdown: View {
    let day: DaySummary

    var body: some View {
        if !day.contributors.isEmpty {
            Card {
                SectionTitle(title: "Por qué", subtitle: day.calibrating ? "Calibrando tus líneas base (4 noches)" : "Comparado con tus últimas 2–4 semanas")
                ForEach(day.contributors) { c in
                    HStack {
                        Text(c.label).dsFont(15, relativeTo: .subheadline).foregroundStyle(DS.t1)
                        Spacer()
                        Text(valueText(c)).dsFont(15, relativeTo: .subheadline).foregroundStyle(DS.t2)
                        ImpactBar(impact: c.impact).frame(width: 70, height: 8)
                    }
                }
            }
        }
    }

    private func valueText(_ c: Contributor) -> String {
        let v = c.value.map { c.unit == "°C" ? String(format: "%+.2f", $0) : String(format: "%.0f", $0) } ?? "–"
        if let b = c.baseline, c.unit != "°C" {
            return "\(v) / \(String(format: "%.0f", b)) \(c.unit)"
        }
        return "\(v) \(c.unit)"
    }
}

struct ImpactBar: View {
    let impact: Double

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width / 2
            let len = min(w, CGFloat(abs(impact)) * w / 1.2)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08))
                Rectangle().fill(Color.white.opacity(0.25)).frame(width: 1).offset(x: w)
                Capsule()
                    .fill(impact >= 0 ? Theme.green : Theme.red)
                    .frame(width: max(2, len))
                    .offset(x: impact >= 0 ? w : w - len)
            }
        }
    }
}

/// Tonight's alarm, and big snooze / stop buttons while it rings.
struct AlarmBanner: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if let status = model.alarmStatus {
            Card(padding: 14) {
                HStack(spacing: 10) {
                    Image(systemName: model.alarmRinging ? "alarm.waves.left.and.right.fill" : "alarm")
                        .font(.title3)
                        .foregroundStyle(model.alarmRinging ? Theme.yellow : Theme.sleep)
                        .symbolEffect(.pulse, isActive: model.alarmRinging)
                    Text(status).dsFont(13, relativeTo: .footnote).foregroundStyle(DS.t1)
                    Spacer(minLength: 0)
                }
                if model.alarmRinging {
                    HStack {
                        Button {
                            model.alarmSnooze()
                        } label: {
                            Label("Posponer", systemImage: "zzz").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        Button {
                            model.alarmStop()
                        } label: {
                            Label("Apagar", systemImage: "stop.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.green)
                    }
                }
            }
        }
    }
}
