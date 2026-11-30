import SwiftUI
import PulsoFeatures

/// Avisos (studio E-tu 10): which alerts to receive, which also vibrate the strap, their thresholds and quiet hours.
struct NotificationsView: View {
    @EnvironmentObject var model: AppModel
    @State private var prefs = AlertPreferences()
    @State private var quietStart = Date()
    @State private var quietEnd = Date()
    @State private var loaded = false

    private let groups: [(String, [AlertKind])] = [
        ("Cada día", [.morningReport, .bedtime, .caffeine, .weekly]),
        ("Salud", [.illness, .trend, .stress]),
        ("Actividad", [.strainReached, .overreaching, .inactivity]),
        ("Pulsera", [.batteryLow, .offWrist, .syncStale]),
    ]

    var body: some View {
        DSScreen("Avisos", back: "Tú") {
            ForEach(groups, id: \.0) { group in
                DSGroupLabel(group.0)
                DSGroup {
                    ForEach(group.1, id: \.self) { kind in row(kind) }
                }
            }

            DSGroupLabel("Ajustes")
            DSGroup {
                stepper("Aviso de dormir", "\(prefs.bedtimeLeadMinutes) min antes", value: $prefs.bedtimeLeadMinutes, range: 0...120, step: 15)
                stepper("Sin pulsera tras", "\(prefs.offWristMinutes) min", value: $prefs.offWristMinutes, range: 15...240, step: 15)
                stepper("Quieto tras", "\(prefs.inactivityMinutes) min", value: $prefs.inactivityMinutes, range: 30...180, step: 15)
                stepper("Batería baja", "\(prefs.batteryThreshold) %", value: $prefs.batteryThreshold, range: 5...50, step: 5)
            }

            DSGroupLabel("Horas de silencio")
            DSGroup(footer: "Los avisos que pueden esperar (batería, tendencias…) se guardan hasta el final de las horas de silencio. El informe al despertar, la hora de acostarse y las alarmas no se ven afectados.") {
                DSRow(icon: "moon", label: "Desde") {
                    DatePicker("Desde", selection: $quietStart, displayedComponents: .hourAndMinute).labelsHidden()
                }
                DSRow(icon: "sunrise", label: "Hasta") {
                    DatePicker("Hasta", selection: $quietEnd, displayedComponents: .hourAndMinute).labelsHidden()
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            prefs = model.alertPrefs
            quietStart = Self.date(minutes: prefs.quietStart)
            quietEnd = Self.date(minutes: prefs.quietEnd)
        }
        .onDisappear { save() }
    }

    private func row(_ kind: AlertKind) -> some View {
        let on = prefs.isOn(kind)
        let buzz = prefs.buzzes(kind)
        return HStack(spacing: 12) {
            Image(systemName: kind.icon).font(.system(size: 16)).foregroundStyle(on ? DS.t2 : DS.t3).frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(kind.label).dsFont(16).foregroundStyle(on ? DS.t1 : DS.t2).lineLimit(1).minimumScaleFactor(0.85)
                if on {
                    // A compact chip instead of a second switch (two switches stacked looked like one).
                    Button { prefs.strapBuzz[kind] = !buzz } label: {
                        HStack(spacing: 4) {
                            Image(systemName: buzz ? "checkmark.circle.fill" : "circle").font(.system(size: 11, weight: .semibold))
                            Text(buzz ? "Vibra la pulsera" : "Vibrar también la pulsera").dsFont(12.5, .medium)
                        }
                        .foregroundStyle(buzz ? DSLevel.buena.ink : DS.t3)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Vibrar también la pulsera")
                    .accessibilityValue(buzz ? "Sí" : "No")
                }
            }
            Spacer(minLength: 8)
            Toggle(kind.label, isOn: Binding(get: { prefs.isOn(kind) }, set: { prefs.enabled[kind] = $0 }))
                .labelsHidden()
                .tint(DSLevel.buena.mark)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: on ? 60 : 50)
    }

    private func stepper(_ label: String, _ value: String, value binding: Binding<Int>, range: ClosedRange<Int>, step: Int) -> some View {
        DSRow(label: label, value: value) {
            TuStepper(value: Binding(get: { Double(binding.wrappedValue) }, set: { binding.wrappedValue = Int($0) }),
                      range: Double(range.lowerBound)...Double(range.upperBound), step: Double(step))
        }
    }

    private func save() {
        let s = Calendar.current.dateComponents([.hour, .minute], from: quietStart)
        let e = Calendar.current.dateComponents([.hour, .minute], from: quietEnd)
        prefs.quietStart = (s.hour ?? 23) * 60 + (s.minute ?? 0)
        prefs.quietEnd = (e.hour ?? 7) * 60 + (e.minute ?? 0)
        model.saveAlertPrefs(prefs)
    }

    static func date(minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }
}
