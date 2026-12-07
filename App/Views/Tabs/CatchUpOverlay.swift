import SwiftUI

/// A big download (hours of history) and the analysis after it, over the whole app: the app blurred behind, the
/// logo breathing slowly inside a thin white ring that closes as it goes. «Seguir usando Pulse» hides it.
struct CatchUpOverlay: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathe = false

    var body: some View {
        let p = model.catchUpProgress
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
            DS.bg.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 0) {
                Spacer()
                ZStack {
                    Circle().stroke(Color.white.opacity(0.10), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: max(p, 0.015))
                        .stroke(Color.white.opacity(0.92), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeOut(duration: 1.2), value: p)
                    Image("Logo")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 132, height: 132)
                        .clipShape(Circle())
                        .scaleEffect(breathe ? 1.03 : 0.98)
                }
                .frame(width: 168, height: 168)
                // A soft halo that breathes with the logo, behind the ring without changing its size.
                .background {
                    Circle()
                        .fill(RadialGradient(colors: [Color.white.opacity(0.10), .clear], center: .center, startRadius: 40, endRadius: 150))
                        .frame(width: 300, height: 300)
                        .scaleEffect(breathe ? 1.06 : 0.94)
                        .allowsHitTesting(false)
                }
                VStack(spacing: 6) {
                    Text(title).dsFont(19, .semibold).foregroundStyle(DS.t1)
                    Text(subtitle).dsFont(15).foregroundStyle(DS.t2).multilineTextAlignment(.center)
                }
                .padding(.top, 34)
                .padding(.horizontal, 40)
                Spacer()
                Button { model.catchUpHidden = true } label: {
                    Text("Seguir usando Pulse").dsFont(15, .medium).foregroundStyle(DS.t2)
                        .padding(.horizontal, 18).frame(height: 40)
                }
                .buttonStyle(.plain)
                .padding(.bottom, 24)
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) { breathe = true }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(title). \(subtitle)")
        .accessibilityValue("\(Int(p * 100)) %")
    }

    private var title: String { model.syncSpan != nil ? "Descargando tus datos" : "Calculando tus métricas" }

    private var subtitle: String {
        guard let s = model.syncSpan else { return "Sueño, recarga, esfuerzo y estrés con lo nuevo." }
        return "Ya tienes hasta " + Self.when(s.last) + ".\nMantén la pulsera cerca."
    }

    /// "las 03:12", "las 03:12 de ayer", "el 2 dic a las 03:12".
    static func when(_ ts: Int) -> String {
        let d = Date(timeIntervalSince1970: TimeInterval(ts))
        let cal = Calendar.current
        let clock = Fmt.clock(d)
        if cal.isDateInToday(d) { return "las \(clock)" }
        if cal.isDateInYesterday(d) { return "las \(clock) de ayer" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.setLocalizedDateFormatFromTemplate("d MMM")
        return "el \(f.string(from: d)) a las \(clock)"
    }
}
