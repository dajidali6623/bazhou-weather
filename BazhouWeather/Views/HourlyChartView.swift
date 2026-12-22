import Charts
import SwiftUI

private struct PrecipitationPoint: Identifiable {
    var id: Date { date }
    var date: Date
    var probability: Double
}

/// 逐小时温度曲线：只画最终采用的智能预报单线，下方附降水概率柱状图。
struct HourlyChartView: View {
    var bundle: WeatherBundle
    @ObservedObject var viewModel: WeatherViewModel

    var body: some View {
        Card(title: "未来 24 小时", systemImage: "chart.xyaxis.line") {
            let points = viewModel.hourlyPoints(for: bundle)
            if points.isEmpty {
                Text("暂无逐小时数据").foregroundStyle(.secondary)
            } else {
                // 每 3 小时一个多色天气图标，一眼看懂天气变化。
                HStack(spacing: 0) {
                    ForEach(Array(points.enumerated().filter { $0.offset % 3 == 0 }),
                            id: \.element.id) { _, point in
                        VStack(spacing: 2) {
                            WeatherIcon(code: point.weatherCode, isDay: point.isDay, size: 19)
                            Text(APIDate.hourLabel(point.date, timeZone: bundle.timeZone))
                                .font(.caption2)
                                .foregroundStyle(AppTheme.tertiaryInk)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                Chart(points) { point in
                    LineMark(
                        x: .value("时间", point.date),
                        y: .value("温度", point.temperature)
                    )
                    .foregroundStyle(AppTheme.accent)
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .hour, count: 3)) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.hour())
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
                .frame(height: 190)

            }

            let precipitation = viewModel.hourlyPrecipitation(for: bundle)
                .map { PrecipitationPoint(date: $0.date, probability: $0.probability) }
            if !precipitation.isEmpty {
                Text("逐小时降水概率")
                    .font(.subheadline.weight(.semibold))
                Chart(precipitation) { item in
                    BarMark(
                        x: .value("时间", item.date),
                        y: .value("降水概率", item.probability)
                    )
                    .foregroundStyle(LinearGradient(colors: [Color(red: 0.35, green: 0.75, blue: 0.74), Color(red: 0.20, green: 0.52, blue: 0.82)], startPoint: .bottom, endPoint: .top))
                    .cornerRadius(5)
                }
                .chartYScale(domain: 0...100)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .hour, count: 3)) { _ in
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
                .frame(height: 90)
            }
        }
    }

}
