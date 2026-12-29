import SwiftUI

/// 小时预报卡（苹果天气式）：顶部一句预报描述，下方横向滚动逐小时列
/// （时刻 / 多色图标 / 降水量或概率 / 温度）。降水只标 mm 量，
/// 无量但概率高时标概率；不叫「降水概率」冒充量。
struct HourlyChartView: View {
    var bundle: WeatherBundle
    @ObservedObject var viewModel: WeatherViewModel

    var body: some View {
        let points = viewModel.hourlyPoints(for: bundle)
        let precipitation = viewModel.hourlyPrecipitation(for: bundle)
        Card {
            if points.isEmpty {
                Text("暂无逐小时数据").foregroundStyle(AppTheme.secondaryInk)
            } else {
                Text(description(points))
                    .font(.system(size: 15))
                    .foregroundStyle(AppTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Divider().opacity(0.45)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(Array(points.enumerated()), id: \.element.id) { index, point in
                            hourColumn(point, index: index,
                                       amount: precipitation.first {
                                           $0.date == point.date
                                       }?.amount,
                                       probability: point.precipitationProbability)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private func hourColumn(_ point: HourlyPoint, index: Int,
                            amount: Double?, probability: Double?) -> some View {
        VStack(spacing: 7) {
            Text(index == 0 ? "现在"
                 : APIDate.hourLabel(point.date, timeZone: bundle.timeZone))
                .font(.system(size: 15, weight: index == 0 ? .semibold : .regular))
                .foregroundStyle(AppTheme.ink)
                .lineLimit(1)
            WeatherIcon(code: point.weatherCode, isDay: point.isDay, size: 22)
                .frame(height: 26)
            // 降水行始终占位，列与列对齐；有量标 mm，无量高概率标 %。
            Text(precipitationLabel(amount: amount, probability: probability))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(red: 0.55, green: 0.85, blue: 1.0))
                .lineLimit(1)
                .frame(height: 15)
            Text(Format.temp(point.temperature))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AppTheme.ink)
                .monospacedDigit()
        }
        .frame(width: 58)
    }

    private func precipitationLabel(amount: Double?, probability: Double?) -> String {
        if let amount, amount > 0 { return Format.mm(amount) }
        if let probability, probability >= 30 { return Format.percent(probability) }
        return " "
    }

    /// 卡顶描述句：彩云一句话预报优先，否则按未来 24 小时状况变化生成。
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
}
