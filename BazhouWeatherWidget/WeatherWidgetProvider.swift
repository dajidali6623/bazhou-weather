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
    /// 没填彩云 Token（纯彩云定版）：小组件提示去 App 设置填写。
    var needsToken: Bool = false

    struct DailyItem: Identifiable {
        var id: String { label }
        var label: String
        /// 星期标签（今天也显示星期，苹果夜间小组件式）；空时回退 label。
        var weekday: String = ""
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

    /// 是否夜间（中号小组件夜间版判定）：按今日日出/日落时刻算，
    /// 阴天/雨天 skycon 不分昼夜也不能误判白天；取不到时刻回退 isDay。
    var isNightNow: Bool {
        func minutes(_ text: String?) -> Int? {
            guard let text else { return nil }
            let parts = text.split(separator: ":")
            guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1])
            else { return nil }
            return h * 60 + m
        }
        let now = Calendar.current.dateComponents([.hour, .minute], from: date)
        let nowMinutes = (now.hour ?? 0) * 60 + (now.minute ?? 0)
        if let sunset = minutes(sunset), let sunrise = minutes(sunrise) {
            return nowMinutes >= sunset || nowMinutes < sunrise
        }
        return !isDay
    }

    /// 夜间版左下一句话提示（苹果式）：跟明天最高温比今天，
    /// 如「明天气温升高，最高气温11°」；明天大概率降水先说降水。
    var tomorrowHint: String? {
        guard daily.count > 1, let tomorrowHigh = daily[1].high else { return nil }
        let highText = "\(Int(tomorrowHigh.rounded()))°"
        if let probability = daily[1].precipitationProbability, probability >= 50 {
            return "明天有降水，最高气温\(highText)"
        }
        guard let todayHigh = daily[0].high else {
            return "明天最高气温\(highText)"
        }
        let diff = tomorrowHigh - todayHigh
        if diff >= 2 { return "明天气温升高，最高气温\(highText)" }
        if diff <= -2 { return "明天气温降低，最高气温\(highText)" }
        return "明天气温与今天相近，最高气温\(highText)"
    }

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
                DailyItem(label: "今天", weekday: "周一", isToday: true, weatherCode: 2,
                          low: 2, high: 11, precipitationProbability: 10),
                DailyItem(label: "周二", weekday: "周二", isToday: false, weatherCode: 1,
                          low: 4, high: 13, precipitationProbability: 0),
                DailyItem(label: "周三", weekday: "周三", isToday: false, weatherCode: 3,
                          low: 5, high: 12, precipitationProbability: 20),
                DailyItem(label: "周四", weekday: "周四", isToday: false, weatherCode: 61,
                          low: 6, high: 10, precipitationProbability: 70),
                DailyItem(label: "周五", weekday: "周五", isToday: false, weatherCode: 2,
                          low: 3, high: 12, precipitationProbability: 10)
            ]
        )
    }
}

/// Timeline 提供者：每 30 分钟刷新一次。
struct WeatherWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WeatherWidgetEntry {
        .placeholder()
    }

    func snapshot(for configuration: WeatherWidgetConfigurationIntent,
                  in context: Context) async -> WeatherWidgetEntry {
        if context.isPreview {
            return .placeholder()
        }
        return await WidgetWeatherFetcher.fetchEntry(
            configuredToken: configuration.caiyunToken,
            configuredSeniverseKey: configuration.seniverseKey)
    }

    func timeline(for configuration: WeatherWidgetConfigurationIntent,
                  in context: Context) async -> Timeline<WeatherWidgetEntry> {
        let entry = await WidgetWeatherFetcher.fetchEntry(
            configuredToken: configuration.caiyunToken,
            configuredSeniverseKey: configuration.seniverseKey)
        // 成功 30 分钟后刷新；失败（横线）5 分钟后重试，
        // 别让一次网络抖动把小组件晾半小时（build-87 da 实测）。
        let minutes = entry.temperature == nil ? 5 : 30
        let next = Calendar.current.date(byAdding: .minute, value: minutes, to: Date())
            ?? Date().addingTimeInterval(Double(minutes) * 60)
        return Timeline(entries: [entry], policy: .after(next))
    }
}

/// 小组件数据源跟随主 App 设置切换彩云/心知（da 2026-12-29 定版），
/// 选哪个调哪个，不混源。Key 两条通道，任一有值即可：
/// 1. 「编辑小组件」里填的（系统存小组件配置，不依赖 App Group，
///    自签剥离 entitlements 也能读——da 实测共享区不通后加的兜底）；
/// 2. App Group 共享区（主 App 设置里填、同步过来，只存本机）。
/// 城市从 App Group 共享区读主 App 当前城市，读不到回退默认巴州区。
enum WidgetWeatherFetcher {
    static func fetchEntry(configuredToken: String? = nil,
                           configuredSeniverseKey: String? = nil) async -> WeatherWidgetEntry {
        let place = SharedPlaceStore.load()
        if SharedPlaceStore.loadDataSource() == .seniverse {
            return await fetchSeniverseEntry(place: place,
                                             configuredKey: configuredSeniverseKey)
        }
        // 粘贴的 Token 可能带首尾/中间空白，全部去掉再用。
        let configured = configuredToken?
            .components(separatedBy: .whitespacesAndNewlines).joined()
        let token = (configured?.isEmpty == false ? configured : nil)
            ?? SharedPlaceStore.loadCaiyunToken()
        guard let token else {
            return WeatherWidgetEntry(
                date: Date(), placeName: place.name,
                temperature: nil, weatherCode: nil, isDay: true,
                high: nil, low: nil, precipitationProbability: nil,
                hourly: [], rainHourly: [], usAQI: nil,
                needsToken: true
            )
        }
        guard let response = await fetchCaiyun(place: place, token: token),
              response.status == "ok" else {
            return WeatherWidgetEntry(
                date: Date(), placeName: place.name,
                temperature: nil, weatherCode: nil, isDay: true,
                high: nil, low: nil, precipitationProbability: nil,
                hourly: [], rainHourly: [], usAQI: nil
            )
        }
        let timeZone = TimeZone.current
        let body = response.result
        let rt = body?.realtime
        let code = CaiyunSkycon.weatherCode(rt?.skycon)
        let usAQI = rt?.airQuality?.aqi?.usa ?? rt?.airQuality?.aqi?.chn
        let hourly = hourlyItems(from: response, timeZone: timeZone)
        let rain = rainItems(from: response, timeZone: timeZone)
        // 背景场景：雾霾（skycon HAZE 或 US AQI≥101）切灰调，
        // 未来几小时明显降水提前切雨/雪，其余跟随当前状况。
        let sceneCode = WeatherSceneResolver.effectiveCode(
            currentCode: code,
            upcomingCodes: hourly.map(\.weatherCode),
            upcomingProbabilities: hourly.map(\.precipitationProbability),
            upcomingTemperatures: hourly.map(\.temperature),
            usAQI: usAQI)
        return WeatherWidgetEntry(
            date: Date(),
            placeName: place.name,
            temperature: rt?.temperature,
            weatherCode: code,
            isDay: !CaiyunSkycon.isNight(rt?.skycon),
            high: body?.daily?.temperature?.first?.max,
            low: body?.daily?.temperature?.first?.min,
            precipitationProbability: body?.daily?.precipitation?.first?.probability
                .map { $0 <= 1 ? $0 * 100 : $0 },
            hourly: hourly,
            rainHourly: rain,
            usAQI: usAQI,
            sceneCode: sceneCode,
            windSpeed: rt?.wind?.speed,
            sunrise: body?.daily?.astro?.first?.sunrise?.time,
            sunset: body?.daily?.astro?.first?.sunset?.time,
            daily: dailyItems(from: response, timeZone: timeZone)
        )
    }

    private static func fetchCaiyun(place: Place, token: String) async -> WidgetCaiyunResponse? {
        var components = URLComponents(
            string: "https://api.caiyunapp.com/v2.6/\(token)/\(place.longitude),\(place.latitude)/weather")
        components?.queryItems = [
            URLQueryItem(name: "alert", value: "false"),
            URLQueryItem(name: "dailysteps", value: "10"),
            URLQueryItem(name: "hourlysteps", value: "48"),
            URLQueryItem(name: "unit", value: "metric:v2"),
            URLQueryItem(name: "lang", value: "zh_CN")
        ]
        guard let url = components?.url else { return nil }
        // 重试 3 次：小组件进程刚被唤醒时网络可能还没就绪，
        // 一次失败就显示横线太脆（build-87 da 实测没数据）。
        for attempt in 0..<3 {
            if attempt > 0 {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            request.cachePolicy = .reloadIgnoringLocalCacheData
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false,
                  let decoded = try? JSONDecoder().decode(WidgetCaiyunResponse.self, from: data),
                  decoded.status == "ok"
            else { continue }
            return decoded
        }
        return nil
    }

    /// 未来 5 小时（下一整点起）+ 日落/日出格按时刻插入，最多 6 列。
    private static func hourlyItems(from response: WidgetCaiyunResponse,
                                    timeZone: TimeZone) -> [WeatherWidgetEntry.HourlyItem] {
        guard let hourly = response.result?.hourly,
              let temps = hourly.temperature else { return [] }
        let now = Date()
        func map<T>(_ items: [T]?, _ key: (T) -> String?) -> [String: T] {
            var dict: [String: T] = [:]
            for item in items ?? [] {
                if let raw = key(item), raw.count >= 13 {
                    dict[String(raw.prefix(13))] = item
                }
            }
            return dict
        }
        let skycons = map(hourly.skycon) { $0.datetime }
        let precips = map(hourly.precipitation) { $0.datetime }
        var items: [(date: Date, item: WeatherWidgetEntry.HourlyItem)] = []
        for temp in temps {
            guard items.count < 5,
                  let raw = temp.datetime,
                  let date = APIDate.parse(String(raw.prefix(16)), timeZone: timeZone),
                  date > now else { continue }
            let key = String(raw.prefix(13))
            items.append((date, WeatherWidgetEntry.HourlyItem(
                label: APIDate.hourLabel(date, timeZone: timeZone),
                temperature: temp.value,
                weatherCode: CaiyunSkycon.weatherCode(skycons[key]?.value),
                isDay: !CaiyunSkycon.isNight(skycons[key]?.value),
                precipitationProbability: precips[key]?.probability
                    .map { $0 <= 1 ? $0 * 100 : $0 }
            )))
        }
        // 日落格：今日日落未到用日落，已过用次日日出，未来 6 小时内才插入。
        let daily = response.result?.daily
        let candidates: [(date: String?, time: String?, isSunset: Bool)] = [
            (daily?.astro?.first?.date, daily?.astro?.first?.sunset?.time, true),
            ((daily?.astro?.count ?? 0) > 1 ? daily?.astro?[1].date : nil,
             (daily?.astro?.count ?? 0) > 1 ? daily?.astro?[1].sunrise?.time : nil, false)
        ]
        for candidate in candidates {
            guard let day = candidate.date, let time = candidate.time,
                  let sunDate = APIDate.parse("\(String(day.prefix(10)))T\(time)",
                                              timeZone: timeZone),
                  sunDate > now,
                  sunDate.timeIntervalSince(now) <= 6 * 3600 else { continue }
            let hourKey = String("\(String(day.prefix(10)))T\(time)".prefix(13))
            let temperature = temps.first {
                ($0.datetime ?? "").hasPrefix(hourKey)
            }?.value
            items.append((sunDate, WeatherWidgetEntry.HourlyItem(
                label: time,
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

    /// 未来 12 小时降水（锁屏/提示文案用）。
    private static func rainItems(from response: WidgetCaiyunResponse,
                                  timeZone: TimeZone) -> [WeatherWidgetEntry.RainItem] {
        guard let hourly = response.result?.hourly,
              let precips = hourly.precipitation else { return [] }
        let skycons = Dictionary(
            (hourly.skycon ?? []).compactMap { item -> (String, String?)? in
                guard let raw = item.datetime, raw.count >= 13 else { return nil }
                return (String(raw.prefix(13)), item.value)
            }, uniquingKeysWith: { first, _ in first })
        let now = Date()
        var items: [WeatherWidgetEntry.RainItem] = []
        for precip in precips {
            guard items.count < 12,
                  let raw = precip.datetime,
                  let date = APIDate.parse(String(raw.prefix(16)), timeZone: timeZone),
                  date > now.addingTimeInterval(-3600) else { continue }
            items.append(WeatherWidgetEntry.RainItem(
                label: items.isEmpty ? "现在" : APIDate.hourLabel(date, timeZone: timeZone),
                precipitation: precip.value,
                probability: precip.probability.map { $0 <= 1 ? $0 * 100 : $0 },
                weatherCode: CaiyunSkycon.weatherCode(skycons[String(raw.prefix(13))] ?? nil)
            ))
        }
        return items
    }

    /// 今天起 5 日预报（大尺寸温度条）。
    private static func dailyItems(from response: WidgetCaiyunResponse,
                                   timeZone: TimeZone) -> [WeatherWidgetEntry.DailyItem] {
        guard let daily = response.result?.daily,
              let temps = daily.temperature else { return [] }
        func byDate<T>(_ items: [T]?, _ key: (T) -> String?) -> [String: T] {
            var dict: [String: T] = [:]
            for item in items ?? [] {
                if let raw = key(item), raw.count >= 10 {
                    dict[String(raw.prefix(10))] = item
                }
            }
            return dict
        }
        let skycons = byDate(daily.skycon) { $0.date }
        let precips = byDate(daily.precipitation) { $0.date }
        return temps.prefix(5).enumerated().compactMap { index, temp in
            guard let raw = temp.date,
                  let date = APIDate.parse(String(raw.prefix(10)), timeZone: timeZone)
            else { return nil }
            let day = String(raw.prefix(10))
            return WeatherWidgetEntry.DailyItem(
                label: APIDate.weekdayLabel(date, timeZone: timeZone, isToday: index == 0),
                weekday: APIDate.weekdayLabel(date, timeZone: timeZone, isToday: false),
                isToday: index == 0,
                weatherCode: CaiyunSkycon.weatherCode(
                    index == 0 ? (skycons[day]?.nightValue ?? skycons[day]?.value)
                               : (skycons[day]?.dayValue ?? skycons[day]?.value)),
                low: temp.min,
                high: temp.max,
                precipitationProbability: precips[day]?.probability
                    .map { $0 <= 1 ? $0 * 100 : $0 }
            )
        }
    }
}

// MARK: - 彩云响应（小组件只取需要的字段）

private struct WidgetCaiyunResponse: Decodable {
    var status: String?
    var result: ResultBody?
    struct ResultBody: Decodable {
        var realtime: Realtime?
        var hourly: Hourly?
        var daily: Daily?
    }
    struct Wind: Decodable { var speed: Double?; var direction: Double? }
    struct Realtime: Decodable {
        var temperature: Double?
        var skycon: String?
        var wind: Wind?
        var airQuality: AirQuality?
        enum CodingKeys: String, CodingKey {
            case temperature, skycon, wind
            case airQuality = "air_quality"
        }
        struct AirQuality: Decodable {
            var aqi: AQI?
            struct AQI: Decodable { var chn: Double?; var usa: Double? }
        }
    }
    struct Hourly: Decodable {
        var temperature: [Value]?
        var skycon: [SkyconValue]?
        var precipitation: [PrecipitationValue]?
        struct Value: Decodable { var datetime: String?; var value: Double? }
        struct SkyconValue: Decodable { var datetime: String?; var value: String? }
        struct PrecipitationValue: Decodable {
            var datetime: String?; var value: Double?; var probability: Double?
        }
    }
    struct Daily: Decodable {
        var temperature: [Temperature]?
        var skycon: [Skycon]?
        var precipitation: [Precipitation]?
        var astro: [Astro]?
    }
    struct Temperature: Decodable { var date: String?; var max: Double?; var min: Double? }
    struct Skycon: Decodable {
        var date: String?
        var value: String?
        /// 白天时段（08–20时）状况，未来几天图标按白天实际天气。
        var dayValue: String?
        /// 夜间时段（20–次日08时）状况，今天行夜间图标用。
        var nightValue: String?
        enum CodingKeys: String, CodingKey {
            case date, value
            case dayValue = "08h_20h"
            case nightValue = "20h_32h"
        }
    }
    struct Precipitation: Decodable { var date: String?; var probability: Double? }
    struct Astro: Decodable {
        var date: String?
        var sunrise: SunTime?
        var sunset: SunTime?
        struct SunTime: Decodable { var time: String? }
    }
}

// MARK: - 心知小组件（数据源切换到心知时）

extension WidgetWeatherFetcher {
    /// 心知版小组件：实况 + 逐日 + 逐小时（免费用户无逐小时则留空）。
    /// Key 通道同彩云：编辑小组件里填的优先，其次 App Group 共享区。
    static func fetchSeniverseEntry(place: Place,
                                    configuredKey: String?) async -> WeatherWidgetEntry {
        let configured = configuredKey?
            .components(separatedBy: .whitespacesAndNewlines).joined()
        let key = (configured?.isEmpty == false ? configured : nil)
            ?? SharedPlaceStore.loadSeniverseKey()
        func emptyEntry(needsKey: Bool) -> WeatherWidgetEntry {
            WeatherWidgetEntry(
                date: Date(), placeName: place.name,
                temperature: nil, weatherCode: nil, isDay: true,
                high: nil, low: nil, precipitationProbability: nil,
                hourly: [], rainHourly: [], usAQI: nil,
                needsToken: needsKey)
        }
        guard let key else { return emptyEntry(needsKey: true) }

        func url(path: String, extra: [URLQueryItem] = []) -> URL? {
            var components = URLComponents(string: "https://api.seniverse.com/v3/\(path)")
            components?.queryItems = [
                URLQueryItem(name: "key", value: key),
                URLQueryItem(name: "location",
                             value: "\(place.latitude):\(place.longitude)"),
                URLQueryItem(name: "language", value: "zh-Hans"),
                URLQueryItem(name: "unit", value: "c")
            ] + extra
            return components?.url
        }
        func fetch<T: Decodable>(_ type: T.Type, path: String,
                                 extra: [URLQueryItem] = []) async -> T? {
            guard let url = url(path: path, extra: extra) else { return nil }
            for attempt in 0..<3 {
                if attempt > 0 {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                }
                var request = URLRequest(url: url)
                request.timeoutInterval = 15
                request.cachePolicy = .reloadIgnoringLocalCacheData
                guard let (data, response) = try? await URLSession.shared.data(for: request),
                      (response as? HTTPURLResponse)
                        .map({ (200..<300).contains($0.statusCode) }) ?? false,
                      let decoded = try? JSONDecoder().decode(T.self, from: data)
                else { continue }
                return decoded
            }
            return nil
        }

        async let nowTask = fetch(WidgetSeniverseNow.self, path: "weather/now.json")
        async let dailyTask = fetch(WidgetSeniverseDaily.self, path: "weather/daily.json",
                                    extra: [URLQueryItem(name: "start", value: "0"),
                                            URLQueryItem(name: "days", value: "15")])
        async let hourlyTask = fetch(WidgetSeniverseHourly.self, path: "weather/hourly.json",
                                     extra: [URLQueryItem(name: "start", value: "0"),
                                             URLQueryItem(name: "hours", value: "72")])
        let now = await nowTask
        var daily = await dailyTask
        if (daily?.results?.first?.daily ?? []).isEmpty {
            daily = await fetch(WidgetSeniverseDaily.self, path: "weather/daily.json",
                                extra: [URLQueryItem(name: "start", value: "0"),
                                        URLQueryItem(name: "days", value: "3")])
        }
        var hourly = await hourlyTask
        if (hourly?.results?.first?.hourly ?? []).isEmpty {
            hourly = await fetch(WidgetSeniverseHourly.self, path: "weather/hourly.json",
                                 extra: [URLQueryItem(name: "start", value: "0"),
                                         URLQueryItem(name: "hours", value: "24")])
        }
        guard let item = now?.results?.first?.now else {
            return emptyEntry(needsKey: false)
        }

        let timeZone = TimeZone.current
        let dailyItems = daily?.results?.first?.daily ?? []
        let today = dailyItems.first
        let code = SeniverseCode.weatherCode(item.code)
        let hour = Calendar.current.component(.hour, from: Date())
        let isDay: Bool = {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = timeZone
            formatter.dateFormat = "HH:mm"
            let nowText = formatter.string(from: Date())
            if let sunrise = today?.sunrise, let sunset = today?.sunset,
               !sunrise.isEmpty, !sunset.isEmpty {
                return nowText >= sunrise && nowText < sunset
            }
            return (7..<19).contains(hour)
        }()

        // 未来 5 小时 + 日落/日出格（同彩云版排版）。
        let nowDate = Date()
        var hourlyItems: [(date: Date, item: WeatherWidgetEntry.HourlyItem)] = []
        var rainItems: [WeatherWidgetEntry.RainItem] = []
        for entry in hourly?.results?.first?.hourly ?? [] {
            guard let raw = entry.time,
                  let date = APIDate.parse(String(raw.prefix(16)), timeZone: timeZone)
            else { continue }
            if hourlyItems.count < 5, date > nowDate {
                hourlyItems.append((date, WeatherWidgetEntry.HourlyItem(
                    label: APIDate.hourLabel(date, timeZone: timeZone),
                    temperature: entry.temperature?.value,
                    weatherCode: SeniverseCode.weatherCode(entry.code),
                    isDay: (7..<19).contains(
                        Calendar.current.component(.hour, from: date)),
                    precipitationProbability: nil)))
            }
            if rainItems.count < 12, date > nowDate.addingTimeInterval(-3600) {
                rainItems.append(WeatherWidgetEntry.RainItem(
                    label: rainItems.isEmpty
                        ? "现在" : APIDate.hourLabel(date, timeZone: timeZone),
                    precipitation: entry.rainfall?.value ?? entry.precipitation?.value,
                    probability: nil,
                    weatherCode: SeniverseCode.weatherCode(entry.code)))
            }
        }
        let sunCandidates: [(day: String?, time: String?, isSunset: Bool)] = [
            (today?.date, today?.sunset, true),
            (dailyItems.count > 1 ? dailyItems[1].date : nil,
             dailyItems.count > 1 ? dailyItems[1].sunrise : nil, false)
        ]
        for candidate in sunCandidates {
            guard let day = candidate.day, let time = candidate.time,
                  let sunDate = APIDate.parse("\(day)T\(time)", timeZone: timeZone),
                  sunDate > nowDate,
                  sunDate.timeIntervalSince(nowDate) <= 6 * 3600 else { continue }
            hourlyItems.append((sunDate, WeatherWidgetEntry.HourlyItem(
                label: time, temperature: nil, weatherCode: nil,
                isDay: candidate.isSunset,
                isSunset: candidate.isSunset,
                isSunrise: !candidate.isSunset)))
            break
        }
        let sortedHourly = hourlyItems.sorted { $0.date < $1.date }
            .prefix(6).map(\.item)
        let sceneCode = WeatherSceneResolver.effectiveCode(
            currentCode: code,
            upcomingCodes: sortedHourly.map(\.weatherCode),
            upcomingProbabilities: sortedHourly.map(\.precipitationProbability),
            upcomingTemperatures: sortedHourly.map(\.temperature),
            usAQI: nil)
        let dailyWidgetItems = dailyItems.prefix(5).enumerated().compactMap {
            index, day -> WeatherWidgetEntry.DailyItem? in
            guard let dateText = day.date,
                  let date = APIDate.parse(dateText, timeZone: timeZone)
            else { return nil }
            return WeatherWidgetEntry.DailyItem(
                label: APIDate.weekdayLabel(date, timeZone: timeZone,
                                            isToday: index == 0),
                weekday: APIDate.weekdayLabel(date, timeZone: timeZone,
                                              isToday: false),
                isToday: index == 0,
                weatherCode: SeniverseCode.weatherCode(
                    index == 0 ? (day.codeNight ?? day.codeDay) : day.codeDay),
                low: day.low?.value,
                high: day.high?.value,
                precipitationProbability: day.precip?.value.map {
                    $0 <= 1 ? $0 * 100 : $0
                })
        }
        return WeatherWidgetEntry(
            date: Date(),
            placeName: place.name,
            temperature: item.temperature?.value,
            weatherCode: code,
            isDay: isDay,
            high: today?.high?.value,
            low: today?.low?.value,
            precipitationProbability: today?.precip?.value.map {
                $0 <= 1 ? $0 * 100 : $0
            },
            hourly: sortedHourly,
            rainHourly: rainItems,
            usAQI: nil,
            sceneCode: sceneCode,
            windSpeed: item.windSpeed?.value,
            sunrise: today?.sunrise,
            sunset: today?.sunset,
            daily: dailyWidgetItems
        )
    }
}

/// 心知数值字段可能是字符串也可能是数字。
private struct WidgetFlexDouble: Decodable {
    var value: Double?
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Double.self) {
            value = number
        } else if let text = try? container.decode(String.self) {
            value = Double(text)
        } else {
            value = nil
        }
    }
}

private struct WidgetSeniverseNow: Decodable {
    var results: [Result]?
    struct Result: Decodable { var now: Now? }
    struct Now: Decodable {
        var code: String?
        var temperature: WidgetFlexDouble?
        var windSpeed: WidgetFlexDouble?
        enum CodingKeys: String, CodingKey {
            case code, temperature
            case windSpeed = "wind_speed"
        }
    }
}

private struct WidgetSeniverseDaily: Decodable {
    var results: [Result]?
    struct Result: Decodable { var daily: [Day]? }
    struct Day: Decodable {
        var date: String?
        var codeDay: String?
        var codeNight: String?
        var high: WidgetFlexDouble?
        var low: WidgetFlexDouble?
        var precip: WidgetFlexDouble?
        var sunrise: String?
        var sunset: String?
        enum CodingKeys: String, CodingKey {
            case date, high, low, precip, sunrise, sunset
            case codeDay = "code_day"
            case codeNight = "code_night"
        }
    }
}

private struct WidgetSeniverseHourly: Decodable {
    var results: [Result]?
    struct Result: Decodable { var hourly: [Hour]? }
    struct Hour: Decodable {
        var time: String?
        var code: String?
        var temperature: WidgetFlexDouble?
        var rainfall: WidgetFlexDouble?
        var precipitation: WidgetFlexDouble?
    }
}
