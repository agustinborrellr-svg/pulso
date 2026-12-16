import SwiftUI
import PulseFeatures
import PulseIntegrations

/// Doble toque (studio E-tu 17): what a double tap on the strap does. Same settings and actions as the old
/// `DoubleTapView` (Salud keeps that one); only the look is the redesign's.
struct TuDoubleTapView: View {
    @EnvironmentObject var model: AppModel
    @State private var url = ""
    @State private var shortcut = ""
    @State private var testResult: String?

    var body: some View {
        DSScreen("Doble toque", back: "Tú") {
            DSGroupLabel("Acción")
            DSGroup(footer: "Si suena una alarma, el doble toque siempre la pospone o la apaga. Pulse solo recibe el toque mientras está conectada a la pulsera (también con el iPhone bloqueado).") {
                ForEach(DoubleTapAction.allCases, id: \.self) { a in
                    TuChoiceRow(icon: Self.icon(a), label: a.label, selected: model.settings.doubleTap == a) {
                        binding(\.doubleTap).wrappedValue = a
                    }
                }
            }
            extra
            DSGroup(footer: model.lastDoubleTapAt == nil
                    ? "Aún sin confirmar en la Pulse Band 5.0: toca dos veces la pulsera y mira si cambia."
                    : "Si tocas dos veces y aquí no cambia, la pulsera no está mandando el gesto.") {
                DSRow(label: "Último doble toque", value: model.lastDoubleTapAt.map { Fmt.relative($0) } ?? "ninguno aún")
            }
            .padding(.top, 8)
        }
        .onAppear {
            url = model.settings.tapURL
            shortcut = model.settings.tapShortcut
        }
        .onDisappear { save() }
    }

    @ViewBuilder
    private var extra: some View {
        switch model.settings.doubleTap {
        case .toggleWorkout:
            DSGroupLabel("Deporte")
            DSGroup {
                DSRow(label: "Deporte") {
                    Picker("Deporte", selection: binding(\.quickSport)) {
                        ForEach(SportCatalog.names, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .tint(DS.t2)
                }
            }
        case .webhook:
            DSGroupLabel("Dirección web")
            DSGroup(footer: "Ideas: un webhook de Home Assistant para abrir la puerta o encender una luz, un applet de IFTTT o un aviso con ntfy o Telegram. Con POST se envía {\"event\":\"double_tap\", \"ts\", \"heart_rate\"}. La dirección se guarda solo en tu iPhone.") {
                DSRow(label: "URL") {
                    TextField("https://…", text: $url)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.trailing)
                        .dsFont(15)
                        .onSubmit { save() }
                }
                DSRow(label: "Método") {
                    Picker("Método", selection: binding(\.tapMethod)) {
                        ForEach(DoubleTapWebhook.Method.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden()
                    .tint(DS.t2)
                }
                DSButtonRow(label: "Guardar y probar") {
                    save()
                    model.fireTapWebhook()
                    testResult = "Enviado: la pulsera vibra 1 vez si ha ido bien y 3 si ha fallado."
                }
                if let testResult {
                    Text(testResult).dsFont(12.5).foregroundStyle(DS.t2).padding(.horizontal, 14).padding(.vertical, 8)
                }
            }
        case .shortcut:
            DSGroupLabel("Atajo")
            DSGroup(footer: "iOS solo deja ejecutar Atajos con la app delante: si Pulse está en segundo plano te llega un aviso y al tocarlo se ejecuta.") {
                DSRow(label: "Nombre") {
                    TextField("Nombre exacto del atajo", text: $shortcut)
                        .textInputAutocapitalization(.never)
                        .multilineTextAlignment(.trailing)
                        .dsFont(15)
                        .onSubmit { save() }
                }
                DSButtonRow(label: "Guardar y probar") {
                    save()
                    model.runTapShortcut()
                }
            }
        case .speakStatus:
            DSGroup(footer: "Te dice tu Recarga, el esfuerzo del día y tu pulso por los auriculares o el altavoz.") {
                DSButtonRow(icon: "speaker.wave.2", label: "Probar") { model.speakStatus() }
            }
            .padding(.top, 8)
        case .scan:
            TuFootnote("Un minuto quieto: la pulsera vibra al empezar y al terminar, y oyes el resultado. Se guarda en el historial de Escanear.")
        default:
            EmptyView()
        }
    }

    static func icon(_ a: DoubleTapAction) -> String {
        switch a {
        case .none: return "nosign"
        case .marker: return "flag.fill"
        case .toggleWorkout: return "figure.run"
        case .lap: return "stopwatch"
        case .breathing: return "wind"
        case .speakStatus: return "mic"
        case .scan: return "waveform.path"
        case .webhook: return "globe"
        case .shortcut: return "hand.point.up.left"
        }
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

/// Acerca de Pulso (studio E-tu 21). Tapping «Versión» 7 times turns on the developer tools and opens Laboratorio.
struct TuAboutView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    @State private var taps = 0

    private var version: String { (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "–" }
    private var build: String? { Bundle.main.infoDictionary?["CFBundleVersion"] as? String }

    var body: some View {
        DSScreen("Acerca de Pulse", back: "Tú") {
            VStack(spacing: 8) {
                Image("Logo")
                    .resizable()
                    .frame(width: 76, height: 76)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .accessibilityHidden(true)
                Text("Pulse").dsFont(24, .bold, relativeTo: .title2).foregroundStyle(DS.t1)
                Text("Versión \(version)\(build.map { " (\($0))" } ?? "")")
                    .dsFont(14).foregroundStyle(DS.t2)
                    .padding(.horizontal, 12).padding(.vertical, 4)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: tapVersion)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)

            DSGroup {
                DSRow(icon: "icloud.slash", label: "Sin cuentas ni servidores", subtitle: "Tus datos no salen del iPhone salvo que los exportes tú.")
                DSRow(icon: "checkmark.shield", label: "Tus datos nunca se borran solos", subtitle: "Copias diarias, semanales y por mes")
                RouteLink(.tu(.comoSeCalcula)) {
                    DSRow(icon: "function", label: "Cada fórmula a la vista", subtitle: "Cómo se calcula cada métrica", chevron: true)
                }
            }
            DSGroup {
                DSRow(icon: "stethoscope", label: "No es un dispositivo médico", subtitle: "Todas las métricas son estimaciones de bienestar.")
                RouteLink(.tu(.privacidad)) {
                    DSRow(icon: "hand.raised", label: "Privacidad", chevron: true)
                }
                if let support = AppInfo.support {
                    Link(destination: support) { DSRow(icon: "questionmark.circle", label: "Soporte", chevron: true) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.top, 8)

            if !model.inDemoSession {
                DSGroup(footer: "Cinco semanas de datos simulados en una base aparte. Tus datos y tu pulsera no se tocan.") {
                    DSButtonRow(icon: "sparkles", label: "Probar con datos de ejemplo") { model.enterDemoSession() }
                        .disabled(model.analyzing)
                }
                .padding(.top, 8)
            }

            if model.settings.labEnabled && !AppMode.storeBuild {
                DSGroupLabel("Desarrollo")
                DSGroup(footer: "Graba los mensajes de la pulsera que Pulse aún no entiende y prueba vibraciones. No hace falta para usar la app.") {
                    RouteLink(.salud(.laboratorio)) { DSRow(icon: "testtube.2", label: "Laboratorio", chevron: true) }
                    DSButtonRow(icon: "eye.slash", label: "Ocultar herramientas de desarrollo") {
                        var s = model.settings
                        s.labEnabled = false
                        model.saveSettings(s)
                    }
                }
            }
        }
    }

    private func tapVersion() {
        // The store build has no hidden tools (App Review guideline 2.3.1).
        guard !AppMode.storeBuild else { return }
        taps += 1
        guard taps >= 7 else { return }
        taps = 0
        if !model.settings.labEnabled {
            var s = model.settings
            s.labEnabled = true
            model.saveSettings(s)
        }
        router.open(.salud(.laboratorio))
    }
}
