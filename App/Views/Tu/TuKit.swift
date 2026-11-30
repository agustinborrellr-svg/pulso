import SwiftUI
import PulsoFeatures

// Small pieces shared by the Tú screens (studio E-tu).

/// Names and status words for the strap, from what the strap itself reported.
enum TuBand {
    @MainActor static func modelName(_ model: AppModel) -> String {
        if model.identity.hardware.isEmpty && model.identity.model.isEmpty { return "Pulse Band" }
        return model.identity.isMG ? "Pulse Band MG" : "Pulse Band 5.0"
    }

    /// "Pulse Band 5.0" (the model), never the advertised brand name.
    @MainActor static func name(_ model: AppModel) -> String {
        let m = modelName(model)
        return m == "Pulse Band" ? "Pulse Band 5.0" : m
    }

    static func statusLine(_ s: ConnectionStatus) -> String {
        switch s.kind {
        case .connected: return "Conectada · al día"
        case .pending: return "Conectada · pendiente"
        default: return s.title
        }
    }

    static func statusColor(_ s: ConnectionStatus) -> Color {
        switch s.kind {
        case .connected: return DSLevel.buena.ink
        case .syncing, .connecting: return DS.recarga
        case .pending: return DSLevel.justa.ink
        case .problem: return DSLevel.baja.ink
        case .disconnected, .noStrap: return DS.t2
        }
    }
}

/// Horizontal battery bar (white fill, red when low, green while charging).
struct TuBatteryBar: View {
    let level: Double
    var charging = false

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(DS.fill2)
                Capsule().fill(charging ? DSLevel.buena.mark : (level < 20 ? DSLevel.baja.mark : DS.t1))
                    .frame(width: max(4, g.size.width * min(max(level, 0), 100) / 100))
            }
        }
    }
}

/// Tinted note card (warnings, tips).
struct TuNote: View {
    let text: String
    var icon = "info.circle"
    var tint: Color = DS.recarga

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(text).dsFont(14, .medium, relativeTo: .subheadline).foregroundStyle(tint)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Numbered step row ("1  Libera la pulsera / text").
struct TuStepRow: View {
    let n: Int
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)").dsFont(13, .semibold).foregroundStyle(DS.t1)
                .frame(width: 24, height: 24)
                .background(DS.fill, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).dsFont(16, .medium, relativeTo: .body).foregroundStyle(DS.t1)
                Text(text).dsFont(13.5, relativeTo: .footnote).foregroundStyle(DS.t2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
        .dsRowInset(48)
    }
}

/// Footnote under a group, outside a `DSGroup`.
struct TuFootnote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).dsFont(12.5, relativeTo: .caption1).foregroundStyle(DS.t3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, DS.titleInset - DS.gutter)
    }
}

/// A row with a checkmark when selected (single-choice lists: retention, double-tap action).
struct TuChoiceRow: View {
    var icon: String?
    let label: String
    var subtitle: String?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            DSRow(icon: icon, label: label, subtitle: subtitle) {
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(DS.t1)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .dsRowInset(icon == nil ? 14 : 48)
    }
}
