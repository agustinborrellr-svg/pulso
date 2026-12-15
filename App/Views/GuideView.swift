import SwiftUI

/// "Guía de Pulso": a short paged tour of how the app works and how to read each number. Opens once
/// after the welcome screens and is always available in Más.
struct GuideView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var page: Int

    static let seenKey = "pulso.guideSeen"

    init(startPage: Int = 0) {
        _page = State(initialValue: startPage)
    }

    struct Page: Identifiable {
        let id: Int
        let symbol: String
        let color: Color
        let kicker: String
        let title: String
        let text: String
        let points: [(String, String)]
    }

    static let pages: [Page] = [
        Page(id: 0, symbol: "waveform.path.ecg", color: DS.cor, kicker: "Pulse en 2 minutos",
             title: "Tu pulsera, sin la nube",
             text: "Pulse habla directamente con tu pulsera por Bluetooth, guarda cada segundo en tu iPhone y calcula todo aquí: recuperación, esfuerzo, sueño, estrés y entrenos.",
             points: [
                ("lock.shield", "Nada sale del teléfono: ni cuenta, ni servidores, ni apps de terceros."),
                ("function", "Cada número tiene su fórmula a la vista: toca cualquier métrica para ver de dónde sale."),
                ("stethoscope", "Son estimaciones de bienestar, no un dispositivo médico."),
             ]),
        Page(id: 1, symbol: "arrow.triangle.2.circlepath", color: DS.recarga, kicker: "Cómo llegan tus datos",
             title: "La pulsera guarda, Pulse descarga",
             text: "La pulsera mide sin parar y guarda varios días aunque el iPhone no esté cerca. Pulse descarga lo nuevo al conectarse, al abrir la app y cada media hora mientras está despierta.",
             points: [
                ("iphone", "Deja Pulse en segundo plano. No la cierres deslizando hacia arriba: así puede seguir conectada."),
                ("antenna.radiowaves.left.and.right", "Bluetooth activado y el iPhone a unos metros. Si te lo dejas, no pierdes nada: se descarga al volver."),
                ("arrow.clockwise", "¿Prisa? Tú → Pulsera → Avanzado → Sincronizar ahora. El Registro de conexión te dice qué está pasando."),
             ]),
        Page(id: 2, symbol: "hourglass", color: DSLevel.justa.mark, kicker: "Los primeros días",
             title: "Pulse aprende cómo eres tú",
             text: "Todo se compara con tu propio normal, no con una media de la población. Por eso al principio hay que esperar un poco.",
             points: [
                ("moon.stars", "4 noches para la primera recuperación."),
                ("chart.line.uptrend.xyaxis", "2 a 4 semanas para que tus líneas base sean finas."),
                ("square.and.arrow.down", "¿Vienes de otra pulsera? Importa tu historial en Tú → Importar historial y empiezas con meses de datos."),
             ]),
        Page(id: 3, symbol: "heart.circle", color: DS.recarga, kicker: "Recarga · 0–100",
             title: "¿Cómo de preparado estás hoy?",
             text: "Sale de la noche: tu VFC y tu pulso en reposo frente a tu normal, y lo que dormiste frente a lo que necesitabas.",
             points: [
                ("waveform.path.ecg", "VFC por encima de tu normal suma."),
                ("heart.fill", "Pulso en reposo por debajo de tu normal suma."),
                ("moon.fill", "Dormir lo que necesitabas suma."),
                ("circle.lefthalf.filled", "Baja (0–39) · Justa (40–59) · Buena (60–79) · Excelente (80–100). Con Baja, día suave."),
             ]),
        Page(id: 4, symbol: "flame", color: DS.act, kicker: "Esfuerzo · 0–21",
             title: "Cuánto has cargado al cuerpo",
             text: "Suma el tiempo que pasas con el pulso alto durante todo el día, entrenos y vida normal. La escala es logarítmica: cada punto cuesta más que el anterior.",
             points: [
                ("figure.walk", "0–9: día ligero o de descanso."),
                ("figure.run", "10–17: entreno normal o día movido."),
                ("bolt.heart", "18–21: muy exigente. En Hoy verás el esfuerzo que te conviene según tu recuperación."),
             ]),
        Page(id: 5, symbol: "moon.zzz", color: DS.sueno, kicker: "Sueño",
             title: "Lo que dormiste frente a lo que necesitabas",
             text: "La necesidad de sueño sube con el esfuerzo de ayer y con la deuda que arrastras. El rendimiento es lo dormido entre lo necesario.",
             points: [
                ("bed.double", "Fases (ligero, profundo, REM) estimadas con pulso, VFC y movimiento: úsalas como orientación."),
                ("clock.badge.checkmark", "La consistencia mide si te acuestas y levantas a horas parecidas: pesa más de lo que parece."),
                ("moon.haze", "«Me voy a dormir» en Sueño te dice a qué hora acostarte para despertar recuperado."),
             ]),
        Page(id: 6, symbol: "brain.head.profile", color: DS.cor, kicker: "Análisis",
             title: "Patrones que solo salen de tus datos",
             text: "Pulse busca lo que es raro en ti y lo que de verdad te afecta, y solo cuando hay datos suficientes.",
             points: [
                ("waveform.path", "Coherencia: si tus constantes de anoche encajan con tu patrón. Baja cuando varias se desvían a la vez."),
                ("sparkles", "Previsión de mañana con rango, y un simulador: ¿y si duermo una hora más o no bebo?"),
                ("book.closed", "Hábitos: apunta en el diario (alcohol, cafeína tarde, pantallas…) y con unas semanas verás cuánto te afecta cada uno."),
             ]),
        Page(id: 7, symbol: "cross.case", color: DSLevel.justa.mark, kicker: "Avisos de salud",
             title: "Cuando algo no cuadra",
             text: "Si la temperatura, el pulso en reposo y la VFC se salen de lo normal a la vez, Pulse te avisa de que podrías estar incubando algo. Suele adelantarse uno o dos días a los síntomas.",
             points: [
                ("exclamationmark.triangle", "No es un diagnóstico: el alcohol, el calor o un viaje dan señales parecidas."),
                ("bell.badge", "Elige qué avisos quieres en Tú → Avisos."),
             ]),
        Page(id: 8, symbol: "alarm", color: DS.sueno, kicker: "Despertador",
             title: "Te despierta la pulsera, con vibración",
             text: "Puedes poner varias alarmas, con hora distinta cada día de la semana. Si la vibración no te despierta, suena el iPhone.",
             points: [
                ("clock", "Hora fija: vibra a la hora exacta."),
                ("waveform", "Inteligente: dentro de una ventana, vibra cuando estás en sueño ligero."),
                ("iphone.radiowaves.left.and.right", "Para que vibre con el iPhone bloqueado, deja Pulse en segundo plano al acostarte. Doble toque en la pulsera para posponer."),
             ]),
        Page(id: 9, symbol: "figure.run.circle", color: DS.act, kicker: "Live y entrenos",
             title: "Tu pulso en directo",
             text: "En la pestaña Live ves el pulso segundo a segundo, tu zona y puedes grabar un entreno, con intervalos guiados por vibración y voz.",
             points: [
                ("figure.mixed.cardio", "Los entrenos se detectan solos; luego puedes cambiarles el deporte."),
                ("arrow.up.right.square", "Se pueden mandar a Apple Salud y a Strava (Tú → Conexiones)."),
                ("dot.radiowaves.left.and.right", "La pulsera puede hacer de pulsómetro para otras apps y aparatos de gimnasio."),
             ]),
        Page(id: 10, symbol: "checkmark.seal", color: DSLevel.buena.mark, kicker: "Listo",
             title: "Tres costumbres y ya está",
             text: "Con esto Pulse funciona solo. Puedes volver a esta guía cuando quieras desde Tú → Guía de Pulse.",
             points: [
                ("1.circle", "Lleva la pulsera también para dormir: la noche es la mitad de los datos."),
                ("2.circle", "No cierres la app deslizando; ábrela por la mañana para ver tu recuperación."),
                ("3.circle", "Apunta tus hábitos de vez en cuando: es lo que convierte los números en consejos para ti."),
             ]),
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("\(page + 1) de \(Self.pages.count)").dsFont(14, .medium).foregroundStyle(DS.t2)
                Spacer()
                Button("Cerrar") { dismiss() }
                    .buttonStyle(DSButtonStyle(size: .small, gray: true))
            }
            .padding(.horizontal, DS.gutter)
            .padding(.top, 10)

            TabView(selection: $page) {
                ForEach(Self.pages) { p in
                    GuidePage(page: p).tag(p.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            progress
                .padding(.horizontal, DS.gutter)
                .padding(.bottom, 16)

            Button(page < Self.pages.count - 1 ? "Siguiente" : "Empezar a usar Pulse") {
                if page < Self.pages.count - 1 {
                    withAnimation { page += 1 }
                } else {
                    dismiss()
                }
            }
            .buttonStyle(DSButtonStyle(tint: Self.pages[page].color, fullWidth: true))
            .padding(.horizontal, DS.gutter)
            .padding(.bottom, 12)
        }
        .dsBackground()
        .preferredColorScheme(.dark)
        .onDisappear { UserDefaults.standard.set(true, forKey: Self.seenKey) }
    }

    private var progress: some View {
        HStack(spacing: 5) {
            ForEach(Self.pages) { p in
                Capsule()
                    .fill(p.id == page ? Self.pages[page].color : DS.fill2)
                    .frame(height: 3)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: page)
        .accessibilityHidden(true)
    }
}

private struct GuidePage: View {
    let page: GuideView.Page

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                art
                    .frame(maxWidth: .infinity)
                    .frame(height: 210)
                    .padding(.top, 12)
                    .padding(.bottom, 8)
                Text(page.kicker).dsFont(14, .semibold).foregroundStyle(page.color)
                Text(page.title).dsFont(28, .bold, relativeTo: .title1, maxScale: 1.3).foregroundStyle(DS.t1)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(page.text).dsFont(16).foregroundStyle(DS.t2)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(page.points.enumerated()), id: \.offset) { i, point in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: point.0).font(.system(size: 14, weight: .semibold)).foregroundStyle(page.color)
                                .frame(width: 22).padding(.top, 1)
                            Text(point.1).dsFont(15).foregroundStyle(DS.t1)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        if i < page.points.count - 1 { DSDivider(inset: 48) }
                    }
                }
                .background(DS.card, in: RoundedRectangle(cornerRadius: DS.radius, style: .continuous))
                .padding(.top, 6)
            }
            .padding(.horizontal, DS.gutter)
            .padding(.bottom, 20)
        }
        .pulseScrollBottom()
        .scrollIndicators(.hidden)
    }

    /// The first page draws the band talking to the phone; the rest, the page's symbol.
    @ViewBuilder
    private var art: some View {
        if page.id == 0 {
            HStack(spacing: 18) {
                StrapIllustration().frame(width: 90, height: 170)
                VStack(spacing: 8) {
                    Image(systemName: "icloud.slash").font(.system(size: 26, weight: .medium)).foregroundStyle(DS.t2)
                    HStack(spacing: 7) { ForEach(0..<5, id: \.self) { _ in Circle().fill(DS.t3).frame(width: 4, height: 4) } }
                }
                VStack(spacing: 6) {
                    Image(systemName: "waveform.path.ecg").font(.system(size: 26, weight: .semibold)).foregroundStyle(DS.cor)
                }
                .frame(width: 70, height: 130)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(DS.fill2, lineWidth: 2))
            }
            .accessibilityHidden(true)
        } else {
            Image(systemName: page.symbol)
                .font(.system(size: 64, weight: .light))
                .foregroundStyle(page.color)
                .frame(width: 150, height: 150)
                .background(page.color.opacity(0.10), in: Circle())
                .accessibilityHidden(true)
        }
    }
}
