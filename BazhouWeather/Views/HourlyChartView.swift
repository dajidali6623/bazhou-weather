import Charts
import SwiftUI

private struct PrecipitationPoint: Identifiable {
    var id: Date { date }
    var date: Date
    var probability: Double
}

/// 逐小时温度曲线：可切换「三模型叠加 / 单线」，下方附降水概率柱状图。
struct HourlyChartView: View {
    var bundle: WeatherBundle
    @ObservedObject var viewModel: WeatherViewModel
    @State private var showAllModels = true

    var body: some View {
        Card(title: "未来 24 小时", systemImage: "chart.xyaxis.line") {
            Picker("显示方式", selection: $showAllModels) {
                Text("三模型叠加").tag(true)
                Text("单线").tag(false)
            }
            .pickerStyle(.segmented)

            let points = viewModel.hourlyPoints(for: bundle, showAllModels: showAllModels)
            if points.isEmpty {
                Text("暂无逐小时数据").foregroundStyle(.secondary)
            } else {
                Chart(points) { point in
                    LineMark(
                        x: .value("时间", point.date),
                        y: .value("温度", point.temperature)
                    )
                    .foregroundStyle(by: .value("数据源", point.series))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                }
                .chartForegroundStyleScale(
                    domain: legendDomain,
                    range: legendColors
                )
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

                // 图例
                HStack(spacing: 14) {
                    ForEach(Array(legendDomain.enumerated()), id: \.offset) { index, name in
                        HStack(spacing: 4) {
                            SourceDot(color: legendColors[index])
                            Text(name).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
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
                    .foregroundStyle(Color.blue.opacity(0.65))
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

    private var legendDomain: [String] {
        showAllModels ? WeatherModel.allCases.map(\.displayName) : ["综合基准"]
    }

    private var legendColors: [Color] {
        showAllModels ? WeatherModel.allCases.map(\.color) : [.blue]
    }
}
