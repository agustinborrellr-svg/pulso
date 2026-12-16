import SwiftUI
import UniformTypeIdentifiers
import PulseStore
import PulseAnalytics
import PulseFeatures
import PulseIntegrations

/// The old «Más» screen is now the Tú tab (`YouTab`). Kept as a name for older call sites and its helpers.
struct MoreView: View {
    var body: some View { YouTab() }

    /// "4 días de datos" rather than a raw count of seconds.
    static func storedText(_ seconds: Int) -> String {
        if seconds <= 0 { return "ninguno" }
        let hours = Double(seconds) / 3600
        if hours < 1 { return "\(max(1, seconds / 60)) min" }
        if hours < 48 { return String(format: "%.0f h", hours) }
        return String(format: "%.0f días", hours / 24)
    }

    static func signal(_ rssi: Int) -> String {
        switch rssi {
        case (-60)...: return "Muy cerca"
        case (-75)...: return "Cerca"
        default: return "Lejos"
        }
    }
}

// MARK: - 02 Perfil

struct ProfileEditor: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var profile: Profile
    @State private var manualMax = false

    var body: some View {
        DSScreen("Perfil", back: "Tú") {
            Button("Guardar") {
                var p = profile
                if !manualMax { p.maxHROverride = nil }
                model.saveProfile(p)
                dismiss()
            }
            .buttonStyle(DSButtonStyle(size: .small, gray: true))
        } content: {
            DSGroupLabel("Datos personales")
            DSGroup {
                DSRow(label: "Nombre") {
                    TextField("Tu nombre", text: $profile.name)
                        .multilineTextAlignment(.trailing)
                        .dsFont(15).foregroundStyle(DS.t2)
                        .textInputAutocapitalization(.words)
                }
                stepperRow("Año de nacimiento", String(profile.birthYear),
                           value: Binding(get: { Double(profile.birthYear) }, set: { profile.birthYear = Int($0) }), range: 1930...2015)
                DSRow(label: "Sexo") {
                    DSSegmented(options: [(Sex.male, "Hombre"), (Sex.female, "Mujer"), (Sex.other, "Otro")], selection: $profile.sex)
                        .frame(width: 180)
                }
                stepperRow("Peso", "\(Int(profile.weightKg)) kg", value: $profile.weightKg, range: 35...200)
                stepperRow("Altura", "\(Int(profile.heightCm)) cm", value: $profile.heightCm, range: 120...230)
            }

            DSGroupLabel("Zonas cardiacas")
            DSGroup(footer: "Sin FC manual: 208 − 0,7 × edad (Tanaka). Sube sola si registras un pico mayor.") {
                DSToggleRow(label: "FC máxima manual", isOn: $manualMax)
                if manualMax {
                    stepperRow("FC máxima", "\(profile.maxHROverride ?? 185) lpm",
                               value: Binding(get: { Double(profile.maxHROverride ?? 185) }, set: { profile.maxHROverride = Int($0) }),
                               range: 120...230)
                } else if model.heartRateModel.maxHR > 0 {
                    DSRow(label: "FC máxima estimada", value: "\(Int(model.heartRateModel.maxHR.rounded())) lpm")
                }
            }

            DSGroupLabel("Ciclo")
            DSGroup(footer: "Con la temperatura de la piel por la noche. Orientativo: no sirve como anticonceptivo.") {
                DSToggleRow(label: "Estimar el ciclo menstrual", isOn: $profile.cycleTracking)
            }

            DSGroupLabel("Sueño")
            DSGroup(footer: "Cada noche se ajusta con el esfuerzo del día, la deuda acumulada y las siestas.") {
                stepperRow("Necesidad base", Self.hours(profile.sleepNeedHours),
                           value: $profile.sleepNeedHours, range: 6...10, step: 0.25)
            }
        }
        .onAppear { manualMax = profile.maxHROverride != nil }
    }

    static func hours(_ h: Double) -> String {
        var t = String(format: "%.2f", h)
        while t.hasSuffix("0") { t.removeLast() }
        if t.hasSuffix(".") { t.removeLast() }
        return t.replacingOccurrences(of: ".", with: ",") + " h"
    }

    private func stepperRow(_ label: String, _ value: String, value binding: Binding<Double>, range: ClosedRange<Double>,
                            step: Double = 1) -> some View {
        DSRow(label: label, value: value) {
            TuStepper(value: binding, range: range, step: step)
        }
        .dsRowInset(14)
    }
}

/// The «− | +» pill of the profile editor.
struct TuStepper: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1

    var body: some View {
        HStack(spacing: 0) {
            button("minus", enabled: value - step >= range.lowerBound) { value = max(range.lowerBound, value - step) }
            Rectangle().fill(DS.sep).frame(width: 0.5, height: 16)
            button("plus", enabled: value + step <= range.upperBound) { value = min(range.upperBound, value + step) }
        }
        .background(DS.fill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityValue(String(format: "%g", value))
        .accessibilityAdjustableAction { dir in
            switch dir {
            case .increment: value = min(range.upperBound, value + step)
            case .decrement: value = max(range.lowerBound, value - step)
            @unknown default: break
            }
        }
    }

    private func button(_ icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .bold))
                .foregroundStyle(enabled ? DS.t1 : DS.t3)
                .frame(width: 38, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

// MARK: - 16 Diario de hábitos

struct JournalEditor: View {
    @EnvironmentObject var model: AppModel
    @State private var day = DayKey.string(Date())

    var body: some View {
        DSScreen("Diario", subtitle: "de hábitos", back: "Tú") {
            HStack(spacing: 4) {
                Button { day = DayKey.shift(day, days: -1) } label: {
                    Image(systemName: "chevron.left").font(.system(size: 14, weight: .semibold)).frame(width: 34, height: 34)
                }
                .accessibilityLabel("Día anterior")
                Text(Fmt.dayTitle(day)).dsFont(17, .semibold).frame(minWidth: 70)
                Button { day = DayKey.shift(day, days: 1) } label: {
                    Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).frame(width: 34, height: 34)
                }
                .disabled(day >= DayKey.string(Date()))
                .opacity(day >= DayKey.string(Date()) ? 0.3 : 1)
                .accessibilityLabel("Día siguiente")
            }
            .foregroundStyle(DS.t1)
            .buttonStyle(.plain)
            .padding(.horizontal, 6)
            .background(DS.card, in: Capsule())
            .frame(maxWidth: .infinity)

            Text("Marca lo que hiciste. Con 5 días con y 5 sin, verás cuánto cambia tu Recarga.")
                .dsFont(14).foregroundStyle(DS.t2).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
                .padding(.bottom, 4)

            let entries = model.journal(for: day)
            TuFlowLayout(spacing: 8) {
                ForEach(JournalCatalog.items) { item in
                    let on = (entries[item.key] ?? 0) > 0
                    Button {
                        model.setJournal(day: day, key: item.key, on: !on)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: item.icon).font(.system(size: 12, weight: .semibold))
                            Text(item.label).dsFont(14, .semibold).lineLimit(1)
                        }
                        .foregroundStyle(on ? DS.bg : DS.t1)
                        .padding(.horizontal, 13)
                        .frame(height: 36)
                        .background(on ? DS.t1 : DS.card, in: Capsule())
                        .overlay(Capsule().strokeBorder(on ? Color.clear : DS.hair, lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }

            DSGroupLabel("Lo que ya sabe Pulse")
            DSGroup {
                RouteLink(.salud(.comportamientos)) {
                    DSRow(icon: "function", label: "Qué te afecta", subtitle: "En Salud → Análisis", chevron: true)
                }
            }
        }
    }
}

/// Wrapping row layout for chips.
struct TuFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let h = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for i in row.items {
                let s = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
                x += s.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for i in subviews.indices {
            let s = subviews[i].sizeThatFits(.unspecified)
            if !rows[rows.count - 1].items.isEmpty, rows[rows.count - 1].width + spacing + s.width > width {
                rows.append(Row())
            }
            var r = rows[rows.count - 1]
            r.width += (r.items.isEmpty ? 0 : spacing) + s.width
            r.height = max(r.height, s.height)
            r.items.append(i)
            rows[rows.count - 1] = r
        }
        return rows.filter { !$0.items.isEmpty }
    }
}

// MARK: - 09 Guía de emparejamiento

struct PairingGuideView: View {
    var body: some View {
        DSScreen("Emparejar", back: "Pulsera") {
            DSGroupLabel("Primera vez")
            DSGroup {
                TuStepRow(n: 1, title: "Libera la pulsera", text: "Solo admite un emparejamiento: desvincúlala de la otra app (o desinstala esa app).")
                TuStepRow(n: 2, title: "Olvida el emparejamiento antiguo", text: "Ajustes → Bluetooth → (i) → Omitir dispositivo.")
                TuStepRow(n: 3, title: "Modo emparejamiento", text: "Toca la pulsera varias veces seguidas hasta que parpadee en azul.")
                TuStepRow(n: 4, title: "Elígela en Pulse", text: "Tú → Pulsera → Avanzado → Vincular, elige la tuya por su nombre y acepta la solicitud de iOS.")
            }
            DSGroupLabel("Bueno saber")
            DSGroup(footer: "Pulse ajusta el reloj de la pulsera al conectar (sin reloj no guarda datos), descarga lo que tiene guardado y solo entonces confirma cada bloque. Mantén Pulse en segundo plano: iOS reconecta solo cuando la pulsera está cerca.") {
                DSRow(icon: "checkmark.shield", label: "Nunca envía borrado, firmware ni reinicio")
                DSRow(icon: "internaldrive", label: "Guarda hasta ~14 días sin el iPhone")
                DSRow(icon: "arrow.clockwise", label: "Si falla: Bluetooth off/on y repite 2 y 3")
            }
        }
    }
}

// MARK: - 08 Registro de conexión

struct ConnectionLogView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let lines = Array(model.log.reversed())
        DSScreen("Registro", back: "Pulsera") {
            if !lines.isEmpty {
                ShareLink(item: model.log.joined(separator: "\n")) { DSCircleButton(icon: "square.and.arrow.up") }
                    .accessibilityLabel("Compartir registro")
            }
        } content: {
            if lines.isEmpty {
                DSEmptyState(icon: "list.bullet", title: "Sin eventos todavía",
                             message: "Aquí aparece cada paso de la conexión con la pulsera desde que abriste la app.")
            } else {
                DSGroupLabel("Desde que abriste la app", note: "\(lines.count) eventos")
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                        let parts = split(line)
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(parts.0).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(DS.t3)
                            Text(parts.1).font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundStyle(DS.t1)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        if i < lines.count - 1 { DSDivider(inset: 14) }
                    }
                }
                .background(DS.card, in: RoundedRectangle(cornerRadius: DS.radius, style: .continuous))
                .textSelection(.enabled)
            }
        }
    }

    private func split(_ line: String) -> (String, String) {
        guard let r = line.range(of: "  ") else { return ("", line) }
        return (String(line[..<r.lowerBound]), String(line[r.upperBound...]))
    }
}

// MARK: - 20 Cómo se calcula

struct MethodologyView: View {
    @State private var open: String? = "Recarga"

    private struct Item {
        let icon: String
        let color: Color
        let title: String
        let summary: String
        let text: String
    }

    private let items: [Item] = [
        Item(icon: "circle.dashed", color: DS.recarga, title: "Recarga", summary: "VFC, FC en reposo y sueño frente a tu normal",
             text: "Curva logística (0–100 %) de tres datos de la noche: tu VFC y tu FC en reposo frente a tus líneas base (28 noches, con más peso a las recientes) y cuánto de tu necesidad de sueño cubriste. La respiración, la temperatura y la SpO₂ se muestran, pero no cuentan en el %. Necesita 4 noches para calibrar. Verás cuánto suma o resta cada factor en «Qué ha influido»."),
        Item(icon: "gauge.open.with.lines.needle.33percent", color: DS.act, title: "Esfuerzo", summary: "Minutos por zona de tu reserva de FC · 0–21",
             text: "Carga cardiovascular por minuto según tu reserva de FC (Karvonen): nada por debajo del 15 %, muy poco entre el 15 y el 40 % (el día a día) y, desde el 40 %, +1 por cada 10 % adicional (estilo Edwards). Se comprime con un logaritmo: cuesta mucho más pasar de 17 a 18 que de 4 a 5."),
        Item(icon: "moon.fill", color: DS.sueno, title: "Sueño y fases", summary: "Quietud, pulso y VFC por minuto",
             text: "Quietud (acelerómetro), caída de la FC y el propio estado de sueño de la pulsera detectan el periodo. Las fases (despierto/ligero/profundo/REM) salen de FC, variabilidad de FC, VFC y movimiento por minuto, suavizadas con un modelo oculto de Markov (Viterbi)."),
        Item(icon: "waveform.path.ecg", color: DS.cor, title: "VFC", summary: "RMSSD de la noche, en ventanas de 5 min",
             text: "Raíz cuadrática media de las diferencias entre latidos consecutivos (Task Force 1996), tras filtrar artefactos (±20 % de la mediana local). Solo se usan pares de latidos consecutivos reales. El valor nocturno es la media de ventanas de 5 minutos cada 30 segundos durante todo el sueño, sin los ratos despierto, con más peso al sueño profundo y al final de la noche."),
        Item(icon: "heart.fill", color: DS.cor, title: "FC en reposo", summary: "Media en sueño profundo",
             text: "Media de la FC en esas mismas ventanas de sueño profundo (si no hay, el percentil 10 de la noche)."),
        Item(icon: "lungs.fill", color: DS.cons, title: "Respiración", summary: "Del ritmo cardiaco, en sueño no REM",
             text: "Arritmia sinusal respiratoria: el ritmo cardiaco se acelera al inspirar. Se busca la frecuencia dominante (0,2–0,5 Hz) del tacograma R-R remuestreado a 4 Hz, solo en sueño no REM."),
        Item(icon: "wind", color: DS.bien, title: "Estrés", summary: "Pulso que el movimiento no explica · 0–3",
             text: "Minuto a minuto, el pulso adicional que el movimiento no explica (y la VFC con la muñeca casi quieta), frente a tu referencia de calma de las últimas 2 semanas (tus ratos quieto y despierto). La media del día, la de cada hora y el estrés alto (2 o más) cuentan solo los minutos despierto, sin entrenos ni los 90 min posteriores, ni el sueño."),
        Item(icon: "flame.fill", color: DS.act, title: "Calorías", summary: "Metabolismo basal + Keytel con tu pulso",
             text: "Metabolismo basal Mifflin-St Jeor en reposo y ecuación de Keytel (2005) cuando la FC indica actividad."),
        Item(icon: "bed.double.fill", color: DS.sueno, title: "Necesidad de sueño", summary: "Tu base + esfuerzo + deuda − siestas",
             text: "Tu base (8 h por defecto) + extra por el esfuerzo del día (1,7 / (1 + e^((17 − esfuerzo)/3,5)) horas: unos 12 min con 10, 51 con 17, 77 con 21) + parte de la deuda reciente − siestas."),
        Item(icon: "figure.run", color: DS.act, title: "VO₂máx", summary: "Jurca 2005, o tus carreras",
             text: "Modelo de Jurca 2005: sexo, edad, IMC, FC en reposo y minutos de ejercicio aeróbico; con 3+ carreras, desde ellas. Orientativo."),
        Item(icon: "chart.bar.fill", color: DS.act, title: "Carga de entrenamiento", summary: "Aguda 7 días frente a crónica 28",
             text: "La carga de cada día son los minutos en cada zona de FC por el número de la zona (en los días importados, sin zonas, se estima desde el esfuerzo). La carga aguda es la media de los últimos 7 días (fatiga) y la crónica la de los últimos 28 (forma). Su cociente indica si subes carga a buen ritmo (1,0–1,3) o demasiado deprisa (1,5 o más)."),
        Item(icon: "thermometer.medium", color: DS.cons, title: "Posible enfermedad", summary: "Varias constantes fuera a la vez",
             text: "Se avisa cuando varias constantes de la noche se salen a la vez de tu línea base: temperatura +0,5 °C o más, FC en reposo +4 lpm o más, respiración +0,8 rpm o VFC muy baja (la SpO₂ no cuenta hasta confirmar su lectura). Suele adelantarse 1–2 días a los síntomas."),
        Item(icon: "alarm.fill", color: DS.sueno, title: "Alarma inteligente", summary: "Despierta en sueño ligero",
             text: "En la ventana elegida, Pulse descarga cada 2–3 minutos lo último de la pulsera y despierta cuando detecta sueño ligero: movimiento, la pulsera te marca despierto, el pulso sube sobre el mínimo de la noche o se vuelve irregular (REM)."),
        Item(icon: "moon.haze.fill", color: DS.sueno, title: "Hora de acostarse", summary: "Necesidad ÷ eficiencia, hacia atrás",
             text: "Tu necesidad de esta noche dividida entre tu eficiencia de sueño habitual, más 15 minutos para dormirte, contada hacia atrás desde tu próxima alarma (o tu hora habitual de despertar)."),
        Item(icon: "waveform.path.ecg.rectangle", color: DS.cor, title: "ECG", summary: "Latidos, onda P e irregularidad",
             text: "Detección de latidos tipo Pan-Tompkins, latido medio para medir la calidad de la señal y buscar la onda P, e irregularidad de los intervalos R-R. Ritmo irregular = intervalos caóticos y sin onda P. Es orientativo y no sustituye a un médico."),
        Item(icon: "sensor.tag.radiowaves.forward", color: DS.t2, title: "Datos de la pulsera", summary: "Cada segundo, por Bluetooth",
             text: "Cada segundo la pulsera guarda FC, intervalos R-R, gravedad y movimiento, temperatura de la piel, SpO₂ (de noche), pasos y su propio estado de sueño. Pulse lo descarga por Bluetooth con el protocolo documentado por la comunidad open source y lo guarda en el iPhone."),
        Item(icon: "lock.fill", color: DS.t2, title: "Privacidad", summary: "Sin cuentas, sin servidores",
             text: "Sin cuentas, sin servidores, sin analítica. Tus datos no salen del iPhone salvo que los exportes tú o conectes Strava (solo se envían los entrenos)."),
    ].filter { !AppMode.storeBuild || $0.title != "ECG" }

    var body: some View {
        DSScreen("Cómo se calcula", back: "Tú") {
            DSGroup(footer: "Pulse no es un dispositivo médico: todas las métricas son estimaciones de bienestar.") {
                ForEach(items, id: \.title) { item in
                    row(item)
                }
            }
        }
    }

    private func row(_ item: Item) -> some View {
        let isOpen = open == item.title
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { open = isOpen ? nil : item.title }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: item.icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(item.color).frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).dsFont(16, .medium).foregroundStyle(DS.t1)
                        Text(item.summary).dsFont(13).foregroundStyle(DS.t2).lineLimit(isOpen ? 3 : 1)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.system(size: 13, weight: .bold)).foregroundStyle(DS.t3)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .accessibilityHint(isOpen ? "Ocultar" : "Ver cómo se calcula")
            if isOpen {
                Text(item.text).dsFont(14.5).foregroundStyle(DS.t1.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 34)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

struct OnboardingView: View {
    @EnvironmentObject var model: AppModel
    let onDone: () -> Void
    @State private var page: Int

    init(startPage: Int = 0, onDone: @escaping () -> Void) {
        self.onDone = onDone
        _page = State(initialValue: startPage)
    }
    @State private var profile = Profile()
    @State private var importing = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                TabView(selection: $page) {
                    welcome.tag(0)
                    profileForm.tag(1)
                    history.tag(2)
                    pairing.tag(3)
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                Button {
                    if page < 3 {
                        withAnimation { page += 1 }
                    } else {
                        model.saveProfile(profile)
                        model.hasOnboarded = true
                        NotificationService.shared.requestAuthorization()
                        onDone()
                    }
                } label: {
                    Text(page < 3 ? "Siguiente" : "Empezar")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(PrimaryCapsuleStyle())
                .padding(.horizontal)
                .padding(.bottom)
            }
            .background(PulseBackground())
        }
        .preferredColorScheme(.dark)
        .onAppear { profile = model.profile }
        .sheet(isPresented: $importing) {
            NavigationStack { WhoopImportView(back: "Bienvenida") }
                .preferredColorScheme(.dark)
        }
    }

    private var welcome: some View {
        VStack(spacing: 18) {
            Spacer()
            Image("Logo")
                .resizable()
                .frame(width: 120, height: 120)
                .clipShape(RoundedRectangle(cornerRadius: 27, style: .continuous))
                .shadow(color: Theme.red.opacity(0.4), radius: 20)
            Text("Pulse").font(.largeTitle.bold())
            Text("Tu Pulse Band, sin la nube. Recuperación, esfuerzo, sueño y estrés calculados en tu iPhone, con cada fórmula a la vista.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.secondary)
                .padding(.horizontal, 24)
            Spacer()
            // Without a strap (or to look first): five weeks of sample data in a database of its own.
            Button("Probar con datos de ejemplo") {
                model.enterDemoSession()
                onDone()
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(DS.t2)
            .padding(.bottom, 8)
            .accessibilityHint("Abre Pulse con datos simulados, sin pulsera. Tus datos no se tocan.")
        }
    }

    private var profileForm: some View {
        Form {
            Group {
            Section {
                TextField("Nombre", text: $profile.name)
                Stepper("Año de nacimiento: \(String(profile.birthYear))", value: $profile.birthYear, in: 1930...2015)
                Picker("Sexo", selection: $profile.sex) {
                    Text("Hombre").tag(Sex.male)
                    Text("Mujer").tag(Sex.female)
                    Text("Otro").tag(Sex.other)
                }
                Stepper("Peso: \(Int(profile.weightKg)) kg", value: $profile.weightKg, in: 35...200)
                Stepper("Altura: \(Int(profile.heightCm)) cm", value: $profile.heightCm, in: 120...230)
            } header: {
                Text("Sobre ti")
            } footer: {
                Text("Se usa para zonas cardiacas, calorías y VO₂máx. Puedes cambiarlo luego.")
            }
                    }
            .listRowBackground(Theme.card)
        }
        .pulseList()
        .scrollContentBackground(.hidden)
    }

    /// Optional: bring the history of the previous app (never named) so Pulse knows your normal values from day one.
    private var history: some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer()
            Image(systemName: "square.and.arrow.down")
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(.white)
            Text("¿Vienes de otra app?").font(.title2.bold())
            Text("Trae tu historial: exporta tus datos en tu app anterior y sube aquí el archivo que te dé. Pulse reconoce el formato solo y conoce tus valores normales desde el primer día.")
                .foregroundStyle(Theme.secondary)
            Button { importing = true } label: {
                Label("Importar mi historial", systemImage: "square.and.arrow.down")
                    .font(.headline)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Theme.card, in: Capsule())
            }
            .buttonStyle(.plain)
            Text("Opcional. Puedes hacerlo luego en Tú → Importar historial.")
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var pairing: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                StrapIllustration(ledBlue: true, showSensors: false, tapHint: true)
                    .frame(height: 220)
                Text("Emparejar, cuando quieras").font(.title2.bold())
                Text("Pulse no se conecta a ninguna pulsera por su cuenta. Cuando quieras, toca el icono de la pulsera arriba a la derecha en Inicio y sigue los pasos.")
                    .foregroundStyle(Theme.secondary)
                Label("Usa una pulsera que no esté vinculada a otra app (solo admite un emparejamiento).", systemImage: "1.circle.fill")
                Label("En Ajustes → Bluetooth, omite la pulsera si aparece.", systemImage: "2.circle.fill")
                Label("Toca la pulsera varias veces hasta que parpadee en azul.", systemImage: "3.circle.fill")
                Label("Elígela en la lista y acepta la solicitud de emparejamiento de iOS.", systemImage: "4.circle.fill")
            }
            .padding(24)
        }
        .pulseScrollBottom()
    }
}

// MARK: - 14 Copias y almacenamiento

/// What «datos por segundo» are, how much room they take, the automatic copies and the data actions (copy,
/// restore, erase). The erase keeps its iOS confirmation and the full copy the model makes before it.
struct StorageView: View {
    @EnvironmentObject var model: AppModel
    @State private var usage: TuStorage.Usage?
    @State private var backupURL: URL?
    @State private var restoring = false
    @State private var confirmErase = false
    @State private var confirmClearDemo = false

    var body: some View {
        DSScreen("Copias", subtitle: "y almacenamiento", back: "Tú") {
            if let u = usage { usageCard(u) }

            DSGroupLabel("Guardar datos por segundo")
            DSGroup(footer: "La pulsera mide cada segundo: pulso, latidos, movimiento, temperatura, SpO₂ y pasos. Con esos datos Pulse recalcula el historial cuando mejoran los algoritmos. Si eliges un límite, lo antiguo solo sale de la app cuando su mes ya está archivado en Copias de seguridad, que se guarda para siempre. Puntuaciones, sueños, entrenos, diario e importaciones se guardan siempre.") {
                ForEach([(0, "Siempre"), (365, "1 año"), (120, "120 días"), (30, "30 días")], id: \.0) { opt in
                    TuChoiceRow(label: opt.1, subtitle: opt.0 == 0 ? "Recomendado · unos 4–5 MB al día" : nil,
                                selected: model.profile.rawRetentionDays == opt.0) {
                        var p = model.profile
                        p.rawRetentionDays = opt.0
                        model.saveProfile(p)
                    }
                }
            }

            DSGroupLabel("Copias automáticas")
            DSGroup(footer: "Están en Archivos → En mi iPhone → Pulse → Copias de seguridad. Las ligeras entran en la copia de iCloud del iPhone; los archivos grandes no.") {
                DSRow(icon: "externaldrive", label: "Diaria", subtitle: "Ligera · se guardan \(BackupPolicy.keepDaily)",
                      value: usage?.latest[.daily].map(TuStorage.when))
                DSRow(icon: "externaldrive", label: "Semanal", subtitle: "Todo + segundos del mes · \(BackupPolicy.keepWeekly)",
                      value: usage?.latest[.weekly].map(TuStorage.when))
                DSRow(icon: "externaldrive", label: "Mes cerrado", subtitle: "Segundos del mes · para siempre",
                      value: usage?.lastMonth)
                DSRow(icon: "externaldrive", label: "Antes de importar o borrar", subtitle: "Copia de seguridad · \(BackupPolicy.keepSafety)",
                      value: usage?.latest[.safety].map(TuStorage.when))
                if let dir = AppModel.backupsFolder,
                   let path = dir.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                   let url = URL(string: "shareddocuments://" + path) {
                    Link(destination: url) { DSRow(icon: "folder", label: "Abrir en Archivos", chevron: true) }
                        .buttonStyle(.plain)
                }
            }

            DSGroupLabel("Copia manual")
            DSGroup {
                if let url = backupURL {
                    ShareLink(item: url) {
                        DSRow(icon: "square.and.arrow.up", label: "Guardar la copia", subtitle: "Archivos, iCloud Drive…", chevron: true)
                    }
                    .buttonStyle(.plain)
                } else {
                    DSButtonRow(icon: "externaldrive.badge.plus", label: "Crear copia de seguridad") { backupURL = model.makeBackup() }
                }
                Button { restoring = true } label: {
                    DSRow(icon: "arrow.counterclockwise", label: "Restaurar una copia", subtitle: "Antes se guarda una copia de lo actual")
                }
                .buttonStyle(.plain)
                .fileImporter(isPresented: $restoring, allowedContentTypes: [.data, .item]) { result in
                    if case .success(let url) = result { _ = model.stageRestore(from: url) }
                }
            }

            DSGroup(footer: "Todo se guarda en tu iPhone y nunca se borra solo.") {
                if model.inDemoSession {
                    DSButtonRow(icon: "xmark.circle", label: "Salir del modo de prueba") { model.exitDemoSession() }
                } else if model.demoActive {
                    Button { confirmClearDemo = true } label: {
                        DSRow(icon: "sparkles", iconColor: DSLevel.baja.ink, label: "Quitar datos de ejemplo", destructive: true)
                    }
                    .buttonStyle(.plain)
                    .confirmationDialog("Los datos de ejemplo están mezclados con los tuyos: quitarlos borra todo lo guardado en Pulse. Antes se hace una copia completa en Archivos → Copias de seguridad.",
                                        isPresented: $confirmClearDemo, titleVisibility: .visible) {
                        Button("Borrar todo", role: .destructive) { model.clearDemo() }
                    }
                }
                if !model.inDemoSession {
                    Button { confirmErase = true } label: {
                        DSRow(icon: "trash", iconColor: DSLevel.baja.ink, label: "Borrar todos mis datos", destructive: true)
                    }
                    .buttonStyle(.plain)
                    .confirmationDialog("Se borrarán todos los datos del iPhone. No se puede deshacer.", isPresented: $confirmErase, titleVisibility: .visible) {
                        Button("Borrar todo", role: .destructive) { model.eraseEverything() }
                    } message: {
                        Text("Antes se hace una copia completa.")
                    }
                }
            }
            .padding(.top, 8)
        }
        .onAppear(perform: refresh)
    }

    private func refresh() {
        let folder = AppModel.backupsFolder
        DispatchQueue.global(qos: .userInitiated).async {
            let u = TuStorage.usage(folder: folder)
            DispatchQueue.main.async { usage = u }
        }
    }

    private func usageCard(_ u: TuStorage.Usage) -> some View {
        let total = max(u.total, 1)
        let parts: [(String, Int64, Color)] = [("Datos", u.db, DS.t1), ("Copias", u.copies, DS.t2), ("Archivo", u.archives, DS.t3)]
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                let (num, unit) = TuStorage.split(u.total)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(num).dsFont(34, .semibold, relativeTo: .largeTitle).foregroundStyle(DS.t1)
                    Text(unit).dsFont(15, .medium).foregroundStyle(DS.t2)
                }
                Text("en este iPhone").dsFont(13).foregroundStyle(DS.t2)
            }
            GeometryReader { g in
                HStack(spacing: 3) {
                    ForEach(parts.filter { $0.1 > 0 }, id: \.0) { p in
                        Capsule().fill(p.2).frame(width: max(4, (g.size.width - 6) * CGFloat(p.1) / CGFloat(total)))
                    }
                }
            }
            .frame(height: 8)
            HStack(spacing: 12) {
                ForEach(parts, id: \.0) { p in
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 2).fill(p.2).frame(width: 8, height: 8)
                        Text(p.0).dsFont(12).foregroundStyle(DS.t2)
                        Text(TuStorage.short(p.1)).dsFont(12, .semibold).foregroundStyle(DS.t1)
                    }
                    .lineLimit(1).minimumScaleFactor(0.8)
                }
            }
        }
        .dsCard(padding: 16)
        .accessibilityElement(children: .combine)
    }
}

/// Sizes and dates of the database and the copies in «Copias de seguridad».
enum TuStorage {
    struct Usage {
        var db: Int64 = 0
        var copies: Int64 = 0
        var archives: Int64 = 0
        var latest: [BackupPolicy.Kind: Date] = [:]
        var lastMonth: String?
        var total: Int64 { db + copies + archives }
    }

    static func usage(folder: URL?) -> Usage {
        var u = Usage()
        u.db = (try? PulseDatabase.defaultPath()).map { PulseDatabase.diskSize(path: $0) } ?? 0
        var months: [String] = []
        if let dir = folder, let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) {
            for name in names {
                guard let c = BackupPolicy.parse(name) else { continue }
                let bytes = PulseDatabase.diskSize(path: dir.appendingPathComponent(name).path)
                if c.kind == .archive {
                    u.archives += bytes
                    if let m = c.month { months.append(m) }
                } else {
                    u.copies += bytes
                }
                if c.kind != .archive, (u.latest[c.kind] ?? .distantPast) < c.date { u.latest[c.kind] = c.date }
            }
        }
        if let m = months.max(), let d = DayKey.date(m + "-01") {
            let f = FormatterCache.date("LLLL", locale: "es_ES")
            u.lastMonth = f.string(from: d)
        }
        return u
    }

    /// "hoy 03:12", "ayer", "dom 15", "hace 5 días".
    static func when(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "hoy \(Fmt.clock(d))" }
        if cal.isDateInYesterday(d) { return "ayer" }
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: Date())).day ?? 0
        if days < 7 {
            let f = FormatterCache.date("EEE d", locale: "es_ES")
            return f.string(from: d).replacingOccurrences(of: ".", with: "")
        }
        return "hace \(days) días"
    }

    /// "272" + "MB".
    static func split(_ bytes: Int64) -> (String, String) {
        let s = short(bytes)
        let parts = s.split(separator: " ", maxSplits: 1).map(String.init)
        return (parts.first ?? s, parts.count > 1 ? parts[1] : "")
    }

    static func short(_ bytes: Int64) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f.string(fromByteCount: bytes).replacingOccurrences(of: "\u{00A0}", with: " ")
    }
}
