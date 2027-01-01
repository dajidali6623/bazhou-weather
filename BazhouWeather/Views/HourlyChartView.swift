import SwiftUI

/// 24 小时预报卡（晚霞式）：标题「◷ 24 小时预报」+ 右「详情 >」，
/// 横滚逐小时列（现在列浅灰底框 / 时刻 / 彩色图标 / 降水标注 / 温度）。
/// 降水标注逻辑与原来一致：有量标 mm，无量但概率高标 %，不冒充。
/// 点任意小时进该小时详情；点卡身任意处或「详情」进逐小时详情页
/// （已有逐小时点数有多少显示多少，最多 72 小时，不造假）。
struct HourlyChartView: View {
    var bundle: WeatherBundle
    @ObservedObject var viewModel: WeatherViewModel
    @Environment(\.isNightAppearance) private var isNight
    @State private var showDetail = false
    @State private var selectedHour: HourSelection?

    struct HourSelection: Identifiable {
        var index: Int
        var id: Int { index }
    }

    var body: some View {
        let points = viewModel.hourlyPoints(for: bundle)
        let precipitation = viewModel.hourlyPrecipitation(for: bundle)
        Card(title: "24 小时预报", systemImage: "clock",
             trailing: "详情", trailingAction: { showDetail = true }) {
            if points.isEmpty {
                Text("暂无逐小时数据").foregroundStyle(AppTheme.secondaryInk)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 2) {
                        ForEach(Array(points.prefix(24).enumerated()),
                                id: \.element.id) { index, point in
                            hourColumn(point, index: index,
                                       amount: precipitation.first {
                                           $0.date == point.date
                                       }?.amount,
                                       probability: point.precipitationProbability)
                            // 高优先级手势：点小时进小时详情，
                            // 不触发整卡的详情页手势。
                            .highPriorityGesture(TapGesture().onEnded {
                                selectedHour = HourSelection(index: index)
                            })
                            .accessibilityAddTraits(.isButton)
                            .accessibilityLabel("\(index == 0 ? "现在" : APIDate.hourLabel(point.date, timeZone: bundle.timeZone)) \(WeatherCodeInfo.text(point.weatherCode)) \(Format.temp(point.temperature))，查看详情")
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onTapGesture { showDetail = true }
        .sheet(isPresented: $showDetail) {
            detailSheet(points: points, precipitation: precipitation)
        }
        .sheet(item: $selectedHour) { selection in
            hourDetailSheet(points: points, index: selection.index,
                            precipitation: precipitation)
        }
    }

    private func hourColumn(_ point: HourlyPoint, index: Int,
                            amount: Double?, probability: Double?) -> some View {
        VStack(spacing: 7) {
            Text(index == 0 ? "现在"
                 : APIDate.hourLabel(point.date, timeZone: bundle.timeZone))
                .font(.system(size: 15, weight: index == 0 ? .semibold : .regular))
                .foregroundStyle(index == 0 ? AppTheme.ink : AppTheme.secondaryInk)
                .lineLimit(1)
            WeatherIcon(code: point.weatherCode, isDay: point.isDay, size: 24,
                        onLightBackground: !isNight)
                .frame(height: 28)
                .background(point.weatherCode == 49
                            ? AppTheme.secondaryInk.opacity(0.35)
                            : Color.clear, in: Circle())
            // 降水行始终占位对齐；有量标 mm，无量高概率标 %（原逻辑不变）。
            Text(precipitationLabel(amount: amount, probability: probability))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.accent)
                .lineLimit(1)
                .frame(height: 15)
            Text(Format.temp(point.temperature))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AppTheme.ink)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(width: 56)
        .padding(.vertical, 10)
        .background {
            if index == 0 {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(AppTheme.mutedFill)
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(AppTheme.hairline, lineWidth: 0.7)
                    }
            }
        }
        .contentShape(Rectangle())
    }

    private func precipitationLabel(amount: Double?, probability: Double?) -> String {
        if let amount, amount > 0 { return Format.mm(amount) }
        if let probability, probability >= 30 { return Format.percent(probability) }
        return " "
    }

    /// 卡顶描述句（详情页说明用）：彩云一句话预报优先，
    /// 否则按未来 24 小时状况变化生成（原逻辑不变）。
    private func description(_ points: [HourlyPoint]) -> String {
        if let keypoint = bundle.forecastKeypoint?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !keypoint.isEmpty {
            return keypoint
        }
        let points = Array(points.prefix(25))
        guard let first = points.first else { return "" }
        let current = WeatherCodeInfo.text(first.weatherCode)
        for index in points.indices.dropFirst() {
            let category = WeatherCodeInfo.text(points[index].weatherCode)
            guard category != current, category != "—" else { continue }
            let next = index + 1 < points.count
                ? WeatherCodeInfo.text(points[index + 1].weatherCode) : category
            guard next == category else { continue }
            let hour = APIDate.hourLabel(points[index].date, timeZone: bundle.timeZone)
            return "\(hour)后转\(category)，其余时间以\(current)为主。"
        }
        return "未来 24 小时以\(current)为主。"
    }

    // MARK: 逐小时详情页（点卡身/详情进入，点数有多少显示多少）

    private func detailSheet(points: [HourlyPoint],
                             precipitation: [(date: Date, probability: Double, amount: Double)])
        -> some View {
        let temps = points.map(\.temperature)
        let low = temps.min() ?? 0
        let high = temps.max() ?? 1
        let span = max(high - low, 1)
        return MetricDetailSheet(
            title: "\(points.count) 小时预报",
            systemImage: "clock",
            bigValue: Format.temp(points.first?.temperature),
            subtitle: points.isEmpty ? "暂无逐小时数据"
                : "\(WeatherCodeInfo.text(points.first?.weatherCode)) · 未来 \(points.count) 小时 \(Format.temp(low))~\(Format.temp(high))",
            explanation: points.isEmpty ? nil : description(points),
            barsTitle: "逐小时温度",
            bars: points.prefix(48).enumerated().map { index, point in
                DetailBarData(
                    id: "bar-\(index)",
                    label: index == 0 ? "现在"
                        : APIDate.hourNumber(point.date, timeZone: bundle.timeZone),
                    valueText: Format.temp(point.temperature),
                    fraction: (point.temperature - low) / span,
                    color: DailyForecastView.tempColor(point.temperature))
            },
            rowsTitle: "逐小时详情",
            rows: points.enumerated().map { index, point in
                let precip = precipitation.first { $0.date == point.date }
                var sub = WeatherCodeInfo.text(point.weatherCode)
                let label = precipitationLabel(amount: precip?.amount,
                                               probability: point.precipitationProbability)
                if label != " " { sub += " · 降水 \(label)" }
                return DetailRowData(
                    id: "hour-\(index)",
                    label: bundle.hourRowLabel(point.date, isFirst: index == 0),
                    value: Format.temp(point.temperature),
                    sub: sub,
                    weatherCode: point.weatherCode,
                    isDay: point.isDay)
            },
            footerNote: "数据来源：\(bundle.dataSourceName)")
            .environment(\.isNightAppearance, isNight)
    }

    // MARK: 单小时详情（点任意小时列进入）

    private func hourDetailSheet(points: [HourlyPoint], index: Int,
                                 precipitation: [(date: Date, probability: Double, amount: Double)])
        -> some View {
        let point = points[safe: index]
        var rows: [DetailRowData] = []
        if let point, let hourly = bundle.main.hourly,
           let hourIndex = hourly.time.firstIndex(where: {
               APIDate.parse($0, timeZone: bundle.timeZone) == point.date
           }) {
            func add(_ id: String, _ label: String, _ value: String?,
                     icon: String) {
                guard let value else { return }
                rows.append(DetailRowData(id: id, label: label, value: value,
                                          systemImage: icon))
            }
            let apparent = hourly.apparentTemperature?[safe: hourIndex] ?? nil
            add("feels", "体感温度", apparent.map { Format.temp($0) },
                icon: "thermometer.medium")
            let amount = hourly.precipitation?[safe: hourIndex] ?? nil
            add("precip", "降水量", amount.map { Format.mm($0) },
                icon: "cloud.rain.fill")
            let probability = hourly.precipitationProbability?[safe: hourIndex] ?? nil
            add("prob", "降水概率", probability.map { Format.percent($0) },
                icon: "drop.fill")
            let wind = hourly.windSpeed?[safe: hourIndex] ?? nil
            let direction = hourly.windDirection?[safe: hourIndex] ?? nil
            add("wind", "风", wind.map {
                "\(Int($0.rounded())) km/h · \(Format.windDirection(direction))"
            }, icon: "wind")
            let humidity = hourly.humidity?[safe: hourIndex] ?? nil
            add("humidity", "湿度", humidity.map { Format.percent($0) },
                icon: "humidity.fill")
            let cloud = hourly.cloudCover?[safe: hourIndex] ?? nil
            add("cloud", "云量", cloud.map { Format.percent($0) },
                icon: "cloud.fill")
            let uv = hourly.uvIndex?[safe: hourIndex] ?? nil
            add("uv", "紫外线指数", uv.map { "\(Int($0.rounded())) · \(Format.uvLevel($0))" },
                icon: "sun.max.fill")
            let visibility = hourly.visibility?[safe: hourIndex] ?? nil
            add("vis", "能见度", visibility.map {
                String(format: "%.1f km", $0 / 1000)
            }, icon: "eye.fill")
            let pressure = hourly.surfacePressure?[safe: hourIndex] ?? nil
            add("pressure", "气压", pressure.map { "\(Int($0.rounded())) hPa" },
                icon: "gauge.medium")
        }
        return MetricDetailSheet(
            title: point.map {
                bundle.hourRowLabel($0.date, isFirst: index == 0)
            } ?? "小时详情",
            systemImage: "clock",
            bigValue: Format.temp(point?.temperature),
            subtitle: point.map { WeatherCodeInfo.text($0.weatherCode) },
            explanation: nil,
            rowsTitle: "该小时详情",
            rows: rows,
            footerNote: "数据来源：\(bundle.dataSourceName)")
            .environment(\.isNightAppearance, isNight)
    }
}
