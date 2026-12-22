import Charts
import SwiftUI

/// 下一小时分钟级降雨（Apple WeatherKit）。无数据时调用方不展示本卡片。
struct MinuteRainView: View {
    var summary: MinuteRainSummary
    var timeZone: TimeZone

    var body: some View {
        Card(title: "下一小时降雨", systemImage: "cloud.rain.fill") {
            Text(summary.expectsRain ? summary.summary : "未来一小时预计无降雨。")
                .font(.subheadline)

            Chart(summary.minutes) { minute in
                BarMark(
                    x: .value("时间", minute.date),
                    y: .value("降水概率", minute.precipitationChance * 100)
                )
                .foregroundStyle(Color.blue.opacity(0.7))
                .cornerRadius(1)
            }
            .chartYScale(domain: 0...100)
            .chartXAxis {
                AxisMarks(values: .stride(by: .minute, count: 15)) { _ in
                    AxisValueLabel(format: .dateTime.hour().minute())
                }
            }
            .chartYAxis {
                AxisMarks(values: [0, 50, 100]) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let v = value.as(Double.self) { Text("\(Int(v))%") }
                    }
                }
            }
            .frame(height: 90)

            Text("分钟级降雨由 Apple WeatherKit 提供，部分地区可能无数据。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
