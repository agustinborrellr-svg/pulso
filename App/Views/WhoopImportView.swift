import SwiftUI
import UniformTypeIdentifiers
import PulseAnalytics

/// Importar historial (studio E-tu 12–13): the CSV export of another app (never named in the UI): add any of its CSV files (all optional, several at once), see what
/// each one is, then import.
struct WhoopImportView: View {
    @EnvironmentObject var model: AppModel
    /// Name of the screen the back pill returns to.
    var back = "Tú"
    @State private var files: [WhoopExport.File] = []
    @State private var unreadable: [String] = []
    @State private var picking = false
    @State private var working = false
    @State private var result: WhoopImportSummary?

    private var recognised: [(kind: WhoopExport.Kind, file: WhoopExport.File)] {
        files.compactMap { f in WhoopExport.kind(of: f.text).map { ($0, f) } }
    }

    /// Files of other apps' exports (`OtherExports`), read into imported days.
    private var others: [(kinds: [OtherExports.Kind], file: WhoopExport.File)] {
        files.compactMap { f in
            guard WhoopExport.kind(of: f.text) == nil, let r = OtherExports.recognise(name: f.name, text: f.text) else { return nil }
            return (r.kinds, f)
        }
    }

    private var unrecognised: [WhoopExport.File] {
        files.filter { WhoopExport.kind(of: $0.text) == nil && OtherExports.recognise(name: $0.name, text: $0.text) == nil }
    }

    /// The four slots of the CSV export stay as a guide until another app's files are chosen.
    private var showSlots: Bool { others.isEmpty || !recognised.isEmpty }

    var body: some View {
        if let r = result {
            resultScreen(r)
        } else {
            pickScreen
        }
    }

    // MARK: 12 Importar

    private var pickScreen: some View {
        DSScreen("Importar", subtitle: "tu historial", back: back) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "square.and.arrow.down").font(.system(size: 18, weight: .medium)).foregroundStyle(DS.t1).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sube aquí los archivos de tu app anterior").dsFont(16, .semibold).foregroundStyle(DS.t1)
                    Text("En tu app anterior, pide la exportación de tus datos. Elige aquí el .zip tal como te llega, la carpeta o los archivos sueltos: Pulse reconoce cada uno por su contenido.")
                        .dsFont(13.5).foregroundStyle(DS.t2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .dsCard(padding: 14)

            DSGroupLabel("Archivos", note: files.isEmpty ? nil : "\(recognised.count + others.count) reconocidos")
            DSGroup(footer: "Todos opcionales. Puedes elegir varios a la vez, en español o en inglés.") {
                if showSlots {
                    ForEach(WhoopExport.Kind.allCases, id: \.self) { kind in
                        slot(kind)
                    }
                }
                ForEach(otherKinds, id: \.kind) { k in
                    DSRow(icon: "checkmark.circle.fill", iconColor: DSLevel.buena.mark, label: k.kind.label,
                          subtitle: k.count == 1 ? "1 archivo" : "\(k.count) archivos")
                }
                ForEach(unrecognised, id: \.name) { f in
                    DSRow(icon: "questionmark.circle", iconColor: DSLevel.justa.ink, label: f.name,
                          subtitle: "No es un archivo de exportación compatible: no se importará") {
                        removeButton(f.name)
                    }
                }
                ForEach(unreadable, id: \.self) { name in
                    DSRow(icon: "exclamationmark.triangle", iconColor: DSLevel.baja.ink, label: name, subtitle: "No se ha podido leer")
                }
                Button { picking = true } label: {
                    DSRow(icon: "plus", iconColor: DS.t1, label: files.isEmpty ? "Elegir archivos" : "Añadir más archivos")
                }
                .buttonStyle(.plain)
            }

            Button {
                working = true
                let chosen = recognised.map(\.file)
                let other = others.map(\.file)
                // Let the spinner draw before the import runs on the main actor.
                DispatchQueue.main.async {
                    result = model.importWhoop(chosen, other: other)
                    files = []
                    unreadable = []
                    working = false
                }
            } label: {
                HStack(spacing: 8) {
                    if working { ProgressView().tint(DS.recarga) } else { Image(systemName: "square.and.arrow.down") }
                    Text(importTitle)
                }
            }
            .buttonStyle(DSButtonStyle(tint: DS.recarga, fullWidth: true))
            .disabled(nothingChosen || working)
            .opacity(nothingChosen ? 0.45 : 1)
            .padding(.top, 8)
            TuFootnote("Puedes repetirlo: no duplica nada ni pisa tu diario. Con tu historial, Pulse conoce tus valores normales desde el primer día. Los días que mida tu pulsera mandan sobre los importados.")
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.zip, .folder, .commaSeparatedText, .json, .plainText, .text],
                      allowsMultipleSelection: true) { r in
            if case .success(let urls) = r { add(urls) }
        }
    }

    /// Short names for the four kinds of file (never the brand of the other app).
    private func title(_ kind: WhoopExport.Kind) -> (String, String?) {
        switch kind {
        case .cycles: return ("Ciclos", "Recarga, VFC, esfuerzo")
        case .sleeps: return ("Sueño", nil)
        case .workouts: return ("Entrenamientos", nil)
        case .journal: return ("Diario", nil)
        }
    }

    // MARK: 13 Resultado

    private func resultScreen(_ r: WhoopImportSummary) -> some View {
        DSScreen("Importar", subtitle: "tu historial", back: back) {
            Button("Hecho") { result = nil }
                .buttonStyle(DSButtonStyle(size: .small, gray: true))
        } content: {
            VStack(spacing: 8) {
                Image(systemName: r.error == nil ? "checkmark" : "exclamationmark.triangle")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(r.error == nil ? DSLevel.buena.ink : DSLevel.baja.ink)
                    .frame(width: 44, height: 44)
                    .background((r.error == nil ? DSLevel.buena.mark : DSLevel.baja.mark).opacity(0.18), in: Circle())
                if r.days > 0 {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(r.days)").dsFont(48, .semibold, relativeTo: .largeTitle).foregroundStyle(DS.t1)
                        Text(r.days == 1 ? "día" : "días").dsFont(18, .medium).foregroundStyle(DS.t2)
                    }
                    Text("en tu historial · líneas base listas").dsFont(15).foregroundStyle(DS.t2)
                } else if let e = r.error {
                    Text(e).dsFont(15).foregroundStyle(DSLevel.baja.ink).multilineTextAlignment(.center)
                } else if r.nothingDone {
                    Text("No había nada nuevo que importar.").dsFont(15).foregroundStyle(DS.t2)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .dsCard(padding: 16)

            if !r.files.isEmpty || r.stored.journal > 0 || r.otherDays > 0 {
                DSGroupLabel("Resultado")
                DSGroup(footer: "Antes de importar, Pulse hizo una copia de seguridad.") {
                    ForEach(r.files, id: \.name) { f in
                        fileRow(f, stored: r.stored)
                    }
                    if r.otherDays > 0 {
                        DSRow(icon: "doc", label: "Historial de otra app", value: "\(r.otherDays) días")
                    }
                    if r.stored.journal > 0 {
                        DSRow(icon: "book.closed", label: "Diario", value: "\(r.stored.journal) respuestas")
                    }
                }
            }
        }
    }

    private func fileRow(_ f: WhoopExport.FileReport, stored: WhoopExport.Stored) -> some View {
        guard let kind = f.kind else {
            return DSRow(icon: "doc", iconColor: DSLevel.justa.ink, label: f.name, subtitle: "No es compatible: ignorado")
        }
        var sub: String? = f.skipped > 0 ? "\(f.skipped) vacías o sin datos" : nil
        var value = "\(f.used) de \(f.rows)"
        if kind == .workouts {
            value = "\(stored.workoutsNew + stored.workoutsLinked + stored.workoutsKnown)"
            sub = workoutLine(stored)
        }
        return DSRow(icon: "doc", label: title(kind).0, subtitle: sub, value: value)
    }

    private var nothingChosen: Bool { recognised.isEmpty && others.isEmpty }

    /// Other apps' files grouped by what they hold (a monthly export brings dozens of the same kind).
    private var otherKinds: [(kind: OtherExports.Kind, count: Int)] {
        OtherExports.Kind.allCases.compactMap { k in
            let n = others.filter { $0.kinds.first == k }.count
            return n > 0 ? (k, n) : nil
        }
    }

    private var importTitle: String {
        let n = recognised.count + others.count
        return n == 0 ? "Importar" : "Importar \(n) archivo\(n == 1 ? "" : "s")"
    }

    @ViewBuilder
    private func slot(_ kind: WhoopExport.Kind) -> some View {
        let t = title(kind)
        if let f = recognised.first(where: { $0.kind == kind })?.file {
            DSRow(icon: "checkmark.circle.fill", iconColor: DSLevel.buena.mark,
                  label: t.1.map { "\(t.0) · \($0)" } ?? t.0, subtitle: "\(f.name) · \(rowCount(f)) filas") {
                removeButton(f.name)
            }
        } else {
            DSRow(icon: "circle.dashed", iconColor: DS.t3, label: t.0, subtitle: "Opcional · \(kind.fileName)", keyValue: true)
        }
    }

    private func removeButton(_ name: String) -> some View {
        Button {
            files.removeAll { $0.name == name }
        } label: {
            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(DS.t2)
                .frame(width: 22, height: 22).background(DS.fill, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Quitar \(name)")
    }

    private func rowCount(_ f: WhoopExport.File) -> Int {
        max(0, f.text.split(whereSeparator: \.isNewline).count - 1)
    }

    /// Takes a .zip as it arrives, a folder (searched inside) or loose CSV files.
    private func add(_ urls: [URL]) {
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                let found = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil,
                                                           options: [.skipsHiddenFiles])?
                    .compactMap { $0 as? URL }
                    .filter { $0.pathExtension.lowercased() == "zip" || OtherExports.worthReading($0.path) } ?? []
                if found.isEmpty, !unreadable.contains(url.lastPathComponent) { unreadable.append(url.lastPathComponent) }
                for f in found { addFile(f) }
            } else {
                addFile(url)
            }
        }
        result = nil
    }

    private func addFile(_ url: URL) {
        let name = url.lastPathComponent
        guard let data = try? Data(contentsOf: url) else { return markUnreadable(name) }
        if ZipReader.isZip(data) {
            guard let entries = try? ZipReader.entries(data, keep: OtherExports.worthReading) else {
                return markUnreadable(name)
            }
            if entries.isEmpty { return markUnreadable(name) }
            unreadable.removeAll { $0 == name }
            for e in entries { addText(e.data, name: (e.name as NSString).lastPathComponent) }
        } else {
            addText(data, name: name)
        }
    }

    private func addText(_ data: Data, name: String) {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) else {
            return markUnreadable(name)
        }
        unreadable.removeAll { $0 == name }
        let file = WhoopExport.File(name: name, text: text)
        // One file per kind: a newer pick of the same kind (or the same name) replaces the old one.
        let kind = WhoopExport.kind(of: text)
        files.removeAll { $0.name == name || (kind != nil && WhoopExport.kind(of: $0.text) == kind) }
        files.append(file)
    }

    private func markUnreadable(_ name: String) {
        if !unreadable.contains(name) { unreadable.append(name) }
    }

    private func workoutLine(_ r: WhoopExport.Stored) -> String {
        var parts = ["\(r.workoutsNew) nuevos"]
        if r.workoutsLinked > 0 { parts.append("\(r.workoutsLinked) unidos a los tuyos") }
        if r.workoutsKnown > 0 { parts.append("\(r.workoutsKnown) ya importados") }
        return parts.joined(separator: ", ")
    }
}
