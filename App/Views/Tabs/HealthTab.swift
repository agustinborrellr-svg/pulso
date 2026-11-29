import SwiftUI

/// Tab «Salud» (studio D-salud 01): the redesigned root (`HealthView`). Análisis (Inteligencia · Tendencias) opens from
/// it (`SaludRoute.analisis`). `part: 1` (old screenshot name `trends`) shows Análisis as the root.
struct HealthTab: View {
    let part: Int

    init(part: Int = 0) {
        self.part = part
    }

    var body: some View {
        if part == 0 { HealthView() } else { TrendsView() }
    }
}
