import Charts
import SwiftUI

/// 未来 12 小时降雨提示（Open-Meteo 逐小时降水概率）。
/// 无明显降雨时调用方不展示本卡片。
struct MinuteRainView: View {
    var outlook: RainOutlook
    var timeZone: TimeZone

    var body: some View {
        Card(title: "降雨提示", systemImage: "cloud.rain.fill") {
            Text(outlook.summary)
                .font(.subheadline)

            Chart(outlook.hours) { hour in
                BarMark(
                    x: .value("时间", hour.date, unit: .hour),
                    y: .value("降水概率", hour.probability)
                )
                .foregroundStyle(Color.blue.opacity(0.7))
                .cornerRadius(2)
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
                        if let v = value.as(Double.self) { Text("\(Int(v))%") }
                    }
                }
            }
            .frame(height: 90)
        }
    }
}
