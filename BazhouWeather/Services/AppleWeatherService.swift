import CoreLocation
import Foundation
import SwiftUI
import WeatherKit

/// Apple WeatherKit 数据源（无需填 Key，但需要开发者账号开通
/// WeatherKit capability 才能真正取数；未开通时这里返回「未启用」提示，不崩溃）。
struct AppleWeatherService {
    struct Result {
        var entry: ComparisonEntry
        var minuteRain: MinuteRainSummary?
        var attributionURL: URL?
    }

    func fetchToday(place: Place) async -> Result {
        var entry = ComparisonEntry(
            id: "apple-weatherkit",
            name: "Apple 天气",
            origin: "Apple WeatherKit",
            color: .indigo,
            high: nil, low: nil,
            precipitationProbability: nil,
            conditionText: nil,
            status: .available
        )

        let location = CLLocation(latitude: place.latitude, longitude: place.longitude)
        do {
            let weather = try await WeatherService.shared.weather(for: location)

            // 今日最高 / 最低温与降水概率（取 dailyForecast 第一天）
            if let today = weather.dailyForecast.forecast.first {
                entry.high = today.highTemperature.converted(to: .celsius).value
                entry.low = today.lowTemperature.converted(to: .celsius).value
                entry.precipitationProbability = today.precipitationChance * 100
                entry.conditionText = Self.conditionText(today.condition)
            } else {
                entry.high = weather.currentWeather.temperature.converted(to: .celsius).value
                entry.low = entry.high
                entry.conditionText = Self.conditionText(weather.currentWeather.condition)
            }

            // 下一小时分钟级降雨（部分地区 / 情况无数据时为 nil，界面隐藏卡片）
            var minuteRain: MinuteRainSummary?
            if let minute = weather.minuteForecast, !minute.forecast.isEmpty {
                minuteRain = MinuteRainSummary(
                    summary: minute.summary,
                    minutes: minute.forecast.map {
                        MinuteRainSummary.Minute(
                            date: $0.date,
                            precipitationChance: $0.precipitationChance,
                            intensity: $0.precipitationIntensity.value
                        )
                    }
                )
            }

            // Apple 要求展示数据归属（attribution），拿到法律页链接放页脚。
            let attribution = try? await WeatherService.shared.attribution
            return Result(entry: entry, minuteRain: minuteRain,
                          attributionURL: attribution?.legalPageURL)
        } catch {
            // 常见原因：App ID 未开通 WeatherKit、签名证书不带该 capability、网络问题。
            entry.status = .failed("未启用：需在开发者后台为 App ID 开通 WeatherKit（见 README）")
            return Result(entry: entry, minuteRain: nil, attributionURL: nil)
        }
    }

    /// WeatherCondition → 中文。
    static func conditionText(_ condition: WeatherCondition) -> String {
        switch condition {
        case .clear: return "晴"
        case .mostlyClear: return "大部晴朗"
        case .partlyCloudy: return "多云"
        case .mostlyCloudy: return "多云偏阴"
        case .cloudy: return "阴"
        case .foggy: return "雾"
        case .haze: return "霾"
        case .smoky: return "烟雾"
        case .blowingDust: return "扬尘"
        case .drizzle: return "毛毛雨"
        case .rain: return "雨"
        case .heavyRain: return "大雨"
        case .sunShowers: return "太阳雨"
        case .freezingDrizzle: return "冻毛毛雨"
        case .freezingRain: return "冻雨"
        case .sleet: return "雨夹雪"
        case .wintryMix: return "雨雪混合"
        case .snow: return "雪"
        case .heavySnow: return "大雪"
        case .flurries: return "小雪"
        case .sunFlurries: return "晴间小雪"
        case .blowingSnow: return "风吹雪"
        case .blizzard: return "暴风雪"
        case .hail: return "冰雹"
        case .thunderstorms: return "雷阵雨"
        case .isolatedThunderstorms: return "局地雷阵雨"
        case .scatteredThunderstorms: return "分散雷阵雨"
        case .strongStorms: return "强风暴"
        case .hurricane: return "飓风"
        case .tropicalStorm: return "热带风暴"
        case .windy: return "大风"
        case .breezy: return "微风"
        case .hot: return "炎热"
        case .frigid: return "严寒"
        @unknown default: return "—"
        }
    }
}

/// 分钟级降雨（与 WeatherKit 类型解耦，方便界面使用）。
struct MinuteRainSummary {
    struct Minute: Identifiable {
        var id: Date { date }
        var date: Date
        /// 降水概率 0~1
        var precipitationChance: Double
        /// 降水强度 mm/h
        var intensity: Double
    }
    var summary: String
    var minutes: [Minute]

    /// 未来一小时内是否预计有雨。
    var expectsRain: Bool {
        minutes.contains { $0.precipitationChance > 0.1 || $0.intensity > 0 }
    }
}
