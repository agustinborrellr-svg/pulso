import SwiftUI
import Charts

/// One point a finger can land on: where it sits on the x axis, its value, and how to read both.
struct ScrubPoint<X: Plottable> {
    let x: X
    let value: Double
    /// «12 dic», «14:05», «Semana del 2 dic»…
    let label: String
}

/// Drag a finger sideways over any chart to read it: a thin line follows the finger, a dot marks the nearest point
/// and a small label above the plot gives its value and when. Drawn in an overlay from the points the chart already
/// has, so a chart gets it without changing its marks. Vertical drags are left to the scroll view, as in
/// `ChartScrub`; releasing hides the readout.
struct ChartPointScrub<X: Plottable>: ViewModifier {
    let points: [ScrubPoint<X>]
    var color: Color = DS.t1
    var format: (Double) -> String = { DSFmt.thousands($0) }
    /// Draw the dot at the value (lines, areas); false for bars, where the line alone reads better.
    var dot = true
    @State private var index: Int?
    @State private var horizontal: Bool?

    func body(content: Content) -> some View {
        content
            .chartOverlay { proxy in
                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .simultaneousGesture(
                                DragGesture(minimumDistance: 8)
                                    .onChanged { g in
                                        if horizontal == nil { horizontal = abs(g.translation.width) > abs(g.translation.height) }
                                        guard horizontal == true, let frame = proxy.plotFrame else { return }
                                        let i = nearest(to: g.location.x - geo[frame].origin.x, proxy: proxy)
                                        if i != index { index = i }
                                    }
                                    .onEnded { _ in
                                        horizontal = nil
                                        withAnimation(.easeOut(duration: 0.25)) { index = nil }
                                    }
                            )
                        if let i = index, points.indices.contains(i), let frame = proxy.plotFrame,
                           let px = proxy.position(forX: points[i].x) {
                            let plot = geo[frame]
                            let x = plot.origin.x + px
                            Rectangle().fill(DS.t2.opacity(0.6))
                                .frame(width: 1, height: plot.height)
                                .position(x: x, y: plot.midY)
                                .allowsHitTesting(false)
                            if dot, let py = proxy.position(forY: points[i].value) {
                                Circle().fill(DS.bg).frame(width: 11, height: 11)
                                    .overlay(Circle().stroke(color, lineWidth: 2.5))
                                    .position(x: x, y: plot.origin.y + py)
                                    .allowsHitTesting(false)
                            }
                            readout(points[i])
                                .fixedSize()
                                .background(GeometryReader { l in
                                    Color.clear.preference(key: ReadoutWidth.self, value: l.size.width)
                                })
                                .modifier(ClampedX(x: x, minX: 0, maxX: geo.size.width, y: 12))
                                .allowsHitTesting(false)
                        }
                    }
                }
            }
            .sensoryFeedback(.selection, trigger: index)
    }

    private func readout(_ p: ScrubPoint<X>) -> some View {
        HStack(spacing: 6) {
            Text(format(p.value)).dsFont(13, .semibold, relativeTo: .caption1).foregroundStyle(DS.t1)
            Text(p.label).dsFont(12, relativeTo: .caption2).foregroundStyle(DS.t2)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(DS.sheet, in: Capsule())
        .overlay(Capsule().stroke(DS.sep))
    }

    /// The point whose x sits closest to the finger (works for dates, numbers and categories alike).
    private func nearest(to x: CGFloat, proxy: ChartProxy) -> Int? {
        var best: (i: Int, d: CGFloat)?
        for (i, p) in points.enumerated() {
            guard let px = proxy.position(forX: p.x) else { continue }
            let d = abs(px - x)
            if best == nil || d < best!.d { best = (i, d) }
        }
        return best?.i
    }
}

private struct ReadoutWidth: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Centres the readout on the finger but keeps it inside the chart's width.
private struct ClampedX: ViewModifier {
    let x: CGFloat, minX: CGFloat, maxX: CGFloat, y: CGFloat
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        let half = width / 2
        let cx = min(max(x, minX + half), maxX - half)
        content
            .onPreferenceChange(ReadoutWidth.self) { width = $0 }
            .position(x: cx, y: y)
    }
}

extension View {
    /// Lets a finger read the chart point by point (see `ChartPointScrub`).
    func scrubbable<X: Plottable>(_ points: [ScrubPoint<X>], color: Color = DS.t1, dot: Bool = true,
                                  format: @escaping (Double) -> String = { DSFmt.thousands($0) }) -> some View {
        modifier(ChartPointScrub(points: points, color: color, format: format, dot: dot))
    }
}

/// Labels for the readout.
enum ScrubLabel {
    private static func fmt(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.setLocalizedDateFormatFromTemplate(pattern)
        return f
    }
    private static let dayF = fmt("d MMM")
    private static let timeF = fmt("HH:mm")
    private static let weekF = fmt("d MMM")

    /// «12 dic»
    static func day(_ d: Date) -> String { dayF.string(from: d).replacingOccurrences(of: ".", with: "") }
    /// «14:05»
    static func time(_ d: Date) -> String { timeF.string(from: d) }
    /// «Semana del 2 dic» (the point sits on the week's Thursday; the week starts on Monday).
    static func week(_ d: Date) -> String {
        "Semana del " + weekF.string(from: d.addingTimeInterval(-3 * 86_400)).replacingOccurrences(of: ".", with: "")
    }
}
