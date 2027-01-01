import Foundation
import SwiftUI

// MARK: - 气象模型定义

/// 内部参与共识计算的数值模型。界面不逐个列出，只呈现最终合成预报。
enum WeatherModel: String, CaseIterable, Identifiable {
    case ecmwf = "ecmwf_ifs025"
    case gfs = "gfs_seamless"
    case icon = "icon_seamless"

    var id: String { rawValue }
}

// MARK: - Open-Meteo 响应结构

/// Open-Meteo Forecast API 响应（只声明用到的字段，其余忽略）。
struct ForecastResponse: Codable {
    var timezone: String?
    var current: CurrentWeather?
    var hourly: HourlyWeather?
    var daily: DailyWeather?
}

struct CurrentWeather: Codable {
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
    var cloudCover: Double?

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
        case cloudCover = "cloud_cover"
    }
}

struct HourlyWeather: Codable {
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
    var cloudCover: [Double?]?
    var humidity: [Double?]?
    var apparentTemperature: [Double?]?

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
        case cloudCover = "cloud_cover"
        case humidity = "relative_humidity_2m"
        case apparentTemperature = "apparent_temperature"
    }
}

struct DailyWeather: Codable {
    var time: [String]
    /// 逐日白天状况代码（主 App 逐日行/小组件大号·中号白天版今天行口径）。
    var weatherCode: [Int?]?
    /// 逐日夜间状况代码（仅夜间版中号今天行用）；旧缓存无此字段为 nil。
    var nightWeatherCode: [Int?]? = nil
    var temperatureMax: [Double?]?
    var temperatureMin: [Double?]?
    var sunrise: [String?]?
    var sunset: [String?]?
    var uvIndexMax: [Double?]?
    var precipitationProbabilityMax: [Double?]?
    var windSpeedMax: [Double?]?
    var windDirectionDominant: [Double?]?
    /// 逐日 US AQI（彩云 daily air_quality，无数据为 nil）。
    var usAQI: [Double?]?

    enum CodingKeys: String, CodingKey {
        case time
        case weatherCode = "weather_code"
        case nightWeatherCode = "night_weather_code"
        case temperatureMax = "temperature_2m_max"
        case temperatureMin = "temperature_2m_min"
        case sunrise
        case sunset
        case uvIndexMax = "uv_index_max"
        case precipitationProbabilityMax = "precipitation_probability_max"
        case windSpeedMax = "wind_speed_10m_max"
        case windDirectionDominant = "wind_direction_10m_dominant"
        case usAQI = "us_aqi"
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

// MARK: - 内部共识数据

/// 国内数据源今日预报（可选 Key）：只参与内部共识，不在界面逐个列出。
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

/// 共识合成用的中位数工具：抵消单个数据源的极端偏差。
enum ConsensusMath {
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
    var weatherCode: Int?
    var isDay: Bool = true
    /// 该小时降水概率（%），曲线滑动气泡展示；无数据为 nil。
    var precipitationProbability: Double?
}

/// 共识选择结果说明：只用于生成一句可信度提示，不在界面列数据源明细。
/// spread 是各数据源今日高/低温的最大分歧；它表示本次预报的一致程度，
/// 不是基于历史实况统计出的准确率。
struct ConsensusInfo {
    var spread: Double?
    var sourceCount: Int
}

/// 一次完整抓取的结果包。
struct WeatherBundle {
    var place: Place
    var timeZone: TimeZone
    /// 最终采用的合成预报：数值取多数据源中位数，天气代码等分类字段取
    /// 与共识最接近的模型。头部、逐小时、7 天和详情统一读这里，口径一致。
    var main: ForecastResponse
    var consensus: ConsensusInfo
    var modelForecasts: [WeatherModel: ForecastResponse]
    var modelPrecipitation: [WeatherModel: ForecastResponse]
    /// 国内数据源今日高低温（可选 Key）；只参与内部共识计算，不在界面逐个列出。
    var domesticToday: [ComparisonEntry]
    /// 空气质量（Open-Meteo Air Quality 模型估算）；接口失败时 nil，卡片显示暂无数据。
    var airQuality: AirQualityCurrent?
    /// 彩云分钟级降水（用户填 Token 且接口返回 minutely 时才有）；
    /// 未配置/无权限/解析失败为 nil，降水卡回退逐小时提示。
    var minutePrecipitation: MinutePrecipitation? = nil
    /// 主数据源名称（界面页脚标注）：彩云为主，无 Token/失败时为回退源。
    var dataSourceName: String = "彩云天气"
    /// 是否已填彩云 Token（未填时首页提示去设置填写，数据走回退源）。
    var caiyunConfigured: Bool = false
    /// 彩云一句话预报（forecast_keypoint），有则作头部总结句。
    var forecastKeypoint: String? = nil
    var fetchedAt: Date

    /// 雾霾判定：只有数据源真报霾（彩云 HAZE/腾讯·高德霾，代码 49）才算雾霾
    /// （da 2026-12-28：没有雾霾就不要用雾霾背景）。AQI 高只在
    /// 空气质量卡体现，不切雾霾背景/雾霾词。
    var isHaze: Bool {
        main.current?.weatherCode == 49
    }

    /// 头部状况词：雾霾时显示「雾霾」，不显示大部晴朗/多云。
    var conditionText: String {
        isHaze ? "雾霾" : WeatherCodeInfo.text(main.current?.weatherCode)
    }
}


// MARK: - 空气质量（Open-Meteo Air Quality API，无需 Key）

/// 响应结构。注意：us_aqi 是美国 AQI 口径，与中国 AQI 的计算口径不同，
/// 界面展示时必须标清，不能当作中国监测站发布的 AQI。
struct AirQualityResponse: Codable {
    var current: AirQualityCurrent?
}

struct AirQualityCurrent: Codable {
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

/// 未来 24 小时降雨/降雪预报（Open-Meteo 逐小时降水概率/降水量）。
struct RainOutlook {
    struct Hour: Identifiable {
        var id: Date { date }
        var date: Date
        var probability: Double   // %
        var amount: Double        // mm
        var weatherCode: Int?     // 区分降雨/降雪文案
    }
    var hours: [Hour]
    var summary: String
    /// 当前天气代码/降水量：正在下毛毛雨也算有降水，
    /// 不能因为逐小时量不足 0.1mm 就当没下。
    var currentWeatherCode: Int? = nil
    var currentAmount: Double = 0
    var isCurrentlyPrecipitating: Bool {
        WeatherSceneResolver.isPrecipitation(currentWeatherCode) || currentAmount > 0
    }
    var expectsRain: Bool {
        isCurrentlyPrecipitating
            || hours.contains {
                $0.probability >= 30 || $0.amount > 0
                    || WeatherSceneResolver.isPrecipitation($0.weatherCode)
            }
    }
    /// 未来 2 小时内是否有实际降水。hours[0] 是当前整点，
    /// hours[2] 的时段也会落进未来 2 小时；只看降水量/天气代码，
    /// 不让单纯概率把一张空的 2 小时降水图顶到首页。
    var expectsRainWithinTwoHours: Bool {
        isCurrentlyPrecipitating
            || hours.prefix(3).contains {
                $0.amount > 0
                    || WeatherSceneResolver.isPrecipitation($0.weatherCode)
            }
    }
    /// 明显降水小时以雪代码为主时按降雪表述（如乌鲁木齐下雪不说降雨）。
    var isSnow: Bool {
        let wet = hours.filter {
            $0.probability >= 30 || $0.amount > 0
                || WeatherSceneResolver.isPrecipitation($0.weatherCode)
        }
        guard !wet.isEmpty else {
            return WeatherSceneResolver.snowCodes.contains(currentWeatherCode ?? -1)
        }
        let snowCount = wet.filter {
            WeatherSceneResolver.snowCodes.contains($0.weatherCode ?? -1)
        }.count
        return snowCount * 2 >= wet.count
    }
    /// 「降雨」或「降雪」，供各处文案统一使用。
    var kindText: String { isSnow ? "降雪" : "降雨" }
    /// 未来 24 小时累计降水量（mm），天迹式卡片标题右侧「累计 X mm」。
    var totalAmount: Double { hours.map(\.amount).reduce(0, +) }
    /// 有降水迹象的小时（量>0、降水代码或概率≥30%），
    /// 毛毛雨量不足 0.1mm 也算，不能当没下。
    var wetHours: [Hour] {
        hours.filter {
            $0.amount > 0 || $0.probability >= 30
                || WeatherSceneResolver.isPrecipitation($0.weatherCode)
        }
    }
}

/// 彩云分钟级降水（未来 2 小时）：每 5 分钟一档的降水强度（mm/h），
/// 共 24 档；probability 为逐半小时降水概率（0~1，共 4 个）。
struct MinutePrecipitation: Codable {
    /// 24 档强度（mm/h），下标 0 = 现在起 5 分钟。
    var buckets: [Double]
    var probability: [Double]
    /// 彩云自然语言描述（如「未来两小时不会下雨」），可能为空。
    var description: String?

    /// 判定「有降水」的强度门槛（mm/h），低于此视为无明显降水。
    static let wetThreshold = 0.1

    var peak: Double { buckets.max() ?? 0 }
    /// 未来 2 小时分钟强度里是否真有降水（不含单纯概率）。
    var hasBucketPrecipitation: Bool { peak >= Self.wetThreshold }
    var hasPrecipitation: Bool {
        hasBucketPrecipitation || (probability.max() ?? 0) >= 0.3
    }
    /// 最高半小时概率（%），无数据 nil。
    var maxProbabilityPercent: Double? {
        probability.max().map { $0 * 100 }
    }

    /// 持续/开始分钟文案。kind 为「降雨」或「降雪」。
    func headline(kind: String) -> String {
        let wet = buckets.map { $0 >= Self.wetThreshold }
        guard let first = wet.firstIndex(of: true) else {
            return "未来 2 小时无明显\(kind)"
        }
        if first == 0 {
            // 从现在起连续有降水到第几档（允许中间一档短暂间断不算停）。
            var last = 0
            var gap = 0
            for (i, w) in wet.enumerated() {
                if w { last = i; gap = 0 } else {
                    gap += 1
                    if gap >= 2 { break }
                }
            }
            if last >= wet.count - 1 {
                return "\(kind)还将持续 120 分钟以上"
            }
            return "\(kind)还将持续约 \((last + 1) * 5) 分钟"
        }
        return "约 \(first * 5) 分钟后开始\(kind)"
    }
}

/// 启动页缓存快照：上次成功拉取的实时天气摘要，启动时立即呈现，
/// 新数据回来后平滑过渡到首页。只存展示必需字段，不存完整预报。
struct CachedWeatherSnapshot: Codable {
    var placeName: String
    var placeDetail: String?
    var temperature: Double?
    var apparentTemperature: Double?
    var weatherCode: Int?
    var isDay: Bool
    var high: Double?
    var low: Double?
    var fetchedAt: Date
    /// 数据源 rawValue 与城市键：启动时校验源/城市/时效，旧缓存无此字段为 nil。
    var sourceRaw: String? = nil
    var placeKey: String? = nil

    init(bundle: WeatherBundle, sourceRaw: String? = nil) {
        self.sourceRaw = sourceRaw
        placeKey = bundle.place.favoriteKey
        placeName = bundle.place.name
        placeDetail = bundle.place.detail
        temperature = bundle.main.current?.temperature
        apparentTemperature = bundle.main.current?.apparentTemperature
        weatherCode = bundle.main.current?.weatherCode
        isDay = (bundle.main.current?.isDay ?? 1) == 1
        high = bundle.main.daily?.temperatureMax?[safe: 0] ?? nil
        low = bundle.main.daily?.temperatureMin?[safe: 0] ?? nil
        fetchedAt = bundle.fetchedAt
    }
}

/// 城市列表卡片摘要：当前温度/状况/今日高低温/更新时间。
/// 打开城市页时批量刷新并缓存，下次打开先显示缓存不白屏。
struct CitySummary: Codable {
    var temperature: Double?
    var weatherCode: Int?
    var isDay: Bool
    var high: Double?
    var low: Double?
    var fetchedAt: Date

    init(temperature: Double?, weatherCode: Int?, isDay: Bool,
         high: Double?, low: Double?, fetchedAt: Date) {
        self.temperature = temperature
        self.weatherCode = weatherCode
        self.isDay = isDay
        self.high = high
        self.low = low
        self.fetchedAt = fetchedAt
    }

    init(response: ForecastResponse, fetchedAt: Date) {
        temperature = response.current?.temperature
        weatherCode = response.current?.weatherCode
        isDay = (response.current?.isDay ?? 1) == 1
        high = response.daily?.temperatureMax?[safe: 0] ?? nil
        low = response.daily?.temperatureMin?[safe: 0] ?? nil
        self.fetchedAt = fetchedAt
    }

    init(bundle: WeatherBundle) {
        temperature = bundle.main.current?.temperature
        weatherCode = bundle.main.current?.weatherCode
        isDay = (bundle.main.current?.isDay ?? 1) == 1
        high = bundle.main.daily?.temperatureMax?[safe: 0] ?? nil
        low = bundle.main.daily?.temperatureMin?[safe: 0] ?? nil
        fetchedAt = bundle.fetchedAt
    }
}

/// 完整预报缓存：上次成功拉取的合成预报落盘，启动时直接进主页显示，
/// 后台再刷新新数据（不再等网络才进首页）。只存界面需要的合成结果，
/// 不存各模型原始响应；国内源明细界面不展示，恢复时为空。
struct CachedWeatherBundle: Codable {
    var place: Place
    var timeZoneID: String
    var main: ForecastResponse
    var consensusSpread: Double?
    var consensusSourceCount: Int
    var airQuality: AirQualityCurrent?
    var minutePrecipitation: MinutePrecipitation?
    var dataSourceName: String?
    var caiyunConfigured: Bool?
    var forecastKeypoint: String?
    var fetchedAt: Date
    /// 数据源 rawValue：启动校验与当前选择是否一致，旧缓存无此字段为 nil。
    var sourceRaw: String? = nil

    init(bundle: WeatherBundle, sourceRaw: String? = nil) {
        self.sourceRaw = sourceRaw
        place = bundle.place
        timeZoneID = bundle.timeZone.identifier
        main = bundle.main
        consensusSpread = bundle.consensus.spread
        consensusSourceCount = bundle.consensus.sourceCount
        airQuality = bundle.airQuality
        minutePrecipitation = bundle.minutePrecipitation
        dataSourceName = bundle.dataSourceName
        caiyunConfigured = bundle.caiyunConfigured
        forecastKeypoint = bundle.forecastKeypoint
        fetchedAt = bundle.fetchedAt
    }

    var bundle: WeatherBundle {
        WeatherBundle(
            place: place,
            timeZone: TimeZone(identifier: timeZoneID) ?? .current,
            main: main,
            consensus: ConsensusInfo(spread: consensusSpread,
                                     sourceCount: consensusSourceCount),
            modelForecasts: [:],
            modelPrecipitation: [:],
            domesticToday: [],
            airQuality: airQuality,
            minutePrecipitation: minutePrecipitation,
            dataSourceName: dataSourceName ?? "彩云天气",
            caiyunConfigured: caiyunConfigured ?? false,
            forecastKeypoint: forecastKeypoint,
            fetchedAt: fetchedAt
        )
    }
}
