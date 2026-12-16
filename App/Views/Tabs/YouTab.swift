import SwiftUI
import PulseStore
import PulseFeatures

/// Tab «Tú» (studio E-tu 01): profile, the strap card, functions, your data and help. Every value is real; a row
/// whose data doesn't exist shows no value.
struct YouTab: View {
    @EnvironmentObject var model: AppModel
    @State private var exportURLs: [URL] = []
    @State private var preparingExport = false

    var body: some View {
        DSTabScreen("Tú") {
            DemoSessionBanner()
            RouteLink(.tu(.perfil)) { profileCard }
            RouteLink(.tu(.pulsera)) { DSSectionHeader("Pulsera", chevron: true) }
            RouteLink(.tu(.pulsera)) { TuStrapCard() }
            strapProblem

            DSGroupLabel("Funciones")
            DSGroup {
                RouteLink(.sueno(.alarmas)) {
                    DSRow(icon: "alarm", label: "Despertador", value: model.nextAlarm.map { Fmt.clock($0.latest) }, chevron: true)
                }
                RouteLink(.tu(.avisos)) {
                    DSRow(icon: "bell.fill", label: "Avisos", value: alertsValue, chevron: true)
                }
                RouteLink(.tu(.conexiones)) {
                    DSRow(icon: "link", label: "Conexiones", value: connectionsValue, chevron: true)
                }
                if !AppMode.storeBuild {
                    RouteLink(.salud(.ecg)) {
                        DSRow(icon: "waveform.path.ecg", label: "Electrocardiograma", chevron: true)
                    }
                }
                RouteLink(.tu(.dobleToque)) {
                    DSRow(icon: "hand.tap", label: "Doble toque", value: model.settings.doubleTap.label, chevron: true)
                }
            }

            DSGroupLabel("Tus datos")
            DSGroup {
                RouteLink(.tu(.diario)) { DSRow(icon: "book.closed", label: "Diario de hábitos", chevron: true) }
                RouteLink(.tu(.importar)) { DSRow(icon: "square.and.arrow.down", label: "Importar historial", chevron: true) }
                RouteLink(.tu(.copias)) { DSRow(icon: "externaldrive", label: "Copias y almacenamiento", chevron: true) }
                if exportURLs.isEmpty {
                    DSButtonRow(icon: "tablecells", label: "Exportar CSV", value: preparingExport ? "Preparando…" : nil) {
                        guard !preparingExport else { return }
                        preparingExport = true
                        Task {
                            exportURLs = await model.exportFiles()
                            preparingExport = false
                        }
                    }
                } else {
                    ShareLink(items: exportURLs) {
                        DSRow(icon: "square.and.arrow.up", label: "Compartir exportación (.zip)", chevron: true)
                    }
                    .buttonStyle(.plain)
                }
                DSButtonRow(icon: "wand.and.stars", label: "Recalcular todo",
                            value: model.analyzing ? "\(Int(model.analysisProgress * 100)) %" : nil) {
                    model.recompute(fromDay: nil)
                }
                .disabled(model.analyzing)
            }

            DSGroupLabel("Ayuda")
            DSGroup {
                RouteLink(.tu(.guia(page: 0))) { DSRow(icon: "book.pages", label: "Guía de Pulse", chevron: true) }
                RouteLink(.tu(.comoSeCalcula)) { DSRow(icon: "function", label: "Cómo se calcula cada métrica", chevron: true) }
                RouteLink(.tu(.acerca)) { DSRow(icon: "info.circle", label: "Acerca de Pulse", chevron: true) }
                if model.settings.labEnabled && !AppMode.storeBuild {
                    RouteLink(.salud(.laboratorio)) { DSRow(icon: "testtube.2", label: "Laboratorio", chevron: true) }
                }
            }
        }
    }

    // MARK: Profile

    private var profileCard: some View {
        let p = model.profile
        let name = p.name.trimmingCharacters(in: .whitespaces)
        return HStack(spacing: 14) {
            Text(name.first.map { String($0).uppercased() } ?? "?")
                .dsFont(24, .semibold, relativeTo: .title2)
                .foregroundStyle(DS.t1)
                .frame(width: 52, height: 52)
                .background(DS.fill, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name.isEmpty ? "Tu perfil" : name).dsFont(20, .semibold, relativeTo: .title3).foregroundStyle(DS.t1)
                    .lineLimit(1)
                Text("\(p.age) años · \(Int(p.weightKg)) kg · \(Int(p.heightCm)) cm")
                    .dsFont(14, relativeTo: .subheadline).foregroundStyle(DS.t2).lineLimit(1)
            }
            Spacer(minLength: 8)
            DSChevron()
        }
        .dsCard(padding: 14)
        .padding(.top, 2)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Editar perfil")
    }

    @ViewBuilder
    private var strapProblem: some View {
        if case .pairingRefused = model.strapState {
            TuNote(text: "La pulsera no acepta el emparejamiento: suele seguir vinculada a otra app o a un emparejamiento antiguo del iPhone. Abre Pulsera → Avanzado → Guía de emparejamiento.",
                   icon: "exclamationmark.triangle", tint: DSLevel.justa.ink)
        }
    }

    // MARK: Values

    private var alertsValue: String {
        let prefs = model.alertPrefs
        let all = AlertKind.allCases
        return "\(all.filter { prefs.isOn($0) }.count) de \(all.count)"
    }

    private var connectionsValue: String? {
        var names: [String] = []
        if model.profile.healthKitEnabled { names.append("Apple Salud") }
        if model.strava.connected { names.append("Strava") }
        if model.settings.hrBroadcast { names.append("Pulse HR") }
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }
}

/// The strap card of the Tú root (01): band, connection, battery and three facts.
struct TuStrapCard: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let status = ConnectionStatus(model)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                StrapIllustration(metallic: model.identity.isMG)
                    .frame(width: 44, height: 72)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(TuBand.name(model)).dsFont(18, .semibold, relativeTo: .headline).foregroundStyle(DS.t1)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    HStack(spacing: 6) {
                        Circle().fill(TuBand.statusColor(status)).frame(width: 7, height: 7)
                        Text(TuBand.statusLine(status)).dsFont(14, .medium, relativeTo: .subheadline)
                            .foregroundStyle(TuBand.statusColor(status) == DS.t2 ? DS.t2 : TuBand.statusColor(status))
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                Spacer(minLength: 8)
                if let b = model.battery {
                    VStack(alignment: .trailing, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text("\(Int(b))").dsFont(30, .semibold, relativeTo: .title1).foregroundStyle(DS.t1)
                            Text("%").dsFont(14, .medium).foregroundStyle(DS.t2)
                        }
                        TuBatteryBar(level: b, charging: model.charging == true)
                            .frame(width: 64, height: 5)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Batería \(Int(b)) %")
                }
            }
            .padding(.bottom, 12)
            let facts = self.facts
            if !facts.isEmpty {
                DSDivider()
                HStack(spacing: 0) {
                    ForEach(Array(facts.enumerated()), id: \.offset) { i, f in
                        if i > 0 { Rectangle().fill(DS.sep).frame(width: 0.5, height: 36).padding(.horizontal, 10) }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(f.0).dsFont(13, relativeTo: .footnote).foregroundStyle(DS.t2).lineLimit(1)
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text(f.1).dsFont(18, .semibold, relativeTo: .headline).foregroundStyle(DS.t1)
                                if !f.2.isEmpty { Text(f.2).dsFont(13, relativeTo: .footnote).foregroundStyle(DS.t2) }
                            }
                            .lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.top, 12)
            }
        }
        .dsCard(padding: 14)
    }

    /// Te dura · Sincronizada · Datos guardados, each only when known.
    private var facts: [(String, String, String)] {
        var out: [(String, String, String)] = []
        if let d = model.batteryDrain, d.daysPerCharge.isFinite {
            out.append(("Te dura", Fmt.one(min(d.daysPerCharge, 99)), "días"))
        }
        if let s = model.lastSync {
            let today = Calendar.current.isDateInToday(s)
            out.append(("Sincronizada", today ? Fmt.clock(s) : DSFmt.shortDate(DayKey.string(s)), ""))
        }
        if model.rawSampleCount > 0 {
            let parts = MoreView.storedText(model.rawSampleCount).split(separator: " ", maxSplits: 1).map(String.init)
            out.append(("Datos guardados", parts.first ?? "", parts.count > 1 ? parts[1] : ""))
        }
        return out
    }
}
