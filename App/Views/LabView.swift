import SwiftUI
import WhoopProtocol

/// Technical tools: raw frame capture (to reverse-engineer unknown streams such as the MG's ECG), haptic
/// waveform tester and connection details. Nothing here is needed to use Pulso normally.
struct LabView: View {
    @EnvironmentObject var model: AppModel
    @State private var capturing = false
    @State private var captureAll = false
    @State private var exportURL: URL?
    @State private var counts: [UInt8: Int] = [:]
    @State private var effectA = 47
    @State private var effectB = 152
    @State private var loops = 2

    var body: some View {
        DSScreen("Laboratorio", back: "Acerca de") {
            DSGroupLabel("Captura de tramas")
            DSGroup(footer: "Guarda los mensajes de la pulsera que Pulse aún no entiende, para descifrar su formato (hasta 20.000, en memoria; se para al salir). «Crear archivo» hace un .txt con hora, canal y bytes. Nunca incluye tu nombre ni tus métricas.") {
                DSToggleRow(label: "Grabar tramas", isOn: $capturing).dsRowInset(14)
                DSToggleRow(label: "Grabar también las conocidas", isOn: $captureAll).dsRowInset(14)
                DSButtonRow(label: "Crear archivo para compartir") {
                    model.strap.exportCapture { text, c in
                        counts = c
                        let url = FileManager.default.temporaryDirectory.appendingPathComponent("pulso-captura-\(Int(Date().timeIntervalSince1970)).txt")
                        if (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil { exportURL = url }
                    }
                }
                .dsRowInset(14)
                if let url = exportURL {
                    ShareLink(item: url) { DSRow(label: "Compartir captura", chevron: true) }.buttonStyle(.plain).dsRowInset(14)
                }
                DSButtonRow(label: "Borrar captura", destructive: true) {
                    model.strap.clearCapture()
                    counts = [:]
                    exportURL = nil
                }
                .dsRowInset(14)
                ForEach(counts.keys.sorted(), id: \.self) { t in
                    DSRow(label: "Tipo \(t)\(Self.typeName(t))", value: "\(counts[t] ?? 0)", keyValue: true).dsRowInset(14)
                }
            }
            .onChange(of: capturing) { _, on in model.strap.setCapture(on, all: captureAll) }
            .onChange(of: captureAll) { _, all in if capturing { model.strap.setCapture(true, all: all) } }

            DSGroupLabel("Vibración")
            DSGroup(footer: "Solo hace vibrar: no cambia ningún ajuste de la pulsera. La pareja 47/152 es la de las notificaciones.") {
                stepper("Efecto A", $effectA, 1...251)
                stepper("Efecto B", $effectB, 0...251)
                stepper("Repeticiones", $loops, 1...8)
                DSButtonRow(label: "Vibrar") { model.strap.haptic(effects: [UInt8(effectA), UInt8(effectB)], loops: UInt8(loops)) }
                    .disabled(!model.strapState.isConnected).dsRowInset(14)
                DSButtonRow(label: "Parar vibración") { model.strap.stopHaptics() }.dsRowInset(14)
                DSButtonRow(label: "Respiración guiada con vibración (1 min)") { model.startBreathingGuide() }
                    .disabled(!model.strapState.isConnected || model.breathingGuideActive).dsRowInset(14)
            }

            DSGroupLabel("Emparejamiento")
            DSGroup(footer: "En automático, si un modo falla Pulse prueba el otro solo.") {
                DSRow(label: "Modo de conexión") {
                    Picker("", selection: Binding(get: { model.strap.forcedMode?.rawValue ?? "auto" }, set: { v in
                        model.strap.setForcedMode(HandshakeMode(rawValue: v))
                    })) {
                        Text("Automático").tag("auto")
                        ForEach(HandshakeMode.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                    }
                    .pickerStyle(.menu).labelsHidden().tint(DS.t2)
                }
                .dsRowInset(14)
                DSRow(label: "En uso", value: model.strap.mode.label).dsRowInset(14)
                DSRow(label: "Último que funcionó", value: model.strap.workedMode?.label ?? "ninguno aún").dsRowInset(14)
            }

            DSGroupLabel("Pulsera")
            DSGroup(footer: "Los registros que esta versión no sabe leer se guardan tal cual antes de confirmarlos a la pulsera: una versión futura podrá leerlos.") {
                DSRow(label: "Estado", value: "\(model.strapState)").dsRowInset(14)
                DSRow(label: "Modelo", value: model.identity.isMG ? "Pulse Band MG" : "Pulse Band 5.0").dsRowInset(14)
                if !model.identity.hardware.isEmpty { DSRow(label: "Hardware", value: model.identity.hardware).dsRowInset(14) }
                if !model.identity.firmware.isEmpty { DSRow(label: "Firmware", value: model.identity.firmware).dsRowInset(14) }
                DSRow(label: "Registros sin decodificar", value: "\((try? model.db.undecodedRecordCount()) ?? 0)").dsRowInset(14)
                NavigationLink { ConnectionLogView() } label: { DSRow(label: "Registro de conexión", chevron: true) }.buttonStyle(.plain).dsRowInset(14)
                NavigationLink { SleepOnsetLabView() } label: { DSRow(label: "Dormirse (prueba en silencio)", chevron: true) }.buttonStyle(.plain).dsRowInset(14)
            }
        }
        .onDisappear {
            if capturing { model.strap.setCapture(false, all: false) }
        }
    }

    private func stepper(_ label: String, _ v: Binding<Int>, _ r: ClosedRange<Int>) -> some View {
        DSRow(label: label) {
            HStack(spacing: 12) {
                Text("\(v.wrappedValue)").dsFont(16, .semibold).foregroundStyle(DS.t1)
                SaludStepper(value: v, range: r)
            }
        }
        .dsRowInset(14)
    }

    static func typeName(_ t: UInt8) -> String {
        guard let p = PacketType(rawValue: t) else { return " (desconocido)" }
        switch p {
        case .commandResponse, .puffinCommandResponse: return " respuesta"
        case .realtimeData: return " pulso en vivo"
        case .realtimeRawData: return " datos crudos"
        case .historicalData: return " historial"
        case .event, .relativePuffinEvents, .puffinEventsFromStrap: return " evento"
        case .metadata, .puffinMetadata: return " metadatos"
        case .consoleLogs: return " logs"
        case .realtimeImuStream: return " IMU en vivo"
        case .historicalImuStream: return " IMU historial"
        default: return ""
        }
    }
}
