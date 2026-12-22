import Foundation
import WidgetKit

/// 小组件一帧数据。温度等字段可空：请求失败时显示「—」而不是假数据。
struct WeatherWidgetEntry: TimelineEntry {
    var date: Date
    var placeName: String
    var temperature: Double?
    var weatherCode: Int?
    var isDay: Bool
    var high: Double?
    var low: Double?
    /// 今日最大降水概率（%）。
    var precipitationProbability: Double?
    /// 未来几小时（时刻标签、温度、天气代码），中尺寸无雨时显示温度走势。
    var hourly: [HourlyItem]
    /// 未来 12 小时逐小时降水（降水量 mm + 降水概率 %），中尺寸有雨时画柱状图。
    var rainHourly: [RainItem]
    /// 三模型今日最高温的最大差（度），中尺寸温差提示用；取不到为 nil。
    var modelHighSpread: Double?
    /// US AQI（Open-Meteo 空气质量模型估算）；取不到为 nil，中尺寸不显示该行。
    var usAQI: Double?

    struct HourlyItem: Identifiable {
        var id: String { label }
        var label: String
        var temperature: Double?
        var weatherCode: Int?
        var isDay: Bool
    }

    struct RainItem: Identifiable {
        var id: String { label }
        var label: String
        /// 该小时降水量（mm）。
        var precipitation: Double?
        /// 该小时降水概率（%）。
        var probability: Double?

        /// 明显降水：概率 ≥30% 或降水量 >0。
        var isRainy: Bool {
            (probability ?? 0) >= 30 || (precipitation ?? 0) > 0
        }
    }

    /// 未来 12 小时内是否有明显降水（决定中尺寸显示降雨柱状图还是温度走势）。
    var hasRainInNext12Hours: Bool {
        rainHourly.contains { $0.isRainy }
    }

    /// 下一个明显降雨时段的提示，如「14时起降雨 · 概率 70%」；无雨为 nil。
    var nextRainHint: String? {
        guard let first = rainHourly.first(where: { $0.isRainy }) else { return nil }
        if let probability = first.probability {
            return "\(first.label)起降雨 · 概率 \(Format.percent(probability))"
        }
        return "\(first.label)起降雨"
    }

    /// 占位/快照用的示例数据（巴州区），不代表真实天气。
    static func placeholder(date: Date = Date()) -> WeatherWidgetEntry {
        WeatherWidgetEntry(
            date: date,
            placeName: Place.bazhou.name,
            temperature: 8,
            weatherCode: 2,
            isDay: true,
            high: 11,
            low: 2,
            precipitationProbability: 10,
            hourly: [
                HourlyItem(label: "现在", temperature: 8, weatherCode: 2, isDay: true),
                HourlyItem(label: "13时", temperature: 10, weatherCode: 2, isDay: true),
                HourlyItem(label: "14时", temperature: 11, weatherCode: 1, isDay: true),
                HourlyItem(label: "15时", temperature: 10, weatherCode: 1, isDay: true),
                HourlyItem(label: "16时", temperature: 9, weatherCode: 2, isDay: true)
            ],
            rainHourly: (0..<12).map { offset in
                RainItem(label: "\(12 + offset)时", precipitation: 0, probability: 10)
            },
            modelHighSpread: 1.6,
            usAQI: 68
        )
    }
}

/// Timeline 提供者：每 30 分钟刷新一次。
struct WeatherWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> WeatherWidgetEntry {
        .placeholder()
    }

    func getSnapshot(in context: Context, completion: @escaping (WeatherWidgetEntry) -> Void) {
        if context.isPreview {
            completion(.placeholder())
            return
        }
        Task {
            completion(await WidgetWeatherFetcher.fetchEntry())
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WeatherWidgetEntry>) -> Void) {
        Task {
            let entry = await WidgetWeatherFetcher.fetchEntry()
            // 30 分钟后系统再来要新数据；主 App 切城市时也会主动 reload。
            let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date())
                ?? Date().addingTimeInterval(30 * 60)
            completion(Timeline(entries: [entry], policy: .after(next)))
        }
    }
}

/// 小组件内直接请求 Open-Meteo：基准预报 + 三模型今日最高温（算温差）。
/// 城市从 App Group 共享区读主 App 当前城市，读不到回退默认巴州区。
enum WidgetWeatherFetcher {
    private static let models = ["ecmwf_ifs025", "gfs_seamless", "icon_seamless"]

    static func fetchEntry() async -> WeatherWidgetEntry {
        let place = SharedPlaceStore.load()
        async let mainTask = fetchMain(place: place)
        async let spreadTask = fetchModelHighSpread(place: place)
        async let aqiTask = fetchUSAQI(place: place)
        let main = await mainTask
        let spread = await spreadTask
        let usAQI = await aqiTask

        guard let main else {
            // 请求失败：只显示城市名和「—」，等下个刷新周期重试。
            return WeatherWidgetEntry(
                date: Date(), placeName: place.name,
                temperature: nil, weatherCode: nil, isDay: true,
                high: nil, low: nil, precipitationProbability: nil,
                hourly: [], rainHourly: [], modelHighSpread: spread, usAQI: usAQI
            )
        }

        let timeZone = main.timezone.flatMap { TimeZone(identifier: $0) } ?? .current
        return WeatherWidgetEntry(
            date: Date(),
            placeName: place.name,
            temperature: main.current?.temperature,
            weatherCode: main.current?.weatherCode,
            isDay: (main.current?.isDay ?? 1) == 1,
            high: main.daily?.temperatureMax?.first ?? nil,
            low: main.daily?.temperatureMin?.first ?? nil,
            precipitationProbability: main.daily?.precipitationProbabilityMax?.first ?? nil,
            hourly: hourlyItems(from: main, timeZone: timeZone),
            rainHourly: rainItems(from: main, timeZone: timeZone),
            modelHighSpread: spread,
            usAQI: usAQI
        )
    }

    /// 从当前小时起取 5 个时间点，第一个标「现在」。
    private static func hourlyItems(from response: WidgetForecastResponse,
                                    timeZone: TimeZone) -> [WeatherWidgetEntry.HourlyItem] {
        guard let hourly = response.hourly,
              let currentTime = response.current?.time else { return [] }
        let start = hourly.time.firstIndex { $0 >= String(currentTime.prefix(13)) } ?? 0
        return (0..<5).compactMap { offset in
            let index = start + offset
            guard let timeKey = hourly.time[safe: index],
                  let date = APIDate.parse(timeKey, timeZone: timeZone) else { return nil }
            return WeatherWidgetEntry.HourlyItem(
                label: offset == 0 ? "现在" : APIDate.hourLabel(date, timeZone: timeZone),
                temperature: hourly.temperature?[safe: index] ?? nil,
                weatherCode: hourly.weatherCode?[safe: index] ?? nil,
                isDay: (hourly.isDay?[safe: index] ?? 1) == 1
            )
        }
    }

    /// 从当前小时起取 12 个时间点的降水量/降水概率，第一个标「现在」。
    private static func rainItems(from response: WidgetForecastResponse,
                                  timeZone: TimeZone) -> [WeatherWidgetEntry.RainItem] {
        guard let hourly = response.hourly,
              let currentTime = response.current?.time else { return [] }
        let start = hourly.time.firstIndex { $0 >= String(currentTime.prefix(13)) } ?? 0
        return (0..<12).compactMap { offset in
            let index = start + offset
            guard let timeKey = hourly.time[safe: index],
                  let date = APIDate.parse(timeKey, timeZone: timeZone) else { return nil }
            return WeatherWidgetEntry.RainItem(
                label: offset == 0 ? "现在" : APIDate.hourLabel(date, timeZone: timeZone),
                precipitation: hourly.precipitation?[safe: index] ?? nil,
                probability: hourly.precipitationProbability?[safe: index] ?? nil
            )
        }
    }

    private static func fetchMain(place: Place) async -> WidgetForecastResponse? {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(place.latitude)),
            URLQueryItem(name: "longitude", value: String(place.longitude)),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "2"),
            URLQueryItem(name: "current", value: "temperature_2m,is_day,weather_code"),
            URLQueryItem(name: "hourly",
                         value: "temperature_2m,weather_code,is_day,precipitation,precipitation_probability"),
            URLQueryItem(name: "daily",
                         value: "temperature_2m_max,temperature_2m_min,precipitation_probability_max")
        ]
        guard let url = components?.url else { return nil }
        return try? await get(url)
    }

    /// 三个模型今日最高温的最大差；任一模型失败就用剩下的算，少于两个返回 nil。
    private static func fetchModelHighSpread(place: Place) async -> Double? {
        let highs = await withTaskGroup(of: Double?.self) { group in
            for model in models {
                group.addTask { await fetchModelHigh(place: place, model: model) }
            }
            var values: [Double] = []
            for await value in group {
                if let value { values.append(value) }
            }
            return values
        }
        guard highs.count >= 2, let max = highs.max(), let min = highs.min() else { return nil }
        return max - min
    }

    private static func fetchModelHigh(place: Place, model: String) async -> Double? {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(place.latitude)),
            URLQueryItem(name: "longitude", value: String(place.longitude)),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "1"),
            URLQueryItem(name: "daily", value: "temperature_2m_max"),
            URLQueryItem(name: "models", value: model)
        ]
        guard let url = components?.url,
              let response = try? await get(url) else { return nil }
        return response.daily?.temperatureMax?.first ?? nil
    }

    /// US AQI：Open-Meteo Air Quality API（模型估算），失败返回 nil 不影响天气。
    private static func fetchUSAQI(place: Place) async -> Double? {
        var components = URLComponents(string: "https://air-quality-api.open-meteo.com/v1/air-quality")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(place.latitude)),
            URLQueryItem(name: "longitude", value: String(place.longitude)),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "current", value: "us_aqi")
        ]
        guard let url = components?.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false,
              let decoded = try? JSONDecoder().decode(WidgetAirQualityResponse.self, from: data)
        else { return nil }
        return decoded.current?.usAQI
    }

    private static func get(_ url: URL) async throws -> WidgetForecastResponse {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(WidgetForecastResponse.self, from: data)
    }
}

// MARK: - Open-Meteo 响应（小组件只取需要的字段）

private struct WidgetForecastResponse: Decodable {
    var timezone: String?
    var current: Current?
    var hourly: Hourly?
    var daily: Daily?

    struct Current: Decodable {
        var time: String?
        var temperature: Double?
        var isDay: Int?
        var weatherCode: Int?

        enum CodingKeys: String, CodingKey {
            case time
            case temperature = "temperature_2m"
            case isDay = "is_day"
            case weatherCode = "weather_code"
        }
    }

    struct Hourly: Decodable {
        var time: [String]
        var temperature: [Double?]?
        var weatherCode: [Int?]?
        var isDay: [Int?]?
        var precipitation: [Double?]?
        var precipitationProbability: [Double?]?

        enum CodingKeys: String, CodingKey {
            case time
            case temperature = "temperature_2m"
            case weatherCode = "weather_code"
            case isDay = "is_day"
            case precipitation
            case precipitationProbability = "precipitation_probability"
        }
    }

    struct Daily: Decodable {
        var temperatureMax: [Double?]?
        var temperatureMin: [Double?]?
        var precipitationProbabilityMax: [Double?]?

        enum CodingKeys: String, CodingKey {
            case temperatureMax = "temperature_2m_max"
            case temperatureMin = "temperature_2m_min"
            case precipitationProbabilityMax = "precipitation_probability_max"
        }
    }
}


private struct WidgetAirQualityResponse: Decodable {
    var current: Current?
    struct Current: Decodable {
        var usAQI: Double?
        enum CodingKeys: String, CodingKey { case usAQI = "us_aqi" }
    }
}
