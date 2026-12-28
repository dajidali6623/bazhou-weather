import SwiftUI

/// 「智能预报」卡：内部请求多个数据源并按共识接近度合成，
/// 界面只呈现最终采用的预报，不逐个列数据源、不做对比表格。
struct SmartForecastView: View {
    var bundle: WeatherBundle

    var body: some View {
        Card(title: "智能预报", systemImage: "sparkles", tint: .purple) {
            let daily = bundle.main.daily
            let low = daily?.temperatureMin?[safe: 0] ?? nil
            let high = daily?.temperatureMax?[safe: 0] ?? nil
            let rain = daily?.precipitationProbabilityMax?[safe: 0] ?? nil

            HStack(alignment: .center, spacing: 10) {
                WeatherIcon(code: daily?.weatherCode?[safe: 0] ?? nil, size: 30)
                // 温度区间必须一行显示：负温组合（如 -16°~-8°）自动缩字号不折行。
                Text("\(Format.temp(low))~\(Format.temp(high))")
                    .font(.system(size: 34, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .layoutPriority(1)
                VStack(alignment: .leading, spacing: 2) {
                    Text("今日温度区间")
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryInk)
                    Text(rainText(rain))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppTheme.accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
            }

            Text(confidenceSentence)
                .font(.subheadline)
                .foregroundStyle(AppTheme.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)

            Text("数据源：\(bundle.dataSourceName)。填了彩云 Token 时以彩云为准，没填或失败时回退 Open-Meteo 多模型。")
                .font(.caption)
                .foregroundStyle(AppTheme.tertiaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 降水文案必须与当前/未来实际状况一致：正在下毛毛雨时，
    /// 不能因为全天概率低就写「基本不下雨」。
    private func rainText(_ probability: Double?) -> String {
        let current = bundle.main.current
        if WeatherSceneResolver.isPrecipitation(current?.weatherCode)
            || (current?.precipitation ?? 0) > 0 {
            let condition = WeatherCodeInfo.text(current?.weatherCode)
            return condition == "—" ? "当前有降水" : "当前\(condition)"
        }
        if let kind = upcomingPrecipitationKind {
            guard let probability else { return "预计有\(kind)" }
            return "预计有\(kind) · \(Format.percent(probability))"
        }
        guard let probability else { return "降水概率 —" }
        if probability < 20 { return "基本不下雨 · \(Format.percent(probability))" }
        return "降水概率 \(Format.percent(probability))"
    }

    /// 未来 24 小时内首个降水（降水代码或降水量 >0，哪怕微量）的类型：
    /// 「雨」或「雪」；无降水为 nil。
    private var upcomingPrecipitationKind: String? {
        guard let hourly = bundle.main.hourly,
              let currentTime = bundle.main.current?.time else { return nil }
        let start = hourly.time.firstIndex { $0 >= String(currentTime.prefix(13)) } ?? 0
        for index in start..<min(start + 24, hourly.time.count) {
            let code = hourly.weatherCode?[safe: index] ?? nil
            let amount = hourly.precipitation?[safe: index] ?? nil
            if WeatherSceneResolver.isPrecipitation(code) || (amount ?? 0) > 0 {
                return WeatherSceneResolver.snowCodes.contains(code ?? -1) ? "雪" : "雨"
            }
        }
        return nil
    }

    /// 只用一句人话表达本次预报的一致程度，不展示各数据源明细。
    /// 分歧小说明多家意见接近；分歧大则提醒留余地。
    private var confidenceSentence: String {
        guard let spread = bundle.consensus.spread else {
            return "已为你选好当前最合适的预报结果。"
        }
        if spread < 2 {
            return "各家预报意见接近，今天这份预报比较可信。"
        }
        if spread <= 4 {
            return "各家预报略有分歧，已取共识结果，穿衣可留一点余地。"
        }
        return "今天预报分歧较大，已取共识结果，出行请多留意临近更新。"
    }
}
