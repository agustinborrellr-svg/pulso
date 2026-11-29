import SwiftUI
import PulsoStore
import PulsoECG

// MARK: - 14 Electrocardiograma

/// ECG: record (Pulse Band MG), import from Apple Watch, the demo, and the history.
struct ECGListView: View {
    @EnvironmentObject var model: AppModel
    @State private var recording = false
    @State private var simulate = false

    var body: some View {
        DSScreen("Electrocardiograma", back: "Salud") {
            if model.ecgAvailable {
                Button { simulate = false; recording = true } label: { Label("Hacer un ECG (30 s)", systemImage: "waveform.path.ecg").frame(maxWidth: .infinity) }
                    .buttonStyle(DSButtonStyle(tint: DS.cor, fullWidth: true))
            } else {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: "waveform.path.ecg").font(.system(size: 20)).foregroundStyle(DS.cor).frame(width: 24)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.identity.isMG ? "ECG de la Pulse Band MG: pendiente" : "Tu pulsera no tiene ECG").dsFont(18, .semibold).foregroundStyle(DS.t1)
                        Text(model.identity.isMG
                             ? "Tu pulsera es una MG, pero su protocolo de ECG aún no está documentado. Cuando se conozca el formato, se activa aquí."
                             : "El electrocardiograma necesita los electrodos de la Pulse Band MG. Cuando tengas una, aquí aparece el botón para grabar.")
                            .dsFont(15).foregroundStyle(DS.t2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .dsCard(padding: 16)
            }
            if model.profile.healthKitEnabled {
                DSGroup {
                    Button { model.importAppleWatchECGs() } label: {
                        SaludLinkRow(icon: "applewatch", title: "Importar ECG del Apple Watch", subtitle: "Desde Apple Salud")
                    }
                    .buttonStyle(.plain)
                }
            }
            DSSectionHeader("Demostración")
            DSGroup {
                Button { simulate = true; recording = true } label: {
                    SaludLinkRow(icon: "play.circle", title: "Ver una demostración", subtitle: "Señal sintética: no mide tu corazón")
                }
                .buttonStyle(.plain)
            }
            if !model.ecgRecordings.isEmpty {
                DSSectionHeader("Historial")
                DSGroup {
                    ForEach(model.ecgRecordings) { r in
                        NavigationLink { ECGDetailView(recording: r) } label: { ECGRow(recording: r) }
                            .buttonStyle(.plain)
                            .contextMenu { Button("Borrar registro", role: .destructive) { model.deleteECG(r) } }
                    }
                }
            }
            SaludFootnote(Rhythm.disclaimer)
        }
        .fullScreenCover(isPresented: $recording) {
            ECGRecordView(simulated: simulate) { recording = false }
                .environmentObject(model)
        }
    }
}

struct ECGRow: View {
    let recording: ECGRecording

    var body: some View {
        let rhythm = recording.rhythm.flatMap(Rhythm.init(rawValue:)) ?? .inconclusive
        let demo = recording.source == .simulated
        DSRow(icon: demo ? "play.circle" : Self.icon(rhythm), iconColor: demo ? DS.t2 : Self.color(rhythm),
              label: demo ? "Demostración" : rhythm.title,
              subtitle: "\(DSFmt.dayMonth(DayKey.string(ts: recording.start))) · \(Fmt.time(recording.start)) · \(source)",
              value: recording.avgHR.map { "\(Int($0)) lpm" }, chevron: true)
    }

    private var source: String {
        switch recording.source {
        case .whoopMG: return "Pulse Band MG"
        case .appleWatch: return "Apple Watch"
        case .simulated: return "no es tu corazón"
        }
    }

    static func icon(_ r: Rhythm) -> String {
        switch r {
        case .sinus: return "heart.fill"
        case .irregular: return "exclamationmark.triangle.fill"
        case .inconclusive: return "questionmark.circle"
        default: return "heart"
        }
    }

    static func color(_ r: Rhythm) -> Color {
        switch r {
        case .sinus: return DS.buena
        case .irregular: return DSLevel.baja.ink
        case .inconclusive: return DS.t2
        default: return DSLevel.justa.ink
        }
    }
}

// MARK: - 15 Grabando

/// 30-second recording (full screen). The demo starts on its own; a real one after «Empezar».
struct ECGRecordView: View {
    @EnvironmentObject var model: AppModel
    let simulated: Bool
    let onClose: () -> Void
    @State private var started = false
    @State private var result: ECGRecording?

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                VStack(spacing: 1) {
                    Text(simulated ? "Demostración" : "Electrocardiograma").dsFont(17, .semibold).foregroundStyle(DS.t1)
                    if simulated { Text("Señal sintética").dsFont(12).foregroundStyle(DS.t2) }
                }
                HStack {
                    Button {
                        if result == nil { model.cancelECG() }
                        onClose()
                    } label: {
                        Text(result == nil ? "Cancelar" : "Cerrar").dsFont(16, .semibold).foregroundStyle(DS.t1)
                            .padding(.horizontal, 16).frame(height: 36).background(DS.card, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
            }
            .frame(height: 52).padding(.horizontal, DS.gutter).padding(.top, 4)
            if let r = result {
                ScrollView { ECGDetailContent(recording: r).padding(.horizontal, DS.gutter).padding(.top, 6) }
            } else if started {
                Spacer()
                ZStack {
                    Circle().stroke(DS.fill, lineWidth: 12)
                    Circle().trim(from: 0, to: model.ecgProgress)
                        .stroke(DS.cor, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: model.ecgProgress)
                    VStack(spacing: 2) {
                        Text("\(Int(30 - model.ecgProgress * 30))").dsFont(64, .semibold).foregroundStyle(DS.t1)
                        Text("segundos").dsFont(16).foregroundStyle(DS.t2)
                    }
                }
                .frame(width: 210, height: 210)
                VStack(spacing: 8) {
                    Text(simulated ? "Generando una señal sintética de demostración…" : "No te muevas y mantén el dedo sobre la pulsera.")
                        .dsFont(17, .medium).foregroundStyle(DS.t1)
                    if simulated {
                        Text("Con una Pulse Band MG: siéntate, apoya el brazo y toca el sensor con un dedo de la otra mano.")
                            .dsFont(15).foregroundStyle(DS.t2)
                    }
                }
                .multilineTextAlignment(.center).padding(.horizontal, 36).padding(.top, 40)
                Spacer(); Spacer()
            } else {
                Spacer()
                Image(systemName: "hand.point.up.left.fill").font(.system(size: 54)).foregroundStyle(DS.cor)
                Text("Antes de empezar").dsFont(22, .semibold).foregroundStyle(DS.t1).padding(.top, 16)
                Text("Siéntate, apoya el brazo en una mesa y toca el sensor de la pulsera con un dedo de la otra mano durante 30 segundos.")
                    .dsFont(16).foregroundStyle(DS.t2).multilineTextAlignment(.center).padding(.horizontal, 32).padding(.top, 8)
                Spacer()
                Button { start() } label: { Text("Empezar").frame(maxWidth: .infinity) }
                    .buttonStyle(DSButtonStyle(tint: DS.cor, fullWidth: true))
                    .padding(.horizontal, DS.gutter).padding(.bottom, 20)
            }
        }
        .background(DS.bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear { if simulated && !started { start() } }
        .onChange(of: model.lastFinishedECG) { _, id in
            guard started, let id else { return }
            result = model.ecgRecordings.first { $0.id == id }
        }
    }

    private func start() {
        started = true
        model.startECG(simulated: simulated)
    }
}

// MARK: - 16 Registro

struct ECGDetailView: View {
    @EnvironmentObject var model: AppModel
    let recording: ECGRecording
    @State private var url: URL?

    var body: some View {
        DSScreen("Registro", subtitle: "\(DSFmt.dayMonth(DayKey.string(ts: recording.start))) · \(Fmt.time(recording.start))", back: "ECG") {
            if let url { ShareLink(item: url) { DSCircleButton(icon: "square.and.arrow.up") } }
        } content: {
            ECGDetailContent(recording: recording)
        }
        .task { if recording.source != .simulated { url = model.ecgPDF(recording) } }
    }
}

struct ECGDetailContent: View {
    @EnvironmentObject var model: AppModel
    let recording: ECGRecording
    @State private var full: ECGRecording?
    @State private var analysis: ECGAnalysis?
    @State private var pdfURL: URL?

    private func check(_ text: String, _ ok: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: ok ? "checkmark" : "exclamationmark").font(.system(size: 11, weight: .bold))
                .foregroundStyle(ok ? DSLevel.buena.ink : DSLevel.justa.ink)
                .frame(width: 24, height: 24).background((ok ? DS.buena : DS.justa).opacity(0.25), in: Circle())
            Text(text).dsFont(16).foregroundStyle(ok ? DS.t1 : DSLevel.justa.ink)
        }
    }

    var body: some View {
        let demo = recording.source == .simulated
        VStack(alignment: .leading, spacing: DS.stack) {
            if demo {
                Label("Demostración · señal sintética generada por la app. No es un registro de tu corazón ni un resultado médico.",
                      systemImage: "exclamationmark.triangle.fill")
                    .dsFont(14, .semibold).foregroundStyle(DSLevel.justa.ink)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(DS.justa.opacity(0.18), in: RoundedRectangle(cornerRadius: 12))
            }
            if let a = analysis {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Circle().fill(ECGRow.color(a.rhythm)).frame(width: 9, height: 9)
                                Text(a.rhythm.title).dsFont(24, .semibold).foregroundStyle(DS.t1)
                            }
                            Text("\(source) · \(Int((full ?? recording).durationSeconds.rounded())) s").dsFont(14).foregroundStyle(DS.t3)
                        }
                        Spacer()
                        if let hr = a.heartRate { HoyValue(value: "\(Int(hr.rounded()))", unit: "lpm", size: 34) }
                    }
                    Text(a.rhythm.explanation).dsFont(16).foregroundStyle(DS.t1).fixedSize(horizontal: false, vertical: true)
                    if a.rhythm != .inconclusive {
                        DSDivider()
                        VStack(alignment: .leading, spacing: 10) {
                            check("Fibrilación auricular no detectada", a.rhythm != .irregular)
                            check("Frecuencia alta no detectada", a.rhythm != .highHeartRate)
                            check("Frecuencia baja no detectada", a.rhythm != .lowHeartRate)
                            check("Ritmo sinusal", a.rhythm == .sinus)
                        }
                    }
                }
                .dsCard(padding: 16)
            }
            if let f = full {
                DSSectionHeader("Trazado", note: "25 mm/s · 10 mm/mV")
                ECGStrip(recording: f, peaks: analysis?.rPeaks ?? []).dsCard(padding: 12)
            }
            if let url = pdfURL, !demo {
                ShareLink(item: url) { Label("Compartir PDF para el médico", systemImage: "doc.text").frame(maxWidth: .infinity) }
                    .buttonStyle(DSButtonStyle(tint: DS.cor, fullWidth: true))
            }
            SaludFootnote(Rhythm.disclaimer)
        }
        .onAppear {
            full = model.fullECG(recording) ?? recording
            if let f = full { analysis = ECGAnalyzer.analyze(f) }
            pdfURL = model.ecgPDF(recording)
        }
    }

    private var source: String {
        switch recording.source {
        case .whoopMG: return "Pulse Band MG"
        case .appleWatch: return "Apple Watch"
        case .simulated: return "Demostración"
        }
    }
}

/// The trace on ECG paper (25 mm/s, 10 mm/mV), scrollable, 10 s per row.
struct ECGStrip: View {
    let recording: ECGRecording
    let peaks: [Int]

    var body: some View {
        let filtered = ECGAnalyzer.displaySignal(recording.samples, rate: recording.sampleRate)
        let rows = max(1, Int(ceil(recording.durationSeconds / 10)))
        VStack(spacing: 8) {
            ForEach(0..<rows, id: \.self) { r in
                Canvas { ctx, size in
                    let pxPerSec = size.width / 10
                    let pxPerMV = pxPerSec * 0.4 // 10 mm/mV vs 25 mm/s
                    // Grid: 1 mm (0.04 s) minor, 5 mm major.
                    for k in 0...250 {
                        let x = CGFloat(k) * pxPerSec * 0.04
                        var p = Path()
                        p.move(to: CGPoint(x: x, y: 0))
                        p.addLine(to: CGPoint(x: x, y: size.height))
                        ctx.stroke(p, with: .color(Color.red.opacity(k % 5 == 0 ? 0.35 : 0.12)), lineWidth: k % 5 == 0 ? 0.8 : 0.4)
                    }
                    var y: CGFloat = 0
                    var k = 0
                    while y <= size.height {
                        var p = Path()
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: size.width, y: y))
                        ctx.stroke(p, with: .color(Color.red.opacity(k % 5 == 0 ? 0.35 : 0.12)), lineWidth: k % 5 == 0 ? 0.8 : 0.4)
                        y += pxPerSec * 0.04
                        k += 1
                    }
                    let a = Int(Double(r) * 10 * recording.sampleRate)
                    let b = min(filtered.count, Int(Double(r + 1) * 10 * recording.sampleRate))
                    guard a < b else { return }
                    let mid = size.height / 2
                    var trace = Path()
                    let step = max(1, Int(recording.sampleRate / 200))
                    var i = a
                    while i < b {
                        let pt = CGPoint(x: CGFloat(Double(i - a) / recording.sampleRate) * pxPerSec,
                                         y: mid - CGFloat(max(-2, min(2, filtered[i]))) * pxPerMV)
                        if i == a { trace.move(to: pt) } else { trace.addLine(to: pt) }
                        i += step
                    }
                    ctx.stroke(trace, with: .color(.white), lineWidth: 1.2)
                    for p in peaks where p >= a && p < b {
                        let x = CGFloat(Double(p - a) / recording.sampleRate) * pxPerSec
                        ctx.fill(Path(ellipseIn: CGRect(x: x - 2, y: 4, width: 4, height: 4)), with: .color(DSLevel.justa.mark))
                    }
                }
                .frame(height: 130)
                .background(DS.bg, in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }
}
