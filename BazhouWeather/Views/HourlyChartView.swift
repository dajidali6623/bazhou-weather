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
            // 当前点：实心圆点 + 「13时 7°」标注。
            if let now = points.first {
                PointMark(
                    x: .value("时间", now.date),
                    y: .value("温度", now.temperature)
                )
                .symbolSize(90)
                .foregroundStyle(AppTheme.accent)
                .annotation(position: .top, alignment: .leading, spacing: 4) {
                    Text("\(APIDate.hourLabel(now.date, timeZone: bundle.timeZone)) \(Format.temp(now.temperature))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.ink)
                }
            }
        }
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
        .frame(height: 170)
    }

    private func axisLabel(_ date: Date, first: Date?) -> String {
        if let first, abs(date.timeIntervalSince(first)) < 1800 { return "现在" }
        return APIDate.hourLabel(date, timeZone: bundle.timeZone)
    }
}
