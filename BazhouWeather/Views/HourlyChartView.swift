import Charts
import SwiftUI

private struct PrecipitationPoint: Identifiable {
    var id: Date { date }
    var date: Date
    var probability: Double
}

/// 24 小时预报：单线温度曲线 + 当前点标注，标题右侧区间摘要；
/// 下方保留逐小时降水概率圆角柱（有降水概率时才显示）。
struct HourlyChartView: View {
    var bundle: WeatherBundle
    @ObservedObject var viewModel: WeatherViewModel
    /// 手指滑动选中的小时下标；nil 时只标注当前点，松手后保留选中。
    @State private var selectedIndex: Int?

    var body: some View {
        let points = viewModel.hourlyPoints(for: bundle)
        Card(title: "24 小时预报", systemImage: "clock",
             trailing: summaryText(points)) {
            if points.isEmpty {
                Text("暂无逐小时数据").foregroundStyle(.secondary)
            } else {
                temperatureChart(points)
            }

            let precipitation = viewModel.hourlyPrecipitation(for: bundle)
                .map { PrecipitationPoint(date: $0.date, probability: $0.probability) }
            if precipitation.contains(where: { $0.probability >= 10 }) {
                Text("逐小时降水概率")
                    .font(.subheadline.weight(.semibold))
                Chart(precipitation) { item in
                    BarMark(
                        x: .value("时间", item.date),
                        y: .value("降水概率", item.probability)
                    )
                    .foregroundStyle(LinearGradient(
                        colors: [Color(red: 0.35, green: 0.75, blue: 0.74),
                                 Color(red: 0.20, green: 0.52, blue: 0.82)],
                        startPoint: .bottom, endPoint: .top))
                    .cornerRadius(5)
                }
                .chartYScale(domain: 0...100)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                        AxisValueLabel(format: .dateTime.hour())
                    }
                }
                .chartYAxis {
                    AxisMarks(values: [0, 50, 100]) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let v = value.as(Double.self) {
                                Text("\(Int(v))%")
                            }
                        }
                    }
                }
                .frame(height: 84)
            }
        }
    }

    /// 标题右侧摘要，如「5°~11° · 无雨雪」「3°~9° · 有雨」。
    private func summaryText(_ points: [HourlyPoint]) -> String? {
        guard let low = points.map(\.temperature).min(),
              let high = points.map(\.temperature).max() else { return nil }
        let rainCodes: Set<Int> = [51, 53, 55, 56, 57, 61, 63, 65, 66, 67,
                                   80, 81, 82, 95, 96, 99]
        let snowCodes: Set<Int> = [71, 73, 75, 77, 85, 86]
        let codes = points.compactMap(\.weatherCode)
        let maxProbability = viewModel.hourlyPrecipitation(for: bundle)
            .map(\.probability).max() ?? 0
        let suffix: String
        if codes.contains(where: snowCodes.contains) {
            suffix = "有雪"
        } else if codes.contains(where: rainCodes.contains) || maxProbability >= 30 {
            suffix = "有雨"
        } else {
            suffix = "无雨雪"
        }
        return "\(Format.temp(low))~\(Format.temp(high)) · \(suffix)"
    }

    private func temperatureChart(_ points: [HourlyPoint]) -> some View {
        let temps = points.map(\.temperature)
        let low = (temps.min() ?? 0) - 2
        let high = (temps.max() ?? 10) + 2
        return Chart {
            ForEach(points) { point in
                AreaMark(
                    x: .value("时间", point.date),
                    yStart: .value("底", low),
                    yEnd: .value("温度", point.temperature)
                )
                .foregroundStyle(LinearGradient(
                    colors: [AppTheme.accent.opacity(0.22),
                             AppTheme.accent.opacity(0.02)],
                    startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.catmullRom)
                LineMark(
                    x: .value("时间", point.date),
                    y: .value("温度", point.temperature)
                )
                .foregroundStyle(AppTheme.accent)
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
            // 当前点：实心圆点；未滑动选中时带「13时 7°」标注。
            if let now = points.first {
                PointMark(
                    x: .value("时间", now.date),
                    y: .value("温度", now.temperature)
                )
                .symbolSize(90)
                .foregroundStyle(AppTheme.accent)
                .annotation(position: .top, alignment: .leading, spacing: 4) {
                    if selectedIndex == nil {
                        Text("\(APIDate.hourLabel(now.date, timeZone: bundle.timeZone)) \(Format.temp(now.temperature))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.ink)
                    }
                }
            }
            // 滑动选中：竖线 + 圆点 + 气泡（时刻/温度/天气/降水概率）。
            if let selectedIndex, points.indices.contains(selectedIndex) {
                let point = points[selectedIndex]
                RuleMark(x: .value("时间", point.date))
                    .foregroundStyle(AppTheme.accent.opacity(0.45))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                PointMark(
                    x: .value("时间", point.date),
                    y: .value("温度", point.temperature)
                )
                .symbolSize(140)
                .foregroundStyle(AppTheme.accent)
                .annotation(position: .top,
                            alignment: bubbleAlignment(index: selectedIndex,
                                                       count: points.count),
                            spacing: 6) {
                    selectionBubble(point)
                }
            }
        }
        // 手指横向滑动选小时；同时手势不抢纵向滚动（竖滑仍滚页面）。
        // 曲线上方每 3 小时一个彩色天气图标 + 时刻，用图表坐标定位与时间轴对齐。
        .chartOverlay { proxy in
            GeometryReader { geometry in
                ZStack {
                    Rectangle()
                        .fill(Color.clear)
                        .contentShape(Rectangle())
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 8)
                                .onChanged { value in
                                    // 横向位移占优才算选小时，避免与纵向滚动打架。
                                    guard abs(value.translation.width)
                                            > abs(value.translation.height) else { return }
                                    updateSelection(at: value.location, proxy: proxy,
                                                    geometry: geometry, points: points)
                                }
                        )
                        .onTapGesture { location in
                            updateSelection(at: location, proxy: proxy,
                                            geometry: geometry, points: points)
                        }
                    if let plotFrame = proxy.plotFrame {
                        let frame = geometry[plotFrame]
                        ForEach(Array(stride(from: 0, to: points.count, by: 3)),
                                id: \.self) { index in
                            let point = points[index]
                            if let x = proxy.position(forX: point.date) {
                                VStack(spacing: 1) {
                                    WeatherIcon(code: point.weatherCode,
                                                isDay: point.isDay, size: 20)
                                    Text(APIDate.hourLabel(point.date,
                                                           timeZone: bundle.timeZone))
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(AppTheme.secondaryInk)
                                        .monospacedDigit()
                                }
                                .frame(width: 40)
                                .position(x: min(max(frame.minX + x, 20),
                                                 geometry.size.width - 20),
                                          y: frame.minY - 24)
                                .allowsHitTesting(false)
                            }
                        }
                    }
                }
            }
        }
        .chartPlotStyle { plot in
            plot.padding(.top, 46)
        }
        .sensoryFeedback(.selection, trigger: selectedIndex)
        .chartYScale(domain: low...high)
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 6)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(axisLabel(date, first: points.first?.date))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let temp = value.as(Double.self) {
                        Text("\(Int(temp.rounded()))°")
                    }
                }
            }
        }
        .frame(height: 216)
    }

    /// 把手指位置换算成最近的小时点并选中。
    private func updateSelection(at location: CGPoint, proxy: ChartProxy,
                                 geometry: GeometryProxy, points: [HourlyPoint]) {
        guard let plotFrame = proxy.plotFrame else { return }
        let origin = geometry[plotFrame].origin
        let x = location.x - origin.x
        guard let date = proxy.value(atX: x, as: Date.self) else { return }
        let nearest = points.indices.min {
            abs(points[$0].date.timeIntervalSince(date))
                < abs(points[$1].date.timeIntervalSince(date))
        }
        if let nearest, nearest != selectedIndex {
            selectedIndex = nearest
        }
    }

    /// 气泡对齐：靠左时向右展开、靠右时向左展开，避免出卡片。
    private func bubbleAlignment(index: Int, count: Int) -> Alignment {
        if index < count / 4 { return .leading }
        if index > count * 3 / 4 { return .trailing }
        return .center
    }

    private func selectionBubble(_ point: HourlyPoint) -> some View {
        VStack(spacing: 1) {
            Text("\(APIDate.hourLabel(point.date, timeZone: bundle.timeZone)) \(Format.temp(point.temperature))")
                .font(.caption.weight(.bold))
                .foregroundStyle(AppTheme.ink)
            Text(bubbleDetail(point))
                .font(.caption2.weight(.medium))
                .foregroundStyle(AppTheme.secondaryInk)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.92),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: Color.black.opacity(0.12), radius: 4, y: 2)
        .fixedSize()
    }

    private func bubbleDetail(_ point: HourlyPoint) -> String {
        var parts = [WeatherCodeInfo.text(point.weatherCode)]
        if let probability = point.precipitationProbability {
            parts.append("降水 \(Format.percent(probability))")
        }
        return parts.joined(separator: " · ")
    }

    private func axisLabel(_ date: Date, first: Date?) -> String {
        if let first, abs(date.timeIntervalSince(first)) < 1800 { return "现在" }
        return APIDate.hourLabel(date, timeZone: bundle.timeZone)
    }
}
