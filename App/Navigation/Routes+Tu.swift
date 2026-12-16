import SwiftUI
import PulseStore
import PulseFeatures
import PulseAnalytics

// E · Tú (studio APP/E-tu, mapa.md). Owned by the Tú area: add cases here, map them in `TuDestination`, list them
// in `shots` (`-PulseScreen r.tu.<name>`). The battery metric goes in `TuMetricDestination`.

enum TuRoute: AreaRoute {
    /// 02 Perfil.
    case perfil
    /// 03 Pulsera (estado).
    case pulsera
    /// 04 Pulsera, avanzado.
    case pulseraAvanzado
    /// 06–07 Emparejar (full screen), from a step (0 liberar · 1 tocar · 2 elegir).
    case emparejar(step: Int)
    /// 08 Registro de conexión.
    case registro
    /// 09 Guía de emparejamiento.
    case guiaEmparejamiento
    /// 10 Avisos.
    case avisos
    /// 11 Conexiones.
    case conexiones
    /// 12–13 Importar historial.
    case importar
    /// 14 Copias y almacenamiento.
    case copias
    /// 16 Diario de hábitos.
    case diario
    /// 17 Doble toque.
    case dobleToque
    /// 18–19 Guía de Pulso (full screen, from a page).
    case guia(page: Int)
    /// 20 Cómo se calcula cada métrica.
    case comoSeCalcula
    /// 21 Acerca de Pulso.
    case acerca
    /// Privacidad (desde Acerca de).
    case privacidad

    var presentation: RoutePresentation {
        switch self {
        case .emparejar, .guia: return .cover
        default: return .push
        }
    }

    static let shots: [(String, TuRoute)] = [
        ("perfil", .perfil), ("pulsera", .pulsera), ("pulseraAvanzado", .pulseraAvanzado), ("emparejar", .emparejar(step: 0)),
        ("emparejarTocar", .emparejar(step: 1)), ("emparejarElegir", .emparejar(step: 2)),
        ("registro", .registro), ("guiaEmparejamiento", .guiaEmparejamiento), ("avisos", .avisos), ("conexiones", .conexiones),
        ("importar", .importar), ("copias", .copias), ("diario", .diario), ("dobleToque", .dobleToque),
        ("guia", .guia(page: 0)), ("guiaRecarga", .guia(page: 3)), ("comoSeCalcula", .comoSeCalcula), ("acerca", .acerca), ("privacidad", .privacidad),
    ]
}

struct TuDestination: View {
    @EnvironmentObject var model: AppModel
    let route: TuRoute

    var body: some View {
        switch route {
        case .perfil: ProfileEditor(profile: model.profile)
        case .pulsera: DeviceView()
        case .pulseraAvanzado: DeviceView(tab: 1)
        case .emparejar(let step): PairingFlowView(startStep: step)
        case .registro: ConnectionLogView()
        case .guiaEmparejamiento: PairingGuideView()
        case .avisos: NotificationsView()
        case .conexiones: IntegrationsView(strava: model.strava)
        case .importar: WhoopImportView()
        case .copias: StorageView()
        case .diario: JournalEditor()
        case .dobleToque: TuDoubleTapView()
        case .guia(let page): GuideView(startPage: page)
        case .comoSeCalcula: MethodologyView()
        case .acerca: TuAboutView()
        case .privacidad: TuPrivacyView()
        }
    }
}

struct TuMetricDestination: View {
    let kind: MetricKind

    var body: some View {
        switch kind {
        case .bateria: TuBatteryView()
        default: EmptyView()
        }
    }
}
