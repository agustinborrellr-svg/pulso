import Foundation
import PulseStore
import PulseAnalytics

/// What one WHOOP import did, shown in the import screen.
struct WhoopImportSummary {
    var files: [WhoopExport.FileReport] = []
    var stored = WhoopExport.Stored()
    /// Days brought by other apps' files (`OtherExports`), and every distinct day the import touched.
    var otherDays = 0
    var days = 0
    var error: String?

    var nothingDone: Bool { days + stored.workoutsNew + stored.workoutsLinked + stored.journal == 0 }
}

extension AppModel {
    /// Imports any subset of a WHOOP export's CSV files (see `WhoopExport.store`: importing the same
    /// files again changes nothing).
    func importWhoop(_ files: [WhoopExport.File], other: [WhoopExport.File] = []) -> WhoopImportSummary {
        let bundle = WhoopExport.read(files)
        let otherDays = OtherExports.read(other)
        var s = WhoopImportSummary(files: bundle.files)
        // Light: an import never touches the per-second data.
        guard safetyBackup(reason: "importar", content: .light) else {
            s.error = "No se pudo hacer la copia de seguridad previa (¿falta espacio?). No se ha importado nada."
            return s
        }
        do {
            s.stored = try WhoopExport.store(bundle, in: db)
            s.otherDays = try OtherExports.store(otherDays, in: db)
            s.days = Set(bundle.days.map(\.day) + otherDays.map(\.day)).count
        } catch {
            s.error = "No se pudo guardar: \(error.localizedDescription)"
        }
        if s.days > 0 {
            // Baselines of the recent days change with the imported history.
            recompute(fromDay: DayKey.shift(DayKey.string(Date()), days: -30))
        } else {
            reload()
        }
        return s
    }
}
