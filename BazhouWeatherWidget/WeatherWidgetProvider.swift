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
    /// US AQI（Open-Meteo 空气质量模型估算）；取不到为 nil，中尺寸不显示该行。
    var usAQI: Double?
    /// 背景场景代码：未来几小时明显降水提前切雨/雪、AQI≥200 切雾霾；
    /// nil 时背景跟随当前 weatherCode。
    var sceneCode: Int? = nil
    /// 当前风速 km/h（中尺寸右下显示），取不到为 nil。
    var windSpeed: Double? = nil
    /// 今日日出/日落 "HH:mm"（晨昏背景判定用），取不到为 nil。
    var sunrise: String? = nil
    var sunset: String? = nil
    /// 未来 5 日预报（大尺寸逐日温度条用），取不到为空。
    var daily: [DailyItem] = []

    struct DailyItem: Identifiable {
        var id: String { label }
        var label: String
        var isToday: Bool
        var weatherCode: Int?
        var low: Double?
        var high: Double?
        var precipitationProbability: Double?
    }

    struct HourlyItem: Identifiable {
        var id: String { label }
        var label: String
        var temperature: Double?
        var weatherCode: Int?
        var isDay: Bool
        /// 该小时降水概率（%），逐小时列蓝字用；日出/日落格为 nil。
        var precipitationProbability: Double? = nil
        /// 日落格（苹果式逐小时行里插入的 17:56 日落时刻）。
        var isSunset: Bool = false
        /// 日出格（日落已过时插入次日日出时刻）。
        var isSunrise: Bool = false
    }

    struct RainItem: Identifiable {
        var id: String { label }
        var label: String
        /// 该小时降水量（mm）。
        var precipitation: Double?
        /// 该小时降水概率（%）。
        var probability: Double?
        /// 该小时天气代码，区分降雨/降雪文案。
        var weatherCode: Int? = nil

        /// 有降水：降水代码、概率 ≥30% 或降水量 >0（哪怕微量）。
        /// 毛毛雨量可能不足 0.1mm，不能当没下。
        var isRainy: Bool {
            (probability ?? 0) >= 30 || (precipitation ?? 0) > 0
                || WeatherSceneResolver.isPrecipitation(weatherCode)
        }
    }

    /// 未来 12 小时内是否有明显降水（决定中尺寸显示降雨柱状图还是温度走势）。
    var hasRainInNext12Hours: Bool {
        WeatherSceneResolver.isPrecipitation(weatherCode)
            || rainHourly.contains { $0.isRainy }
    }

    /// 明显降水以雪为主时按降雪表述。
    var isSnow: Bool {
        let wet = rainHourly.filter { $0.isRainy }
        guard !wet.isEmpty else { return false }
        let snowCount = wet.filter {
            WeatherSceneResolver.snowCodes.contains($0.weatherCode ?? -1)
        }.count
        return snowCount * 2 >= wet.count
    }

    var precipitationKindText: String { isSnow ? "降雪" : "降雨" }

    /// 数据抓取时间「更新 HH:mm」；无数据（请求失败）时不显示，避免误导。
    var updatedText: String? {
        guard temperature != nil else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return "更新 \(formatter.string(from: date))"
    }

    /// 下一个明显降水时段的提示，如「14时起降雪 · 概率 70%」；无降水为 nil。
    var nextRainHint: String? {
        guard let first = rainHourly.first(where: { $0.isRainy }) else { return nil }
        if first.label == "现在" {
            return "正在\(precipitationKindText)"
        }
        if let probability = first.probability {
            return "\(first.label)起\(precipitationKindText) · 概率 \(Format.percent(probability))"
        }
        return "\(first.label)起\(precipitationKindText)"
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
                HourlyItem(label: "13时", temperature: 10, weatherCode: 2, isDay: true),
                HourlyItem(label: "14时", temperature: 11, weatherCode: 1, isDay: true),
                HourlyItem(label: "15时", temperature: 10, weatherCode: 1, isDay: true),
                HourlyItem(label: "16时", temperature: 9, weatherCode: 2, isDay: true),
                HourlyItem(label: "17时", temperature: 9, weatherCode: 2, isDay: true),
                HourlyItem(label: "17:53", temperature: 8, weatherCode: nil,
                           isDay: true, isSunset: true)
            ],
            rainHourly: (0..<12).map { offset in
                RainItem(label: "\(12 + offset)时", precipitation: 0, probability: 10)
            },
            usAQI: 68,
            windSpeed: 6, sunrise: "07:49", sunset: "17:53",
            daily: [
                DailyItem(label: "今天", isToday: true, weatherCode: 2,
                          low: 2, high: 11, precipitationProbability: 10),
                DailyItem(label: "周二", isToday: false, weatherCode: 1,
                          low: 4, high: 13, precipitationProbability: 0),
                DailyItem(label: "周三", isToday: false, weatherCode: 3,
                          low: 5, high: 12, precipitationProbability: 20),
                DailyItem(label: "周四", isToday: false, weatherCode: 61,
                          low: 6, high: 10, precipitationProbability: 70),
                DailyItem(label: "周五", isToday: false, weatherCode: 2,
                          low: 3, high: 12, precipitationProbability: 10)
            ]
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

/// 小组件内直接请求 Open-Meteo 多个模型，内部取中位数合成最终预报，
/// 界面不列数据源；基准预报只作分类字段与失败兜底。
/// 城市从 App Group 共享区读主 App 当前城市，读不到回退默认巴州区。
enum WidgetWeatherFetcher {
    private static let models = ["ecmwf_ifs025", "gfs_seamless", "icon_seamless"]

    static func fetchEntry() async -> WeatherWidgetEntry {
        let place = SharedPlaceStore.load()
        async let mainTask = fetchMain(place: place)
        async let modelsTask = fetchModelForecasts(place: place)
        async let aqiTask = fetchUSAQI(place: place)
        let main = await mainTask
        let models = await modelsTask
        let usAQI = await aqiTask

        guard let main else {
            // 请求失败：只显示城市名和「—」，等下个刷新周期重试。
            return WeatherWidgetEntry(
                date: Date(), placeName: place.name,
                temperature: nil, weatherCode: nil, isDay: true,
                high: nil, low: nil, precipitationProbability: nil,
                hourly: [], rainHourly: [], usAQI: usAQI
            )
        }

        let timeZone = main.timezone.flatMap { TimeZone(identifier: $0) } ?? .current
        let rain = rainItems(from: main, models: models, timeZone: timeZone)
        // 背景场景：与主 App 同逻辑——未来几小时明显降水提前切雨/雪，
        // US AQI≥200 切雾霾，其余跟随当前状况。
        let sceneCode = WeatherSceneResolver.effectiveCode(
            currentCode: main.current?.weatherCode,
            upcomingCodes: rain.dropFirst().map(\.weatherCode),
            upcomingProbabilities: rain.dropFirst().map(\.probability),
            upcomingTemperatures: hourlyItems(from: main, models: models,
                                              timeZone: timeZone)
                .dropFirst().map(\.temperature),
            usAQI: usAQI)
        return WeatherWidgetEntry(
            date: Date(),
            placeName: place.name,
            temperature: median(models.compactMap { $0.current?.temperature })
                ?? main.current?.temperature,
            weatherCode: main.current?.weatherCode,
            isDay: (main.current?.isDay ?? 1) == 1,
            high: median(models.compactMap { $0.daily?.temperatureMax?.first ?? nil })
                ?? (main.daily?.temperatureMax?.first ?? nil),
            low: median(models.compactMap { $0.daily?.temperatureMin?.first ?? nil })
                ?? (main.daily?.temperatureMin?.first ?? nil),
            precipitationProbability: median(models.compactMap {
                $0.daily?.precipitationProbabilityMax?.first ?? nil
            }) ?? (main.daily?.precipitationProbabilityMax?.first ?? nil),
            hourly: hourlyItems(from: main, models: models, timeZone: timeZone),
            rainHourly: rain,
            usAQI: usAQI,
            sceneCode: sceneCode,
            windSpeed: main.current?.windSpeed,
            sunrise: timeSuffix(main.daily?.sunrise?.first ?? nil),
            sunset: timeSuffix(main.daily?.sunset?.first ?? nil),
            daily: dailyItems(from: main, models: models, timeZone: timeZone)
        )
    }

    /// 未来 5 小时（从下一整点起，苹果式不标「现在」），
    /// 日落（或次日日出）在未来 6 小时内时按时刻插入一格，共最多 6 列。
    private static func hourlyItems(from response: WidgetForecastResponse,
                                    models: [WidgetForecastResponse],
                                    timeZone: TimeZone) -> [WeatherWidgetEntry.HourlyItem] {
        guard let hourly = response.hourly,
              let currentTime = response.current?.time,
              let now = APIDate.parse(currentTime, timeZone: timeZone)
        else { return [] }
        let start = (hourly.time.firstIndex { $0 >= String(currentTime.prefix(13)) } ?? 0) + 1
        var items: [(date: Date, item: WeatherWidgetEntry.HourlyItem)] = []
        for offset in 0..<5 {
            let index = start + offset
            guard let timeKey = hourly.time[safe: index],
                  let date = APIDate.parse(timeKey, timeZone: timeZone) else { continue }
            items.append((date, WeatherWidgetEntry.HourlyItem(
                label: APIDate.hourLabel(date, timeZone: timeZone),
                temperature: median(models.compactMap { model in
                    model.hourly?.temperature?[safe: index] ?? nil
                }) ?? (hourly.temperature?[safe: index] ?? nil),
                weatherCode: hourly.weatherCode?[safe: index] ?? nil,
                isDay: (hourly.isDay?[safe: index] ?? 1) == 1,
                precipitationProbability: median(models.compactMap { model in
                    model.hourly?.precipitationProbability?[safe: index] ?? nil
                }) ?? (hourly.precipitationProbability?[safe: index] ?? nil)
            )))
        }
        // 日落格：今日日落还没到用日落，已过用次日日出；
        // 只在未来 6 小时内插入（太远不占列），温度取该时刻所在小时的预报。
        let sunCandidates: [(iso: String?, isSunset: Bool)] = [
            (response.daily?.sunset?.first ?? nil, true),
            ((response.daily?.sunrise?.count ?? 0) > 1
                ? response.daily?.sunrise?[1] ?? nil : nil, false)
        ]
        for candidate in sunCandidates {
            guard let iso = candidate.iso,
                  let sunDate = APIDate.parse(iso, timeZone: timeZone),
                  sunDate > now,
                  sunDate.timeIntervalSince(now) <= 6 * 3600 else { continue }
            let hourKey = String(iso.prefix(13))
            let hourIndex = hourly.time.firstIndex { $0 >= hourKey }
            let temperature = hourIndex.flatMap { index in
                median(models.compactMap { model in
                    model.hourly?.temperature?[safe: index] ?? nil
                }) ?? (hourly.temperature?[safe: index] ?? nil)
            }
            items.append((sunDate, WeatherWidgetEntry.HourlyItem(
                label: APIDate.timeLabel(sunDate, timeZone: timeZone),
                temperature: temperature,
                weatherCode: nil,
                isDay: candidate.isSunset,
                isSunset: candidate.isSunset,
                isSunrise: !candidate.isSunset
            )))
            break
        }
        return items.sorted { $0.date < $1.date }.prefix(6).map(\.item)
    }

    /// 今天起 5 日预报：星期/图标/高低温/降水概率，高低温取多模型中位数。
    private static func dailyItems(from response: WidgetForecastResponse,
                                   models: [WidgetForecastResponse],
                                   timeZone: TimeZone) -> [WeatherWidgetEntry.DailyItem] {
        guard let daily = response.daily, let times = daily.time else { return [] }
        return (0..<5).compactMap { index -> WeatherWidgetEntry.DailyItem? in
            guard let dateKey = times[safe: index],
                  let date = APIDate.parse(dateKey, timeZone: timeZone) else { return nil }
            return WeatherWidgetEntry.DailyItem(
                label: APIDate.weekdayLabel(date, timeZone: timeZone, isToday: index == 0),
                isToday: index == 0,
                weatherCode: daily.weatherCode?[safe: index] ?? nil,
                low: median(models.compactMap { $0.daily?.temperatureMin?[safe: index] ?? nil })
                    ?? (daily.temperatureMin?[safe: index] ?? nil),
                high: median(models.compactMap { $0.daily?.temperatureMax?[safe: index] ?? nil })
                    ?? (daily.temperatureMax?[safe: index] ?? nil),
                precipitationProbability: median(models.compactMap {
                    $0.daily?.precipitationProbabilityMax?[safe: index] ?? nil
                }) ?? (daily.precipitationProbabilityMax?[safe: index] ?? nil)
            )
        }
    }

    /// 从当前小时起取 12 个时间点的降水量/降水概率，第一个标「现在」。
    private static func rainItems(from response: WidgetForecastResponse,
                                  models: [WidgetForecastResponse],
                                  timeZone: TimeZone) -> [WeatherWidgetEntry.RainItem] {
        guard let hourly = response.hourly,
              let currentTime = response.current?.time else { return [] }
        let start = hourly.time.firstIndex { $0 >= String(currentTime.prefix(13)) } ?? 0
        return (0..<12).compactMap { offset -> WeatherWidgetEntry.RainItem? in
            let index = start + offset
            guard let timeKey = hourly.time[safe: index],
                  let date = APIDate.parse(timeKey, timeZone: timeZone) else { return nil }
            return WeatherWidgetEntry.RainItem(
                label: offset == 0 ? "现在" : APIDate.hourLabel(date, timeZone: timeZone),
                precipitation: median(models.compactMap { model in
                    model.hourly?.precipitation?[safe: index] ?? nil
                }) ?? (hourly.precipitation?[safe: index] ?? nil),
                probability: median(models.compactMap { model in
                    model.hourly?.precipitationProbability?[safe: index] ?? nil
                }) ?? (hourly.precipitationProbability?[safe: index] ?? nil),
                weatherCode: offset == 0
                    && WeatherSceneResolver.isPrecipitation(response.current?.weatherCode)
                    ? response.current?.weatherCode
                    : hourly.weatherCode?[safe: index] ?? nil
            )
        }
    }

    private static func fetchMain(place: Place) async -> WidgetForecastResponse? {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(place.latitude)),
            URLQueryItem(name: "longitude", value: String(place.longitude)),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "7"),
            URLQueryItem(name: "current", value: "temperature_2m,is_day,weather_code,wind_speed_10m"),
            URLQueryItem(name: "hourly",
                         value: "temperature_2m,weather_code,is_day,precipitation,precipitation_probability"),
            URLQueryItem(name: "daily",
                         value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset")
        ]
        guard let url = components?.url else { return nil }
        return try? await get(url)
    }

    /// 并发抓取多个模型；单个失败忽略，剩余的继续参与共识合成。
    private static func fetchModelForecasts(place: Place) async -> [WidgetForecastResponse] {
        await withTaskGroup(of: WidgetForecastResponse?.self) { group in
            for model in models {
                group.addTask { await fetchModelForecast(place: place, model: model) }
            }
            var responses: [WidgetForecastResponse] = []
            for await response in group {
                if let response { responses.append(response) }
            }
            return responses
        }
    }

    private static func fetchModelForecast(place: Place,
                                           model: String) async -> WidgetForecastResponse? {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(place.latitude)),
            URLQueryItem(name: "longitude", value: String(place.longitude)),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "7"),
            URLQueryItem(name: "current", value: "temperature_2m,is_day,weather_code"),
            URLQueryItem(name: "hourly",
                         value: "temperature_2m,weather_code,is_day,precipitation,precipitation_probability"),
            URLQueryItem(name: "daily",
                         value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            URLQueryItem(name: "models", value: model)
        ]
        guard let url = components?.url else { return nil }
        return try? await get(url)
    }

    /// ISO 时间 "2026-12-22T07:49" 取 "07:49"。
    private static func timeSuffix(_ iso: String?) -> String? {
        guard let iso, let t = iso.split(separator: "T").last, t.count >= 5 else { return nil }
        return String(t.prefix(5))
    }

    /// 共识中位数；这是接近共识的合成值，不是历史准确率排名。
    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count % 2 == 1 { return sorted[mid] }
        return (sorted[mid - 1] + sorted[mid]) / 2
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
        var windSpeed: Double?

        enum CodingKeys: String, CodingKey {
            case time
            case temperature = "temperature_2m"
            case isDay = "is_day"
            case weatherCode = "weather_code"
            case windSpeed = "wind_speed_10m"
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
        var time: [String]?
        var weatherCode: [Int?]?
        var temperatureMax: [Double?]?
        var temperatureMin: [Double?]?
        var precipitationProbabilityMax: [Double?]?
        var sunrise: [String?]?
        var sunset: [String?]?

        enum CodingKeys: String, CodingKey {
            case time
            case weatherCode = "weather_code"
            case temperatureMax = "temperature_2m_max"
            case temperatureMin = "temperature_2m_min"
            case precipitationProbabilityMax = "precipitation_probability_max"
            case sunrise
            case sunset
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
