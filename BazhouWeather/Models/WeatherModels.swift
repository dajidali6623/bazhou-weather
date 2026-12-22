import Foundation
import SwiftUI

// MARK: - 气象模型定义

/// 参与多方对比的数据源。以后新增数据源只需在这里加一项并实现抓取。
enum WeatherModel: String, CaseIterable, Identifiable {
    case ecmwf = "ecmwf_ifs025"
    case gfs = "gfs_seamless"
    case icon = "icon_seamless"

    var id: String { rawValue }

    /// 展示名（机构 + 模型）。
    var displayName: String {
        switch self {
        case .ecmwf: return "ECMWF"
        case .gfs: return "GFS"
        case .icon: return "ICON"
        }
    }

    var origin: String {
        switch self {
        case .ecmwf: return "欧洲中期天气预报中心"
        case .gfs: return "美国 NOAA"
        case .icon: return "德国气象局 DWD"
        }
    }

    var color: Color {
        switch self {
        case .ecmwf: return .blue
        case .gfs: return .orange
        case .icon: return .green
        }
    }
}

// MARK: - Open-Meteo 响应结构

/// Open-Meteo Forecast API 响应（只声明用到的字段，其余忽略）。
struct ForecastResponse: Decodable {
    var timezone: String?
    var current: CurrentWeather?
    var hourly: HourlyWeather?
    var daily: DailyWeather?
}

struct CurrentWeather: Decodable {
    var time: String
    var temperature: Double?
    var humidity: Double?
    var apparentTemperature: Double?
    var isDay: Int?
    var precipitation: Double?
    var weatherCode: Int?
    var windSpeed: Double?
    var windDirection: Double?
    var windGusts: Double?
    var surfacePressure: Double?
    var pressureMSL: Double?

    enum CodingKeys: String, CodingKey {
        case time
        case temperature = "temperature_2m"
        case humidity = "relative_humidity_2m"
        case apparentTemperature = "apparent_temperature"
        case isDay = "is_day"
        case precipitation
        case weatherCode = "weather_code"
        case windSpeed = "wind_speed_10m"
        case windDirection = "wind_direction_10m"
        case windGusts = "wind_gusts_10m"
        case surfacePressure = "surface_pressure"
        case pressureMSL = "pressure_msl"
    }
}

struct HourlyWeather: Decodable {
    var time: [String]
    var temperature: [Double?]?
    var precipitationProbability: [Double?]?
    var precipitation: [Double?]?
    var weatherCode: [Int?]?
    var isDay: [Int?]?
    var uvIndex: [Double?]?
    var dewPoint: [Double?]?
    var visibility: [Double?]?
    var surfacePressure: [Double?]?
    var windSpeed: [Double?]?
    var windDirection: [Double?]?
    var windGusts: [Double?]?

    enum CodingKeys: String, CodingKey {
        case time
        case temperature = "temperature_2m"
        case precipitationProbability = "precipitation_probability"
        case precipitation
        case weatherCode = "weather_code"
        case isDay = "is_day"
        case uvIndex = "uv_index"
        case dewPoint = "dew_point_2m"
        case visibility
        case surfacePressure = "surface_pressure"
        case windSpeed = "wind_speed_10m"
        case windDirection = "wind_direction_10m"
        case windGusts = "wind_gusts_10m"
    }
}

struct DailyWeather: Decodable {
    var time: [String]
    var weatherCode: [Int?]?
    var temperatureMax: [Double?]?
    var temperatureMin: [Double?]?
    var sunrise: [String?]?
    var sunset: [String?]?
    var uvIndexMax: [Double?]?
    var precipitationProbabilityMax: [Double?]?
    var windSpeedMax: [Double?]?
    var windDirectionDominant: [Double?]?

    enum CodingKeys: String, CodingKey {
        case time
        case weatherCode = "weather_code"
        case temperatureMax = "temperature_2m_max"
        case temperatureMin = "temperature_2m_min"
        case sunrise
        case sunset
        case uvIndexMax = "uv_index_max"
        case precipitationProbabilityMax = "precipitation_probability_max"
        case windSpeedMax = "wind_speed_10m_max"
        case windDirectionDominant = "wind_direction_10m_dominant"
    }
}

// MARK: - 地理编码（城市搜索）

struct GeocodingResponse: Decodable {
    var results: [GeocodingResult]?
}

struct GeocodingResult: Decodable, Identifiable {
    var id: Int
    var name: String
    var latitude: Double
    var longitude: Double
    var country: String?
    var admin1: String?
    var admin2: String?
    var admin3: String?

    var place: Place {
        let parts = [admin1, admin2, admin3, country]
            .compactMap { $0 }
            .filter { !$0.isEmpty && $0 != name }
        // 去重并保持顺序
        var seen = Set<String>()
        let detail = parts.filter { seen.insert($0).inserted }.joined(separator: " · ")
        return Place(
            id: "geo-\(id)",
            name: name,
            detail: detail.isEmpty ? nil : detail,
            latitude: latitude,
            longitude: longitude
        )
    }
}

// MARK: - 对比数据（统一抽象）

/// 对比列表中的一行：可以是数值模型，也可以是国内数据源。
struct ComparisonEntry: Identifiable {
    enum Status {
        case available          // 有数据
        case notConfigured      // 未填 API Key
        case failed(String)     // 抓取失败（不影响其他数据源）
    }

    var id: String
    var name: String
    var origin: String
    var color: Color
    var high: Double?
    var low: Double?
    /// 降水概率（%），数据源不提供时为 nil，界面显示「—」。
    var precipitationProbability: Double?
    /// 天气状况文字（如国内数据源返回的「多云」），数值模型为 nil。
    var conditionText: String?
    var status: Status = .available

    var isAvailable: Bool {
        if case .available = status { return high != nil && low != nil }
        return false
    }
}

/// 某一天的多方对比汇总。
struct DayComparison: Identifiable {
    var id: String { dateKey }
    var dateKey: String          // yyyy-MM-dd
    var date: Date
    var entries: [ComparisonEntry]

    private var available: [ComparisonEntry] { entries.filter(\.isAvailable) }

    /// 综合参考：各家最高温的中位数（不是官方预报，只是参考）。
    var medianHigh: Double? { Self.median(available.compactMap(\.high)) }
    var medianLow: Double? { Self.median(available.compactMap(\.low)) }
    var medianPrecipitation: Double? {
        Self.median(available.compactMap(\.precipitationProbability))
    }

    /// 模型间最大温差：最高温的极差与最低温的极差取较大者。
    var maxSpread: Double? {
        let highs = available.compactMap(\.high)
        let lows = available.compactMap(\.low)
        guard highs.count > 1, lows.count > 1,
              let hMax = highs.max(), let hMin = highs.min(),
              let lMax = lows.max(), let lMin = lows.min() else { return nil }
        return max(hMax - hMin, lMax - lMin)
    }

    var highSpread: Double? {
        let highs = available.compactMap(\.high)
        guard let a = highs.max(), let b = highs.min(), highs.count > 1 else { return nil }
        return a - b
    }

    var lowSpread: Double? {
        let lows = available.compactMap(\.low)
        guard let a = lows.max(), let b = lows.min(), lows.count > 1 else { return nil }
        return a - b
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count % 2 == 1 { return sorted[mid] }
        return (sorted[mid - 1] + sorted[mid]) / 2
    }
}

/// 逐小时曲线上的一个点。
struct HourlyPoint: Identifiable {
    var id: String { "\(series)-\(date.timeIntervalSince1970)" }
    var series: String
    var color: Color
    var date: Date
    var temperature: Double
}

/// 一次完整抓取的结果包。
struct WeatherBundle {
    var place: Place
    var timeZone: TimeZone
    var main: ForecastResponse                 // 基准预报（Open-Meteo best_match）
    var modelForecasts: [WeatherModel: ForecastResponse]
    var modelPrecipitation: [WeatherModel: ForecastResponse]
    /// 国内数据源（和风 / 彩云）今日对比行；未配置时 status 为 notConfigured。
    var domesticToday: [ComparisonEntry]
    /// 空气质量（Open-Meteo Air Quality 模型估算）；接口失败时 nil，卡片显示暂无数据。
    var airQuality: AirQualityCurrent?
    var fetchedAt: Date
}


// MARK: - 空气质量（Open-Meteo Air Quality API，无需 Key）

/// 响应结构。注意：us_aqi 是美国 AQI 口径，与中国 AQI 的计算口径不同，
/// 界面展示时必须标清，不能当作中国监测站发布的 AQI。
struct AirQualityResponse: Decodable {
    var current: AirQualityCurrent?
}

struct AirQualityCurrent: Decodable {
    var time: String?
    var pm10: Double?
    var pm25: Double?
    var carbonMonoxide: Double?
    var nitrogenDioxide: Double?
    var sulphurDioxide: Double?
    var ozone: Double?
    var usAQI: Double?
    var europeanAQI: Double?

    enum CodingKeys: String, CodingKey {
        case time
        case pm10
        case pm25 = "pm2_5"
        case carbonMonoxide = "carbon_monoxide"
        case nitrogenDioxide = "nitrogen_dioxide"
        case sulphurDioxide = "sulphur_dioxide"
        case ozone
        case usAQI = "us_aqi"
        case europeanAQI = "european_aqi"
    }
}

/// 未来 12 小时降雨提示（Open-Meteo 逐小时降水概率/降水量）。
struct RainOutlook {
    struct Hour: Identifiable {
        var id: Date { date }
        var date: Date
        var probability: Double   // %
        var amount: Double        // mm
    }
    var hours: [Hour]
    var summary: String
    var expectsRain: Bool {
        hours.contains { $0.probability >= 30 || $0.amount > 0 }
    }
}
