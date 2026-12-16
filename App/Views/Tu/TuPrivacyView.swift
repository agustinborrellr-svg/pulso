import SwiftUI

/// Privacidad (Tú → Acerca de): the same text as docs/legal/privacidad.md, readable without a connection.
struct TuPrivacyView: View {
    private struct Section: Identifiable {
        let title: String
        let text: String
        var id: String { title }
    }

    private let sections: [Section] = [
        Section(title: "Lo corto",
                text: "Pulse no tiene cuentas, servidores ni publicidad, y no recoge ningún dato. Todo lo que mide tu pulsera se guarda y se calcula en tu iPhone. Nadie más, tampoco quien hace Pulse, puede verlo."),
        Section(title: "Qué se guarda y dónde",
                text: "Los datos de tu pulsera (pulso, intervalos entre latidos, movimiento, temperatura de la piel y batería), lo que calcula Pulse con ellos (sueño, recarga, esfuerzo, estrés…), tu perfil (nombre, año de nacimiento, sexo, peso y altura), tu diario, tus alarmas y tus ajustes. Todo vive en una base de datos dentro de la app, en tu iPhone. Las copias de seguridad automáticas se guardan en Archivos → En mi iPhone → Pulse."),
        Section(title: "Qué sale del iPhone, y solo si tú lo pides",
                text: "• Apple Salud: si lo activas, Pulse lee y guarda datos en Salud según los permisos que des. Puedes quitarlos cuando quieras en Ajustes → Salud.\n• Strava: si conectas tu cuenta, Pulse manda a Strava los entrenos que elijas subir.\n• Doble toque: si configuras una dirección web, Pulse la llama cuando tocas la pulsera dos veces. Solo envía la petición que tú definas.\n• Exportar y copias: los archivos que compartes tú (CSV, copias, informes en PDF) van adonde tú decidas.\n• Copia del iPhone en iCloud: si la tienes activada, iOS incluye en ella los datos de Pulse, como con cualquier app (las copias grandes de los datos por segundo quedan fuera)."),
        Section(title: "Qué no hace Pulse",
                text: "No usa analítica, rastreo, identificadores de publicidad ni SDK de terceros. No vende ni comparte datos. No usa los datos de Salud para publicidad y no sube nada a iCloud por su cuenta."),
        Section(title: "Permisos",
                text: "Bluetooth, para hablar con tu pulsera y, si lo activas, emitir tu pulso a otras apps. Salud, para leer y guardar datos. Movimiento, para no confundir un paseo con estrés. Notificaciones, para los avisos y el despertador. Puedes quitar cualquiera en Ajustes; la app sigue funcionando con lo demás."),
        Section(title: "Borrar tus datos",
                text: "Tú → Copias y almacenamiento → Borrar todos mis datos. Si borras la app, iOS borra con ella todo lo guardado en el iPhone; las copias que hayas exportado son tuyas y no se tocan."),
        Section(title: "Salud y medicina",
                text: "Pulse no es un dispositivo médico. Sus métricas son estimaciones de bienestar y no sirven para diagnosticar ni tratar nada. Ante cualquier duda sobre tu salud, consulta a un profesional."),
        Section(title: "Cambios",
                text: "Si esta política cambia, la versión nueva viene con la actualización de la app y se resume en sus novedades."),
    ]

    var body: some View {
        DSScreen("Privacidad", back: "Acerca de") {
            VStack(alignment: .leading, spacing: 22) {
                ForEach(sections) { s in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(s.title).dsFont(17, .semibold, relativeTo: .headline).foregroundStyle(DS.t1)
                            .accessibilityAddTraits(.isHeader)
                        Text(s.text).dsFont(15).foregroundStyle(DS.t2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let url = AppInfo.privacyPolicy {
                    Link("Ver la política en la web", destination: url)
                        .dsFont(15, .semibold).foregroundStyle(DS.t1)
                }
            }
            .padding(.vertical, 8)
        }
    }
}
