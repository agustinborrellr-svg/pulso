import SwiftUI
import PulseStore

// MARK: - Surfaces

/// Screen background: the design system's flat graphite.
struct PulseBackground: View {
    var body: some View {
        DS.bg.ignoresSafeArea()
    }
}

/// Rounded slate card.
struct PCard<Content: View>: View {
    var padding: CGFloat = Metrics.cardPadding
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface()
    }
}

// MARK: - Type

/// "VARIABILIDAD DE LA FRECUENCIA CARDÍACA": the uppercase, tracked label used for every title.
/// Scales with Dynamic Type (capped) and never renders below `Metrics.minLabel` at the default size.
struct Caps: View {
    let text: String
    var size: CGFloat = 13
    var color: Color = .white
    var weight: Font.Weight = .bold

    init(_ text: String, size: CGFloat = 13, color: Color = .white, weight: Font.Weight = .bold) {
        self.text = text
        self.size = size
        self.color = color
        self.weight = weight
    }

    var body: some View {
        let base = max(size, Metrics.minLabel)
        Text(text.uppercased())
            .scaledFont(base, weight: weight, relativeTo: .footnote, maxScale: 1.5, tracking: base * 0.11)
            .foregroundStyle(color)
    }
}

/// Card header: caps title, optional subtitle, chevron when it navigates.
struct CardHeader: View {
    let title: String
    var subtitle: String?
    var chevron = false
    var info: (() -> Void)?

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Caps(title)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(Theme.secondary)
                }
            }
            Spacer(minLength: 8)
            if let info {
                Button(action: info) {
                    Image(systemName: "info.circle").foregroundStyle(Theme.secondary)
                        .frame(minWidth: 32, minHeight: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Más información sobre \(title.lowercased())")
            }
            if chevron {
                Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.secondary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// Big number with a small unit: "6:23", "45 %", "12,2".
struct BigValue: View {
    let value: String
    var unit: String = ""
    var size: CGFloat = 40
    var color: Color = .white

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value)
                .scaledFont(size, weight: .bold, relativeTo: .largeTitle, maxScale: 1.3)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(color)
            if !unit.isEmpty {
                Text(unit).scaledFont(max(size * 0.4, Metrics.minLabel), weight: .semibold, relativeTo: .body, maxScale: 1.3)
                    .foregroundStyle(color.opacity(0.85))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Comparison

enum Trend {
    case up, down, flat
}

/// Whether a value is above or below its usual, and whether that is good.
struct Delta {
    let trend: Trend
    let good: Bool?

    /// `higherIsBetter` nil = neutral metric (arrow without judgement).
    init(_ value: Double?, _ baseline: Double?, higherIsBetter: Bool?, tolerance: Double = 0.02) {
        guard let value, let baseline, baseline != 0 else {
            trend = .flat
            good = nil
            return
        }
        let rel = (value - baseline) / abs(baseline)
        if abs(rel) < tolerance {
            trend = .flat
            good = nil
        } else {
            trend = rel > 0 ? .up : .down
            good = higherIsBetter.map { $0 == (rel > 0) }
        }
    }

    var color: Color {
        guard let good else { return Theme.secondary }
        return good ? Theme.better : Theme.worse
    }

    /// Spoken form: "por encima de tu media, mejor".
    var spoken: String {
        let dir: String
        switch trend {
        case .up: dir = "por encima de tu media"
        case .down: dir = "por debajo de tu media"
        case .flat: dir = "en tu media"
        }
        guard let good else { return dir }
        return dir + (good ? ", mejor" : ", peor")
    }
}

/// ▲ / ▼ / • next to a value.
struct DeltaMark: View {
    let delta: Delta
    var size: CGFloat = 9

    var body: some View {
        Group {
            switch delta.trend {
            case .up: Image(systemName: "arrowtriangle.up.fill")
            case .down: Image(systemName: "arrowtriangle.down.fill")
            case .flat: Image(systemName: "circle.fill").scaleEffect(0.6)
            }
        }
        .scaledFont(size, relativeTo: .caption2, maxScale: 1.4)
        .foregroundStyle(delta.color)
        .accessibilityLabel(delta.spoken)
    }
}

/// "▲ 3,9 vs. la semana anterior" chip.
struct DeltaChip: View {
    let text: String
    let delta: Delta

    var body: some View {
        HStack(spacing: 5) {
            DeltaMark(delta: delta, size: 8).accessibilityHidden(true)
            Text(text).scaledFont(Metrics.minLabel, weight: .semibold, relativeTo: .caption2)
        }
        .foregroundStyle(delta.good == nil ? Theme.secondary : delta.color)
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background((delta.good == nil ? Color.white : delta.color).opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
        .accessibilityElement(children: .combine)
        .accessibilityValue(delta.spoken)
    }
}

// MARK: - Rows

/// Dashboard row: icon, caps title, value with the usual underneath and an arrow.
struct MetricRow: View {
    let icon: String
    let title: String
    let value: String
    var baseline: String?
    var delta: Delta?
    var chevron = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .scaledFont(16, relativeTo: .body, maxScale: 1.3)
                .foregroundStyle(Theme.secondary)
                .frame(width: 24)
                .accessibilityHidden(true)
            Caps(title, size: 12.5, weight: .semibold)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 1) {
                HStack(spacing: 5) {
                    Text(value).scaledFont(22, weight: .bold, relativeTo: .title2, maxScale: 1.4).monospacedDigit().foregroundStyle(.white)
                    if let delta { DeltaMark(delta: delta) }
                }
                if let baseline {
                    Text(baseline).scaledFont(Metrics.minLabel, weight: .medium, relativeTo: .caption2).monospacedDigit().foregroundStyle(Theme.secondary)
                        .padding(.trailing, delta == nil ? 0 : 14)
                }
            }
            if chevron {
                Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .cardSurface(radius: Metrics.rowRadius)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue([value, baseline.map { "habitual \($0)" }, delta.map(\.spoken)].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(chevron ? .isButton : [])
    }
}

/// Wide action row ("+ AGREGAR ACTIVIDAD").
struct ActionRow: View {
    let icon: String
    let title: String
    var detail: String?
    var destructive = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                Image(systemName: icon).scaledFont(18, relativeTo: .body, maxScale: 1.3).frame(width: 24).accessibilityHidden(true)
                Caps(title, size: 13, color: destructive ? Theme.red : .white, weight: .semibold)
                Spacer()
                Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.secondary)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(destructive ? Theme.red : .white)
            .padding(.horizontal, 18)
            .padding(.vertical, 18)
            .cardSurface(radius: Metrics.rowRadius)
            if let detail {
                Text(detail).font(.caption).foregroundStyle(Theme.secondary).padding(.horizontal, 14)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Behaviour / insight chip ("▲ 72%+ Calificación del sueño").
struct InsightChip: View {
    let text: String
    let color: Color
    var up: Bool?

    var body: some View {
        HStack(spacing: 5) {
            if let up {
                Image(systemName: up ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill").font(.system(size: 8))
                    .accessibilityLabel(up ? "sube" : "baja")
            }
            Text(text).scaledFont(13, weight: .semibold, relativeTo: .subheadline, maxScale: 1.4).lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 6))
    }
}

// MARK: - Buttons

/// White capsule, black caps label.
struct PrimaryCapsuleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        CapsuleBody(configuration: configuration, primary: true)
    }
}

/// Reads `isEnabled` (a ButtonStyle can't): a disabled capsule must look disabled, never like a dead button.
private struct CapsuleBody: View {
    let configuration: ButtonStyleConfiguration
    let primary: Bool
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        if primary {
            configuration.label
            .scaledFont(15, weight: .heavy, relativeTo: .body, maxScale: 1.4, tracking: 1.6)
            .textCase(.uppercase)
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .background(Color.white.opacity(configuration.isPressed ? 0.8 : 1), in: Capsule())
            .opacity(isEnabled ? 1 : 0.3)
        } else {
            configuration.label
            .scaledFont(15, weight: .heavy, relativeTo: .body, maxScale: 1.4, tracking: 1.6)
            .textCase(.uppercase)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 17)
            .background(Capsule().stroke(Color.white.opacity(configuration.isPressed ? 0.6 : 0.3), lineWidth: 1.5))
            .opacity(isEnabled ? 1 : 0.35)
        }
    }
}

/// Outlined capsule.
struct SecondaryCapsuleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        CapsuleBody(configuration: configuration, primary: false)
    }
}

// MARK: - Navigation chrome

/// Centered caps title with back and optional trailing control, like every detail screen.
struct ScreenHeader<Trailing: View>: View {
    let title: String
    var subtitle: String?
    var back: (() -> Void)?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        ZStack {
            VStack(spacing: 3) {
                Caps(title, size: 14)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Caps(subtitle, size: 10, color: Theme.secondary, weight: .semibold)
                }
            }
            .padding(.horizontal, 44)
            HStack {
                if let back {
                    Button(action: back) {
                        Image(systemName: "chevron.left").font(.system(size: 20, weight: .semibold))
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Atrás")
                }
                Spacer()
                trailing
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .frame(minHeight: 50)
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, back: (() -> Void)? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.back = back
        self.trailing = EmptyView()
    }
}

/// Detail screen scaffold of the older screens, now in the design system's look: DS nav bar (back chevron only when
/// there is somewhere to go back to), scrolling content on graphite.
struct DetailScreen<Content: View, Trailing: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            DSNavBar(title.prefix(1).uppercased() + title.dropFirst(), subtitle: subtitle) { trailing }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) { content }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
            .pulseScrollBottom()
            .scrollIndicators(.hidden)
        }
        .background(PulseBackground())
        .toolbar(.hidden, for: .navigationBar)
    }
}

extension DetailScreen where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = EmptyView()
        self.content = content()
    }
}

/// Section title in sentence case ("Tendencias semanales").
struct SectionHeading: View {
    let text: String
    var trailing: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).scaledFont(22, weight: .semibold, relativeTo: .title2, maxScale: 1.5).foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let trailing, let action {
                Button(action: action) {
                    HStack(spacing: 6) {
                        Caps(trailing, size: 11, color: Theme.secondary, weight: .semibold)
                        Image(systemName: "pencil").font(.caption).foregroundStyle(Theme.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 10)
    }
}

/// "¿Qué es la recuperación?" explanation card.
struct ExplainerCard: View {
    let title: String
    let text: String

    var body: some View {
        PCard {
            Text(title).scaledFont(20, weight: .semibold, relativeTo: .title3, maxScale: 1.5).foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Text(text).font(.subheadline).foregroundStyle(Color(white: 0.82)).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Dials

/// Score dial: track + arc, the hero of each pillar. Decorative for VoiceOver: the value text next to it carries the number.
struct Dial: View {
    let progress: Double
    let color: Color
    var lineWidth: CGFloat = 14

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.10), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.002, min(1, progress)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: color.opacity(0.45), radius: 8)
                .animation(.easeOut(duration: 0.7), value: progress)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Formatting

extension Fmt {
    /// Minutes as "6:23".
    static func hmm(_ minutes: Double?) -> String {
        guard let minutes, minutes.isFinite else { return "–" }
        let m = Int(minutes.rounded())
        return String(format: "%d:%02d", m / 60, m % 60)
    }

    /// Spanish decimal comma: "12,2".
    static func dec(_ v: Double?, _ digits: Int = 1) -> String {
        guard let v, v.isFinite else { return "–" }
        return String(format: "%.\(digits)f", v).replacingOccurrences(of: ".", with: ",")
    }

    /// Thousands with a dot: "9.067".
    static func thousands(_ v: Double?) -> String {
        guard let v, v.isFinite else { return "–" }
        let f = NumberFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        f.usesGroupingSeparator = true
        return f.string(from: NSNumber(value: v.rounded())) ?? String(Int(v))
    }

    /// "OCT. 26" / "OCT. 26 A HOY".
    static func shortDay(_ key: String) -> String {
        guard let d = DayKey.date(key) else { return key }
        let f = FormatterCache.date("MMM d", locale: "es_ES")
        return f.string(from: d).replacingOccurrences(of: " ", with: ". ").uppercased()
    }

    /// ("mar", "20") for chart axes.
    static func weekdayAndDay(_ key: String) -> (String, String) {
        guard let d = DayKey.date(key) else { return ("", key) }
        let f = FormatterCache.date("EEE", locale: "es_ES")
        let wd = f.string(from: d).replacingOccurrences(of: ".", with: "").lowercased()
        return (wd, FormatterCache.date("d", locale: "es_ES").string(from: d))
    }
}

// MARK: - Navigation and list styling

extension View {
    /// Centred caps title in the navigation bar (the back button still shows the screen's name).
    func pulseTitle(_ title: String) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { Caps(title, size: 14) }
            }
    }

    /// Lists and forms on the slate background.
    func pulseList() -> some View {
        scrollContentBackground(.hidden)
            .background(PulseBackground())
            .pulseScrollBottom()
    }
}

extension Fmt {
    /// The strap's Bluetooth name as shown in Pulso: "Pulse Band 4A0123" (the radio name keeps the maker's prefix).
    static func bandName(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespaces)
        guard let r = t.range(of: "whoop", options: [.caseInsensitive, .anchored]) else { return t }
        let rest = t[r.upperBound...].trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? "Pulse Band" : "Pulse Band \(rest)"
    }

    /// A string reported by the strap (firmware, hardware…) without the maker's name.
    static func unbranded(_ raw: String) -> String {
        raw.replacingOccurrences(of: "whoop", with: "Pulse", options: .caseInsensitive)
    }

    /// Name of the app a workout came from, as shown to the user: never the band maker's own app.
    static func sourceApp(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        return raw.range(of: "whoop", options: .caseInsensitive) != nil ? "tu pulsera anterior" : raw
    }
}
