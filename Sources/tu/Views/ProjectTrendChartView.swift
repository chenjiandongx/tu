import SwiftUI

// Single-line daily token card for the project drill-down: caption + shared
// TrendPlotView in the same card treatment as the Model tab chart. No legend
// by design — one line is self-evident and the hover tooltip already shows
// the date and total. Tokens-only, matching the Model tab trend chart.
struct ProjectTrendChartView: View {
    let daily: [String: Int]
    let bounds: (start: String, end: String)?

    var body: some View {
        // Same shaping locality rule as ModelTrendChartView: hover moves
        // can't re-run the shaping — the plot only invalidates its canvas.
        let axis = TrendAxis.axisDays(bounds: bounds, rowDates: Array(daily.keys))
        if let series = ProjectTrendBuilder.series(daily: daily, axis: axis) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Daily tokens")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TrendPlotView(
                    axis: axis,
                    series: [series],
                    labelPlan: TrendAxis.xLabelPlan(dates: axis)
                )
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary.opacity(0.5)))
        }
    }
}
