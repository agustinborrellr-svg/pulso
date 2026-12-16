import SwiftUI

/// Shown on Hoy and Tú while the trial mode is open: the numbers are simulated, and one tap goes back to the real data.
struct DemoSessionBanner: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if model.inDemoSession {
            HStack(spacing: 12) {
                Image(systemName: "sparkles").foregroundStyle(DS.t2).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Modo de prueba").dsFont(15, .semibold).foregroundStyle(DS.t1)
                    Text("Datos simulados, sin pulsera. Tus datos no se tocan.").dsFont(13).foregroundStyle(DS.t2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button("Salir") { model.exitDemoSession() }
                    .buttonStyle(DSButtonStyle(size: .small, gray: true))
                    .disabled(model.analyzing)
            }
            .dsCard()
            .accessibilityElement(children: .combine)
        }
    }
}
