import SwiftUI
import AuthenticationServices
import PulseFeatures
import PulseIntegrations

/// Apple Health, Strava, heart-rate broadcast and file exports.
struct IntegrationsView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var strava: StravaService
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var connecting = false

    @State private var advanced = false

    var body: some View {
        DSScreen("Conexiones", back: "Tú") {
            if let status = model.importStatus {
                TuNote(text: status, icon: "info.circle", tint: DS.t2)
            }

            DSGroupLabel("Apple Salud")
            DSGroup(footer: "Envía FC, FC en reposo, VFC, respiración, SpO₂, fases de sueño y entrenos con su pulso. Trae de otras apps los entrenos y, solo en los días sin pulsera, sueño, pasos, FC en reposo, VO₂ máx, respiración y SpO₂.") {
                DSToggleRow(icon: "heart.fill", iconColor: DS.cor, label: "Conectar con Salud", isOn: Binding(get: { model.profile.healthKitEnabled }, set: { v in
                    var p = model.profile
                    p.healthKitEnabled = v
                    model.saveProfile(p)
                }))
                if model.profile.healthKitEnabled {
                    settingToggle("Guardar mis entrenos en Salud", \.healthWorkouts)
                    settingToggle("Traer entrenos, y los días sin pulsera", \.healthImport)
                    DSButtonRow(icon: "arrow.up.circle", label: "Enviar datos ahora") { model.exportToHealthIfEnabled() }
                    Button {
                        model.importExternalIfDue(force: true)
                        model.importAppleWatchECGs()
                    } label: {
                        DSRow(icon: "arrow.down.circle", label: "Importar ahora", subtitle: AppMode.storeBuild ? "Entrenos de otras apps" : "Entrenos y ECG del Apple Watch")
                    }
                    .buttonStyle(.plain)
                }
            }

            DSGroupLabel("Strava")
            DSGroup(footer: strava.connected ? "Los entrenos se suben como archivo FIT con tu pulso segundo a segundo, esfuerzo y calorías. Lo que grabes con otros dispositivos se importa sin duplicarse."
                    : strava.credentials.isComplete ? "Se abre la app de Strava (o su web), pulsas «Autorizar» y vuelves solo a Pulse."
                    : "Strava solo abre su API a suscriptores. Con Apple Salud funciona igual sin pagar.") {
                if strava.connected {
                    DSRow(icon: "person.crop.circle", label: "Cuenta", value: strava.athleteName ?? "Conectada")
                    settingToggle("Subir mis entrenos automáticamente", \.stravaAutoUpload)
                    settingToggle("Importar actividades de Strava", \.stravaImport)
                    DSButtonRow(icon: "arrow.triangle.2.circlepath", label: "Sincronizar ahora") { model.importExternalIfDue(force: true) }
                    DSButtonRow(icon: "xmark.circle", label: "Desconectar Strava", destructive: true) {
                        Task { await strava.disconnect() }
                    }
                } else if strava.credentials.isComplete {
                    DSButtonRow(icon: "link", label: connecting ? "Conectando…" : "Conectar con Strava") { connect() }
                        .disabled(connecting)
                    NavigationLink { StravaSetupView(strava: strava) } label: {
                        DSRow(icon: "gearshape", label: "Usar mi propia app de la API", chevron: true)
                    }
                    .buttonStyle(.plain)
                } else {
                    // Without a Strava subscription there is no API: Apple Health is the bridge, both ways.
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath").font(.system(size: 16)).foregroundStyle(DS.t2).frame(width: 22)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Strava, a través de Apple Salud").dsFont(16, .medium).foregroundStyle(DS.t1)
                                Text("Sin suscripción, en los dos sentidos").dsFont(13).foregroundStyle(DS.t2)
                            }
                        }
                        ForEach(Array(["Arriba, activa «Conectar con Salud».",
                                       "En Strava: Ajustes → Aplicaciones, servicios y dispositivos → Salud, y activa compartir y recibir.",
                                       "Listo: sin duplicados."].enumerated()), id: \.offset) { i, t in
                            HStack(alignment: .top, spacing: 10) {
                                Text("\(i + 1)").dsFont(11, .semibold).foregroundStyle(DS.t1)
                                    .frame(width: 18, height: 18).background(DS.fill, in: Circle())
                                Text(t).dsFont(13.5).foregroundStyle(DS.t2).fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.leading, 34)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    if !model.profile.healthKitEnabled {
                        DSButtonRow(icon: "heart.fill", label: "Activar Apple Salud") {
                            var p = model.profile
                            p.healthKitEnabled = true
                            model.saveProfile(p)
                            model.health.requestAuthorization { _ in }
                        }
                    }
                    if UIApplication.shared.canOpenURL(URL(string: "strava://")!) {
                        DSButtonRow(icon: "arrow.up.forward.app", label: "Abrir la app de Strava") {
                            UIApplication.shared.open(URL(string: "strava://")!)
                        }
                    }
                    Button { withAnimation { advanced.toggle() } } label: {
                        DSRow(icon: "gearshape", label: "Avanzado (suscriptores)") {
                            Image(systemName: advanced ? "chevron.up" : "chevron.down").font(.system(size: 13, weight: .bold)).foregroundStyle(DS.t3)
                        }
                    }
                    .buttonStyle(.plain)
                    if advanced {
                        NavigationLink { StravaSetupView(strava: strava) } label: {
                            DSRow(label: "Conectar con la API de Strava", chevron: true).padding(.leading, 34)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if let s = strava.status {
                    Text(s).dsFont(12.5).foregroundStyle(DS.t2).padding(.horizontal, 14).padding(.vertical, 8)
                }
            }

            DSGroupLabel("Otras apps y máquinas")
            DSGroup(footer: "El iPhone aparece como «Pulse HR», un pulsómetro Bluetooth estándar: Zwift, Peloton, cintas y bicis del gimnasio y cualquier app que lea pulsómetros pueden usar tu pulsera. Funciona mejor con Pulse abierta.") {
                DSToggleRow(icon: "dot.radiowaves.left.and.right", label: "Emitir como «Pulse HR»", isOn: settingBinding(\.hrBroadcast))
                if model.settings.hrBroadcast {
                    DSRow(label: "Estado", value: model.broadcastStatus, keyValue: true)
                }
            }

            DSGroupLabel("Exportar entrenos")
            DSGroup(footer: "Abre un entreno y pulsa «Exportar FIT / TCX» para Garmin Connect, TrainingPeaks, Intervals.icu o Archivos. FIT es el formato que mejor importan todas. Para todos tus datos: Tú → Exportar CSV.") {
                DSRow(icon: "square.and.arrow.up", label: "FIT o TCX desde cada entreno")
            }
        }
    }

    private func settingBinding(_ key: WritableKeyPath<FeatureSettings, Bool>) -> Binding<Bool> {
        Binding(get: { model.settings[keyPath: key] }, set: { v in
            var s = model.settings
            s[keyPath: key] = v
            model.saveSettings(s)
        })
    }

    private func settingToggle(_ title: String, _ key: WritableKeyPath<FeatureSettings, Bool>) -> some View {
        DSToggleRow(label: title, isOn: settingBinding(key)).dsRowInset(48)
    }

    private func connect() {
        connecting = true
        // With the Strava app installed, authorise there (already logged in). It comes back through
        // pulso://localhost/strava, handled in PulseApp.onOpenURL.
        if UIApplication.shared.canOpenURL(URL(string: "strava://")!) {
            UIApplication.shared.open(strava.appAuthorizeURL) { opened in
                if !opened { webConnect() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { connecting = false }
            }
            return
        }
        webConnect()
    }

    private func webConnect() {
        connecting = true
        Task {
            defer { connecting = false }
            do {
                let url = try await webAuth.authenticate(using: strava.authorizeURL, callbackURLScheme: StravaClient.callbackScheme,
                                                         preferredBrowserSession: .ephemeral)
                await strava.complete(callback: url)
                if strava.connected { model.importExternalIfDue(force: true) }
            } catch {
                strava.status = "Conexión cancelada"
            }
        }
    }
}

/// One-time setup of the user's own Strava API application.
struct StravaSetupView: View {
    @ObservedObject var strava: StravaService
    @Environment(\.dismiss) private var dismiss
    @State private var clientID = ""
    @State private var secret = ""

    var body: some View {
        DSScreen("Configurar Strava", back: "Conexiones") {
            DSGroupLabel("Pasos (5 minutos, solo una vez)")
            DSGroup {
                TuStepRow(n: 1, title: "Abre la web de la API", text: "strava.com/settings/api en el navegador, con tu cuenta de Strava.")
                TuStepRow(n: 2, title: "Crea una aplicación", text: "Nombre «Pulse», categoría «Data Importer», web «http://localhost».")
                TuStepRow(n: 3, title: "Dominio de vuelta", text: "En «Authorization Callback Domain» escribe: localhost")
                TuStepRow(n: 4, title: "Copia las claves", text: "Pega aquí el «Client ID» y el «Client Secret».")
                Link(destination: URL(string: "https://www.strava.com/settings/api")!) {
                    DSRow(icon: "safari", label: "Abrir strava.com/settings/api", chevron: true)
                }
                .buttonStyle(.plain)
            }
            DSGroup(footer: "Se guardan en el llavero del iPhone y nunca salen de él salvo para hablar con Strava.") {
                DSRow(label: "Client ID") {
                    TextField("123456", text: $clientID).keyboardType(.numberPad).multilineTextAlignment(.trailing).dsFont(15)
                }
                DSRow(label: "Client Secret") {
                    SecureField("••••", text: $secret).multilineTextAlignment(.trailing).dsFont(15)
                }
            }
            Button("Guardar") {
                strava.saveCredentials(clientID: clientID, clientSecret: secret)
                dismiss()
            }
            .buttonStyle(DSButtonStyle(tint: DS.recarga, fullWidth: true))
            .disabled(clientID.trimmingCharacters(in: .whitespaces).isEmpty || secret.trimmingCharacters(in: .whitespaces).isEmpty)
            .padding(.top, 8)
        }
        .onAppear {
            clientID = strava.credentials.clientID
            secret = strava.credentials.clientSecret
        }
    }
}
