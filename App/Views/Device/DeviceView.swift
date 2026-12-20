import SwiftUI
import PulseStore
import PulseFeatures

/// Pulsera (studio E-tu 03 Estado / 04 Avanzado): battery, connection, the strap's own data and its tools.
/// Only the UI changed in the redesign: the actions call the same model methods as before.
struct DeviceView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var liveFeed = AppModel.shared.live
    @State private var tab: Int
    @State private var confirmForget = false
    @State private var diagnosticsURL: URL?
    @State private var preparingDiagnostics = false
    @State private var pairing = false

    init(tab: Int = 0) {
        _tab = State(initialValue: tab)
    }

    var body: some View {
        screen.liveWhileVisible("device")
    }

    private var screen: some View {
        DSScreen("Pulsera", back: "Tú") {
            RouteLink(.tu(.guiaEmparejamiento)) { DSCircleButton(icon: "info") }
                .accessibilityLabel("Guía de emparejamiento")
        } content: {
            hero
            DSSegmented(options: [(0, "Estado"), (1, "Avanzado")], selection: $tab, height: 34)
                .padding(.bottom, 4)
            if tab == 0 { status } else { advanced }
        }
        .fullScreenCover(isPresented: $pairing) { PairingFlowView() }
    }

    private var connected: Bool { model.strapState.isConnected }
    private var modelName: String { TuBand.modelName(model) }
    private var syncing: Bool {
        if case .syncing = model.strapState { return true }
        return false
    }

    /// The band with its battery and a vertical gauge.
    private var hero: some View {
        HStack(alignment: .center, spacing: 8) {
            StrapIllustration(metallic: model.identity.isMG)
                .frame(width: 120, height: 150)
                .frame(maxWidth: .infinity)
                .frame(height: 190)
                .clipped()
                .accessibilityHidden(true)
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .trailing, spacing: 4) {
                    if let b = model.battery {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text("\(Int(b))").dsFont(52, .semibold, relativeTo: .largeTitle, maxScale: 1.2)
                            Text("%").dsFont(18, .medium).foregroundStyle(DS.t2)
                        }
                        .foregroundStyle(DS.t1)
                        if model.charging == true {
                            Label("Cargando", systemImage: "bolt.fill").dsFont(13, .semibold).foregroundStyle(DSLevel.buena.ink)
                        }
                    } else {
                        Text("–").dsFont(52, .semibold, relativeTo: .largeTitle, maxScale: 1.2).foregroundStyle(DS.t3)
                        Text("Batería sin leer").dsFont(13).foregroundStyle(DS.t2)
                    }
                    Text(TuBand.name(model)).dsFont(14, .medium, relativeTo: .footnote).foregroundStyle(DS.t2)
                }
                if let b = model.battery {
                    ZStack(alignment: .bottom) {
                        Capsule().fill(DS.fill2)
                        Capsule().fill(b < 20 ? DSLevel.baja.mark : DSLevel.buena.mark).frame(height: 120 * b / 100)
                    }
                    .frame(width: 6, height: 120)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Estado (03)

    private var status: some View {
        VStack(alignment: .leading, spacing: DS.stack) {
            stateMessage
            DSGroupLabel("Estado")
            let st = ConnectionStatus(model)
            DSGroup {
                DSRow(icon: "dot.radiowaves.left.and.right", label: "Bluetooth", keyValue: true) {
                    valueText(linkText, connected ? DSLevel.buena.ink : DS.t1)
                }
                DSRow(icon: "arrow.down.to.line", label: "Datos", keyValue: true) {
                    valueText(dataText(st), st.kind == .pending ? DSLevel.justa.ink : DS.t1)
                }
                DSRow(icon: "heart.fill", label: "Pulso en directo", keyValue: true) {
                    valueText(liveText(st), DS.t1)
                }
                DSRow(icon: "smallcircle.filled.circle", label: "Sensor", keyValue: true) {
                    valueText(sensorText(st), DS.t1)
                }
                RouteLink(.metric(.bateria)) {
                    DSRow(icon: "battery.75percent", label: "Duración de la carga", chevron: true, keyValue: true) {
                        valueText(drainText(model.batteryDrain), DS.t1)
                    }
                }
            }
            let rows = deviceRows
            if !rows.isEmpty {
                DSGroupLabel("Dispositivo")
                DSGroup {
                    ForEach(rows, id: \.1) { r in
                        DSRow(icon: r.0, label: r.1, value: r.2, keyValue: true)
                    }
                }
            }
            if !model.strap.hasSavedStrap {
                Button("Vincular una pulsera") { pairing = true }
                    .buttonStyle(DSButtonStyle(tint: DS.recarga, fullWidth: true))
                    .padding(.top, 6)
            }
        }
    }

    private func valueText(_ s: String, _ color: Color) -> some View {
        Text(s).dsFont(15, .semibold).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.75)
    }

    /// Firmware, hardware and serial come from the strap; a row it never reported is hidden.
    private var deviceRows: [(String, String, String)] {
        var out: [(String, String, String)] = []
        if modelName != "Pulse Band" { out.append(("applewatch.side.right", "Modelo", modelName)) }
        if !model.identity.firmware.isEmpty { out.append(("cpu", "Firmware", Fmt.unbranded(model.identity.firmware))) }
        if !model.identity.hardware.isEmpty { out.append(("memorychip", "Hardware", Fmt.unbranded(model.identity.hardware))) }
        if !model.identity.serial.isEmpty { out.append(("number", "Número de serie", Fmt.unbranded(model.identity.serial))) }
        if model.rawSampleCount > 0 { out.append(("internaldrive", "Datos guardados", MoreView.storedText(model.rawSampleCount))) }
        return out
    }

    /// The pace since the last charge, once there are enough hours behind it.
    private func drainText(_ d: BatteryLog.Drain?) -> String {
        guard let d else { return "Midiendo…" }
        return "\(Fmt.one(min(d.daysPerCharge, 99))) días"
    }

    private var linkText: String {
        switch model.strapState {
        case .ready, .syncing: return "Conectada"
        case .scanning, .connecting: return "Conectando…"
        case .pairing: return "Emparejando…"
        case .pairingRefused: return "Emparejamiento rechazado"
        case .bluetoothOff: return "Bluetooth apagado"
        case .unauthorized: return "Sin permiso"
        case .unsupported: return "No compatible"
        case .noStrap: return model.strap.hasSavedStrap ? "Desconectada" : "Sin pulsera"
        }
    }

    private func dataText(_ status: ConnectionStatus) -> String {
        if syncing { return "Descargando…" }
        guard let last = model.lastSync else { return "Sin descargas" }
        let when = Calendar.current.isDateInToday(last) ? Fmt.clock(last) : Fmt.relative(last)
        return status.kind == .pending ? "Pendiente · \(when)" : "Al día · \(when)"
    }

    private func liveText(_ status: ConnectionStatus) -> String {
        if status.liveFresh, let hr = model.liveHR { return "\(hr) lpm" }
        guard let at = model.lastLiveAt else { return "Sin señal" }
        return "Sin señal · \(Fmt.relative(at))"
    }

    /// Only live beats prove skin contact; without them Pulso can't tell.
    private func sensorText(_ status: ConnectionStatus) -> String {
        if status.liveFresh { return "Leyendo tu pulso" }
        return connected ? "Sin lectura ahora" : "Desconocido"
    }

    /// Only what isn't already obvious from the rows: progress, problems and what to do.
    @ViewBuilder
    private var stateMessage: some View {
        switch model.strapState {
        case .scanning:
            progressNotice("Buscando tu pulsera…", "Mantén la pulsera cerca del iPhone.", progress: nil)
        case .connecting:
            progressNotice("Conectando…", "Abriendo la conexión Bluetooth con la pulsera.", progress: 0.3)
        case .pairing:
            progressNotice("Emparejando…", "Acepta la solicitud de emparejamiento de iOS si aparece.", progress: 0.65)
        case .syncing(let n):
            progressNotice("Sincronizando…", n > 0 ? "Descargando datos de la pulsera · \(n) s" : "Descargando datos de la pulsera.", progress: nil)
        case .ready:
            if ConnectionStatus(model).kind == .pending {
                TuNote(text: "Conectada, pero los datos tienen más de 2 horas. Pulse los descargará en la próxima sincronización automática, o toca Avanzado → Sincronizar ahora.",
                       icon: "clock.badge.exclamationmark", tint: DSLevel.justa.ink)
            } else if model.analyzing {
                progressNotice("Analizando…", "Calculando tus métricas con los datos nuevos.", progress: model.analysisProgress)
            }
        case .noStrap:
            if model.strap.hasSavedStrap {
                TuNote(text: "Sin conexión: la pulsera está fuera de alcance, sin batería o en uso por otra app. Pulse se reconecta en cuanto la encuentre.",
                       icon: "bolt.horizontal.circle", tint: DS.t2)
            }
        case .pairingRefused:
            TuNote(text: ConnectionStatus(model).liveFresh
                   ? "La pulsera no acepta el emparejamiento, pero envía el pulso en directo. Para descargar el histórico hay que liberarla de la app de su fabricante y del iPhone."
                   : "La pulsera no acepta el emparejamiento: suele seguir vinculada a la app de su fabricante o a un emparejamiento antiguo del iPhone.",
                   icon: "exclamationmark.triangle", tint: DSLevel.justa.ink)
        case .bluetoothOff:
            TuNote(text: "El Bluetooth del iPhone está apagado.", icon: "exclamationmark.triangle", tint: DSLevel.justa.ink)
        case .unauthorized:
            TuNote(text: "Pulse no tiene permiso de Bluetooth: actívalo en Ajustes → Pulse.", icon: "exclamationmark.triangle", tint: DSLevel.justa.ink)
        case .unsupported(let msg):
            TuNote(text: msg, icon: "exclamationmark.triangle", tint: DSLevel.justa.ink)
        }
    }

    private func progressNotice(_ title: String, _ text: String, progress: Double?) -> some View {
        HStack(spacing: 14) {
            PulseLoader(phase: .running(progress: progress), style: .compact)
                .frame(width: 54, height: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).dsFont(15, .semibold).foregroundStyle(DS.t1)
                Text(text).dsFont(13).foregroundStyle(DS.t2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .dsCard(padding: 14)
        .accessibilityElement(children: .combine)
    }

    // MARK: Avanzado (04)

    private var advanced: some View {
        VStack(alignment: .leading, spacing: DS.stack) {
            DSGroup {
                Button { pairing = true } label: {
                    DSRow(icon: "applewatch.radiowaves.left.and.right",
                          label: model.strap.hasSavedStrap ? "Vincular otra pulsera" : "Vincular una pulsera",
                          subtitle: "Nunca se conecta sola: tú eliges cuál.", chevron: true)
                }
                .buttonStyle(.plain)
                Button { model.syncNow() } label: {
                    DSRow(icon: "arrow.triangle.2.circlepath", label: syncing ? "Sincronizando…" : "Sincronizar ahora",
                          subtitle: "Descarga lo que tenga guardado.", chevron: true)
                }
                .buttonStyle(.plain)
                .disabled(!connected || syncing)
                .opacity(connected ? 1 : 0.5)
                RouteLink(.tu(.registro)) {
                    DSRow(icon: "list.bullet", label: "Registro de conexión", subtitle: "Cada paso de la conexión.", chevron: true)
                }
                if let url = diagnosticsURL {
                    ShareLink(item: url) {
                        DSRow(icon: "square.and.arrow.up", label: "Enviar diagnóstico", subtitle: "WhatsApp, correo, Archivos…", chevron: true)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        preparingDiagnostics = true
                        model.diagnosticsReport { url in
                            diagnosticsURL = url
                            preparingDiagnostics = false
                        }
                    } label: {
                        DSRow(icon: "stethoscope", label: preparingDiagnostics ? "Preparando diagnóstico…" : "Preparar diagnóstico",
                              subtitle: "Un informe para enviar.", chevron: true)
                    }
                    .buttonStyle(.plain)
                    .disabled(preparingDiagnostics)
                }
                RouteLink(.tu(.guiaEmparejamiento)) {
                    DSRow(icon: "questionmark.circle", label: "Guía de emparejamiento", subtitle: "Si la pulsera no se empareja.", chevron: true)
                }
            }
            if case .pairingRefused = model.strapState {
                DSGroup {
                    DSButtonRow(icon: "arrow.clockwise", label: "Reintentar emparejamiento") { model.connect() }
                }
            }
            if model.strap.hasSavedStrap {
                DSGroup {
                    Button { confirmForget = true } label: {
                        DSRow(icon: "applewatch.slash", iconColor: DSLevel.baja.ink, label: "Olvidar la pulsera",
                              subtitle: "Tus datos se quedan en el iPhone.", destructive: true)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 6)
                .confirmationDialog("¿Olvidar esta pulsera?", isPresented: $confirmForget, titleVisibility: .visible) {
                    Button("Olvidar", role: .destructive) { model.forgetStrap() }
                }
            }
        }
    }
}

// MARK: - Pairing flow

/// Step by step pairing (studio E-tu 06–07), one instruction per screen: liberar → tocar → elegir → conectar.
struct PairingFlowView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var step: Int
    @State private var pending: DiscoveredStrap?
    @State private var help = false

    init(startStep: Int = 0) {
        _step = State(initialValue: startStep)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                switch step {
                case 0: prepare
                case 1: tap
                case 2: choose
                default: finishing
                }
            }
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
        }
        .dsBackground()
        .preferredColorScheme(.dark)
        .sheet(isPresented: $help) {
            NavigationStack { PairingGuideView().routeDestinations() }.preferredColorScheme(.dark)
        }
        .confirmationDialog(pending.map { "¿Emparejar con \(Fmt.bandName($0.name))?" } ?? "",
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible) {
            Button("Sí, es mi pulsera de pruebas") {
                if let s = pending { model.chooseStrap(s) }
                pending = nil
                withAnimation { step = 3 }
            }
            Button("Cancelar", role: .cancel) { pending = nil }
        } message: {
            Text("La pulsera solo admite un emparejamiento. Asegúrate de que no está vinculada a otra app.")
        }
    }

    /// Back / close, «Paso n de 4» and the four-segment progress.
    private var header: some View {
        VStack(spacing: 12) {
            ZStack {
                Text("Paso \(min(step, 3) + 1) de 4").dsFont(15, .medium).foregroundStyle(DS.t2)
                HStack {
                    Button {
                        if step == 0 { model.stopScan(); dismiss() } else { withAnimation { step -= 1 } }
                    } label: {
                        DSCircleButton(icon: step == 0 ? "xmark" : "chevron.left")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(step == 0 ? "Cerrar" : "Atrás")
                    Spacer()
                }
            }
            HStack(spacing: 6) {
                ForEach(0..<4, id: \.self) { i in
                    Capsule().fill(i <= step ? DS.recarga : DS.fill2).frame(height: 3)
                }
            }
            .accessibilityHidden(true)
        }
        .padding(.horizontal, DS.gutter)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    private func stepLayout<Art: View>(title: String, text: String, primary: String, action: @escaping () -> Void,
                                       @ViewBuilder art: () -> Art) -> some View {
        VStack(spacing: 14) {
            art().frame(maxHeight: .infinity)
            Text(title).dsFont(24, .bold, relativeTo: .title2, maxScale: 1.4).foregroundStyle(DS.t1).multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(text).dsFont(15, relativeTo: .callout).foregroundStyle(DS.t2).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 24)
            Spacer(minLength: 16)
            VStack(spacing: 10) {
                Button(primary, action: action).buttonStyle(DSButtonStyle(tint: DS.recarga, fullWidth: true))
                Button("¿Necesitas ayuda?") { help = true }.buttonStyle(DSButtonStyle(gray: true, fullWidth: true))
            }
            .padding(.horizontal, DS.gutter)
            .padding(.bottom, 12)
        }
    }

    private var prepare: some View {
        stepLayout(title: "Libera tu pulsera",
                   text: "Solo admite un emparejamiento. Desvincúlala de cualquier otra app y, en el iPhone, ve a Ajustes → Bluetooth y toca «Omitir este dispositivo».",
                   primary: "Hecho") { withAnimation { step = 1 } } art: {
            StrapIllustration(showSensors: true).padding(.vertical, 30)
        }
    }

    private var tap: some View {
        stepLayout(title: "Toca rápidamente",
                   text: "Toca la parte superior varias veces hasta que la luz lateral parpadee en azul.",
                   primary: "Mi pulsera está azul") {
            withAnimation { step = 2 }
            model.scanForStraps()
        } art: {
            StrapIllustration(ledBlue: true, showSensors: false, tapHint: true).padding(.vertical, 30)
        }
    }

    private var choose: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Selecciona tu pulsera").dsFont(28, .bold, relativeTo: .title1, maxScale: 1.4).foregroundStyle(DS.t1)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 8)
            Text("Mira el número de serie en el lateral. Nada se conecta hasta que la elijas.")
                .dsFont(15, relativeTo: .callout).foregroundStyle(DS.t2)
                .fixedSize(horizontal: false, vertical: true)
            if model.strapState == .scanning {
                HStack(spacing: 10) {
                    PulseLoader(phase: .running(progress: nil), style: .compact)
                        .frame(width: 34, height: 16)
                    Text(model.discoveredStraps.isEmpty ? "Buscando pulseras en modo emparejamiento…" : "Buscando más pulseras…")
                        .dsFont(14).foregroundStyle(DS.t2)
                }
                .padding(.vertical, 4)
            } else if model.discoveredStraps.isEmpty {
                Text("No he encontrado ninguna pulsera. Comprueba que la luz parpadea en azul y que está cerca del iPhone.")
                    .dsFont(14).foregroundStyle(DS.t2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !model.discoveredStraps.isEmpty {
                DSGroup {
                    ForEach(model.discoveredStraps) { s in
                        Button { pending = s } label: {
                            DSRow(icon: "smallcircle.filled.circle", iconColor: DS.t1, label: Fmt.bandName(s.name),
                                  value: MoreView.signal(s.rssi), chevron: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            TuNote(text: "Luz azul parpadeando = lista para emparejarse.", icon: "info.circle", tint: DS.recarga)
            Spacer()
            Button("Volver a buscar") { model.scanForStraps() }
                .buttonStyle(DSButtonStyle(gray: true, fullWidth: true))
                .disabled(model.strapState == .scanning)
        }
        .padding(.horizontal, DS.gutter)
        .padding(.bottom, 12)
    }

    /// Connecting → pairing → ready, with the pulse trace filling as each stage completes.
    @ViewBuilder
    private var finishing: some View {
        let ready = model.strapState.isConnected
        let refused = model.strapState == .pairingRefused
        stepLayout(title: ready ? "¡Conectada!" : (refused ? "No se ha podido emparejar" : finishingTitle),
                   text: ready ? "Tu pulsera ya está con Pulse. La primera descarga empieza sola."
                       : (refused ? "Suele ser porque sigue vinculada a otra app o a un emparejamiento antiguo. Revisa el primer paso y vuelve a intentarlo."
                           : "Acepta la solicitud de emparejamiento de iOS si aparece. Puede tardar unos segundos."),
                   primary: ready ? "Empezar" : (refused ? "Volver a intentar" : "Ver la guía")) {
            if ready { dismiss() } else if refused { withAnimation { step = 0 } } else { help = true }
        } art: {
            VStack(spacing: 28) {
                StrapIllustration(ledBlue: !ready && !refused, metallic: model.identity.isMG)
                    .frame(height: 200)
                PulseLoader(phase: ready ? .done : (refused ? .failed : .running(progress: finishingProgress)))
                    .frame(width: 200, height: 60)
                    .accessibilityLabel(ready ? "Conectada" : (refused ? "Emparejamiento fallido" : finishingTitle))
            }
        }
    }

    private var finishingTitle: String {
        switch model.strapState {
        case .pairing: return "Emparejando…"
        case .scanning, .connecting: return "Conectando…"
        default: return "Preparando…"
        }
    }

    private var finishingProgress: Double {
        switch model.strapState {
        case .scanning: return 0.12
        case .connecting: return 0.35
        case .pairing: return 0.7
        default: return 0.9
        }
    }
}
