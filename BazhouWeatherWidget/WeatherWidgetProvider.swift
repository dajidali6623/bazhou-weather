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
    var isCurrentLocation: Bool = false
    var sourceTitle: String? = nil
    var isFailed: Bool = false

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
        return "更新 \(formatter.string(from: date))" + (sourceTitle.map { " · \($0)" } ?? "")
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
        // snapshot 不拉网络，避免与 timeline 背靠背双倍请求。
        if let snapshot = SharedPlaceStore.loadSnapshot() {
            return WidgetWeatherFetcher.snapshotEntry(snapshot)
        }
        return .placeholder()
    }

    func timeline(for configuration: WeatherWidgetConfigurationIntent,
                  in context: Context) async -> Timeline<WeatherWidgetEntry> {
        let entry = await WidgetWeatherFetcher.fetchEntry(
            configuredKey: configuration.caiyunToken,
            configuredSource: configuration.dataSource.source)
        // 成功 30 分钟后刷新；失败（横线）5 分钟后重试，
        // 别让一次网络抖动把小组件晾半小时（build-87 da 实测）。
        let minutes = entry.temperature == nil ? 5 : 20
        let next = Calendar.current.date(byAdding: .minute, value: minutes, to: Date())
            ?? Date().addingTimeInterval(Double(minutes) * 60)
        return Timeline(entries: [entry], policy: .after(next))
    }
}

/// 小组件数据源跟随主 App 设置切换彩云/腾讯/高德（da 2026-12-29 定版，心知已去掉），
/// 选哪个调哪个，不混源。「编辑小组件」里只填当前源的那一个 Key，
/// 不再三个源各填一个（da 2026-12-29 纠正）。
/// Key 两条通道：
/// 1. App Group 共享区（主 App 设置里填、同步过来，只存本机）优先——
///    切换数据源时共享区里就是新源的 Key，不会误用编辑里留着的旧源 Key；
/// 2. 「编辑小组件」里填的当前源 Key（系统存小组件配置，不依赖
///    App Group，自签剥离 entitlements 也能读——共享区不通时的兜底；
///    切换数据源后要把这里换成新源的 Key）。
/// 城市从 App Group 共享区读主 App 当前城市，读不到回退默认巴州区。
enum WidgetWeatherFetcher {
    static func fetchEntry(configuredKey: String? = nil,
                           configuredSource: WeatherDataSource? = nil) async -> WeatherWidgetEntry {
        // 数据源判定：共享区（主 App 写）> 编辑小组件里选的 > 彩云。
        // 共享区不通时绝不默认彩云冒充主 App 的源。
        let sharedSource = SharedPlaceStore.loadDataSourceIfPresent()
        let source = sharedSource ?? configuredSource ?? .caiyun
        // 优先用主 App 同一份快照（50 分钟内、同源）：温度/状况与首页完全一致。
        if let snapshot = SharedPlaceStore.loadSnapshot(),
           snapshot.sourceRaw == source.rawValue,
           snapshot.place.favoriteKey == SharedPlaceStore.load().favoriteKey,
           Date().timeIntervalSince(snapshot.fetchedAt) <= 50 * 60 {
            return snapshotEntry(snapshot)
        }
        let place = SharedPlaceStore.loadSnapshot()?.place ?? SharedPlaceStore.load()
        let fetched: WeatherWidgetEntry
        switch source {
        case .tencent:
            fetched = await fetchTencentEntry(place: place,
                                              configuredKey: configuredKey)
        case .amap:
            fetched = await fetchAmapEntry(place: place,
                                           configuredKey: configuredKey)
        case .caiyun:
            fetched = await fetchCaiyunEntry(place: place,
                                             configuredKey: configuredKey)
        }
        var entry = fetched
        entry.isCurrentLocation = place.isCurrentLocation
        entry.sourceTitle = source.shortTitle
        if entry.temperature == nil {
            entry.isFailed = !entry.needsToken
            // 自己查失败时回退主 App 快照（6 小时内同源），不显示横线/假数据。
            if let snapshot = SharedPlaceStore.loadSnapshot(),
               snapshot.sourceRaw == source.rawValue,
           snapshot.place.favoriteKey == SharedPlaceStore.load().favoriteKey,
               Date().timeIntervalSince(snapshot.fetchedAt) <= 6 * 3600 {
                return snapshotEntry(snapshot)
            }
        }
        return entry
    }

    static func snapshotEntry(_ snapshot: SharedWeatherSnapshot) -> WeatherWidgetEntry {
        WeatherWidgetEntry(
            date: snapshot.fetchedAt,
            placeName: snapshot.place.name,
            temperature: snapshot.temperature,
            weatherCode: snapshot.weatherCode,
            isDay: snapshot.isDay,
            high: snapshot.high, low: snapshot.low,
            precipitationProbability: snapshot.precipitationProbability,
            hourly: snapshot.hourly.map {
                .init(label: $0.label, temperature: $0.temperature,
                      weatherCode: $0.weatherCode, isDay: $0.isDay,
                      precipitationProbability: $0.precipitationProbability,
                      isSunset: $0.isSunset, isSunrise: $0.isSunrise)
            },
            rainHourly: [],
            usAQI: snapshot.usAQI,
            sceneCode: snapshot.weatherCode,
            windSpeed: snapshot.windSpeed,
            sunrise: snapshot.sunrise, sunset: snapshot.sunset,
            daily: snapshot.daily.map {
                .init(label: $0.label, weekday: $0.weekday, isToday: $0.isToday,
                      weatherCode: $0.weatherCode, low: $0.low, high: $0.high,
                      precipitationProbability: $0.precipitationProbability)
            },
            isCurrentLocation: snapshot.place.isCurrentLocation,
            sourceTitle: WeatherDataSource(rawValue: snapshot.sourceRaw)?.shortTitle)
    }

    private static func fetchCaiyunEntry(place: Place,
                                         configuredKey: String?) async -> WeatherWidgetEntry {
        // 粘贴的 Token 可能带首尾/中间空白，全部去掉再用。
        let configured = configuredKey?
            .components(separatedBy: .whitespacesAndNewlines).joined()
        let token = SharedPlaceStore.loadCaiyunToken()
            ?? (configured?.isEmpty == false ? configured : nil)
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
        let usAQI = rt?.airQuality?.aqi?.usa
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
        for attempt in 0..<2 {
            if attempt > 0 {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
            var request = URLRequest(url: url)
            request.timeoutInterval = 8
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

// MARK: - 腾讯小组件（数据源切换到腾讯时）

extension WidgetWeatherFetcher {
    /// 腾讯版小组件：实况（带空气质量）+ 未来 7 天 + 未来 24 小时。
    /// Key 通道同彩云：共享区同步的腾讯 Key 优先，
    /// 编辑小组件里填的当前源 Key 兜底。
    static func fetchTencentEntry(place: Place,
                                  configuredKey: String?) async -> WeatherWidgetEntry {
        let configured = configuredKey?
            .components(separatedBy: .whitespacesAndNewlines).joined()
        let key = SharedPlaceStore.loadTencentKey()
            ?? (configured?.isEmpty == false ? configured : nil)
        func emptyEntry(needsKey: Bool) -> WeatherWidgetEntry {
            WeatherWidgetEntry(
                date: Date(), placeName: place.name,
                temperature: nil, weatherCode: nil, isDay: true,
                high: nil, low: nil, precipitationProbability: nil,
                hourly: [], rainHourly: [], usAQI: nil,
                needsToken: needsKey)
        }
        guard let key else { return emptyEntry(needsKey: true) }

        func fetch(type: String,
                   extra: [URLQueryItem] = []) async -> WidgetTencentResponse? {
            var components = URLComponents(
                string: "https://apis.map.qq.com/ws/weather/v1/")
            components?.queryItems = [
                URLQueryItem(name: "key", value: key),
                URLQueryItem(name: "location",
                             value: "\(place.latitude),\(place.longitude)"),
                URLQueryItem(name: "type", value: type),
                URLQueryItem(name: "output", value: "json")
            ] + extra
            guard let url = components?.url else { return nil }
            for attempt in 0..<2 {
                if attempt > 0 {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                }
                var request = URLRequest(url: url)
                request.timeoutInterval = 8
                request.cachePolicy = .reloadIgnoringLocalCacheData
                // 串行限速闸：不并发打腾讯（每秒请求量上限）。
                await TencentRequestGate.shared.acquire()
                let result = try? await URLSession.shared.data(for: request)
                await TencentRequestGate.shared.release()
                guard let (data, response) = result,
                      (response as? HTTPURLResponse)
                        .map({ (200..<300).contains($0.statusCode) }) ?? false,
                      let decoded = try? JSONDecoder().decode(
                        WidgetTencentResponse.self, from: data),
                      decoded.status == 0
                else { continue }
                return decoded
            }
            return nil
        }

        // 串行请求，不要并发打腾讯（每秒请求量上限）。
        let now = await fetch(type: "now",
                              extra: [URLQueryItem(name: "added_fields",
                                                   value: "air")])
        let future = await fetch(type: "future",
                                 extra: [URLQueryItem(name: "get_md",
                                                      value: "1")])
        let hours = await fetch(type: "hours")
        guard let info = now?.result?.realtime?.first?.infos else {
            return emptyEntry(needsKey: false)
        }

        let timeZone = TimeZone.current
        let dailyItems = future?.result?.forecast?.first?.infos ?? []
        let today = dailyItems.first
        let code = TencentWeather.weatherCode(info.weather)
        let hour = Calendar.current.component(.hour, from: Date())
        let isDay = (7..<19).contains(hour)
        let air = now?.result?.realtime?.first?.air
        let usAQI = USAQI.fromPM(pm25: air?.pm25?.value,
                                 pm10: air?.pm10?.value)

        // 未来 5 小时（下一整点起）；腾讯不给日出/日落，不插日落格。
        let nowDate = Date()
        var hourlyItems: [WeatherWidgetEntry.HourlyItem] = []
        var rainItems: [WeatherWidgetEntry.RainItem] = []
        for entry in hours?.result?.forecastHours?.first?.infos ?? [] {
            guard let raw = entry.hour,
                  let date = APIDate.parse(
                    String(raw.prefix(16)).replacingOccurrences(
                        of: " ", with: "T"),
                    timeZone: timeZone)
            else { continue }
            if hourlyItems.count < 5, date > nowDate {
                hourlyItems.append(WeatherWidgetEntry.HourlyItem(
                    label: APIDate.hourLabel(date, timeZone: timeZone),
                    temperature: entry.info?.temperature?.value,
                    weatherCode: TencentWeather.weatherCode(
                        entry.info?.weather),
                    isDay: (7..<19).contains(
                        Calendar.current.component(.hour, from: date)),
                    precipitationProbability: nil))
            }
            if rainItems.count < 12, date > nowDate.addingTimeInterval(-3600) {
                rainItems.append(WeatherWidgetEntry.RainItem(
                    label: rainItems.isEmpty
                        ? "现在" : APIDate.hourLabel(date, timeZone: timeZone),
                    precipitation: nil,
                    probability: nil,
                    weatherCode: TencentWeather.weatherCode(
                        entry.info?.weather)))
            }
        }
        let sceneCode = WeatherSceneResolver.effectiveCode(
            currentCode: code,
            upcomingCodes: hourlyItems.map(\.weatherCode),
            upcomingProbabilities: hourlyItems.map(\.precipitationProbability),
            upcomingTemperatures: hourlyItems.map(\.temperature),
            usAQI: usAQI)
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
                weatherCode: TencentWeather.weatherCode(
                    index == 0 ? (day.night?.weather ?? day.day?.weather)
                               : day.day?.weather),
                low: [day.day?.temperature?.value,
                      day.night?.temperature?.value].compactMap { $0 }.min(),
                high: [day.day?.temperature?.value,
                       day.night?.temperature?.value].compactMap { $0 }.max(),
                precipitationProbability: nil)
        }
        return WeatherWidgetEntry(
            date: Date(),
            placeName: place.name,
            temperature: info.temperature?.value,
            weatherCode: code,
            isDay: isDay,
            high: [today?.day?.temperature?.value,
                   today?.night?.temperature?.value].compactMap { $0 }.max(),
            low: [today?.day?.temperature?.value,
                  today?.night?.temperature?.value].compactMap { $0 }.min(),
            precipitationProbability: nil,
            hourly: hourlyItems,
            rainHourly: rainItems,
            usAQI: usAQI,
            sceneCode: sceneCode,
            windSpeed: TencentWeather.windSpeedKmh(
                info.windPowerV2 ?? info.windPower),
            sunrise: nil,
            sunset: nil,
            daily: dailyWidgetItems
        )
    }
}

/// 腾讯数值字段可能是字符串也可能是数字。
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

private struct WidgetTencentResponse: Decodable {
    var status: Int?
    var result: ResultBody?
    struct ResultBody: Decodable {
        var realtime: [Realtime]?
        var forecast: [Forecast]?
        var forecastHours: [ForecastHours]?
        enum CodingKeys: String, CodingKey {
            case realtime, forecast
            case forecastHours = "forecast_hours"
        }
    }
    struct Realtime: Decodable {
        var infos: Info?
        var air: Air?
        struct Info: Decodable {
            var weather: String?
            var temperature: WidgetFlexDouble?
            var windPower: String?
            var windPowerV2: String?
            enum CodingKeys: String, CodingKey {
                case weather, temperature
                case windPower = "wind_power"
                case windPowerV2 = "wind_power_v2"
            }
        }
        struct Air: Decodable {
            var pm10: WidgetFlexDouble?
            var pm25: WidgetFlexDouble?
        }
    }
    struct Forecast: Decodable {
        var infos: [Day]?
        struct Day: Decodable {
            var date: String?
            var day: Period?
            var night: Period?
            struct Period: Decodable {
                var weather: String?
                var temperature: WidgetFlexDouble?
            }
        }
    }
    struct ForecastHours: Decodable {
        var infos: [Hour]?
        struct Hour: Decodable {
            var hour: String?
            var info: Info?
            struct Info: Decodable {
                var weather: String?
                var temperature: WidgetFlexDouble?
            }
        }
    }
}

// MARK: - 高德小组件（数据源切换到高德时）

extension WidgetWeatherFetcher {
    /// 高德版小组件：逆地理编码拿 adcode，再实况 + 未来 4 天。
    /// 高德没有逐小时，逐小时行留空；Key 通道同彩云。
    static func fetchAmapEntry(place: Place,
                               configuredKey: String?) async -> WeatherWidgetEntry {
        let configured = configuredKey?
            .components(separatedBy: .whitespacesAndNewlines).joined()
        let key = SharedPlaceStore.loadAmapKey()
            ?? (configured?.isEmpty == false ? configured : nil)
        func emptyEntry(needsKey: Bool) -> WeatherWidgetEntry {
            WeatherWidgetEntry(
                date: Date(), placeName: place.name,
                temperature: nil, weatherCode: nil, isDay: true,
                high: nil, low: nil, precipitationProbability: nil,
                hourly: [], rainHourly: [], usAQI: nil,
                needsToken: needsKey)
        }
        guard let key else { return emptyEntry(needsKey: true) }

        func fetch<T: Decodable>(_ type: T.Type, url: URL) async -> T? {
            for attempt in 0..<2 {
                if attempt > 0 {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                }
                var request = URLRequest(url: url)
                request.timeoutInterval = 8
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
        func url(_ base: String, _ items: [URLQueryItem]) -> URL? {
            var components = URLComponents(string: base)
            components?.queryItems = items
            return components?.url
        }

        guard let regeoURL = url("https://restapi.amap.com/v3/geocode/regeo", [
                URLQueryItem(name: "key", value: key),
                URLQueryItem(name: "location",
                             value: "\(place.longitude),\(place.latitude)"),
                URLQueryItem(name: "output", value: "JSON")]),
              let regeo = await fetch(WidgetAmapRegeo.self, url: regeoURL),
              regeo.status == "1",
              let adcode = regeo.regeocode?.addressComponent?.adcode?.value,
              !adcode.isEmpty else {
            return emptyEntry(needsKey: false)
        }
        func weatherURL(_ extensions: String) -> URL? {
            url("https://restapi.amap.com/v3/weather/weatherInfo", [
                URLQueryItem(name: "key", value: key),
                URLQueryItem(name: "city", value: adcode),
                URLQueryItem(name: "extensions", value: extensions),
                URLQueryItem(name: "output", value: "JSON")])
        }
        async let liveTask: WidgetAmapWeather? = {
            guard let liveURL = weatherURL("base") else { return nil }
            return await fetch(WidgetAmapWeather.self, url: liveURL)
        }()
        async let forecastTask: WidgetAmapWeather? = {
            guard let forecastURL = weatherURL("all") else { return nil }
            return await fetch(WidgetAmapWeather.self, url: forecastURL)
        }()
        let live = await liveTask
        let forecast = await forecastTask
        guard let item = live?.lives?.first, live?.status == "1" else {
            return emptyEntry(needsKey: false)
        }

        let timeZone = TimeZone.current
        let casts = forecast?.forecasts?.first?.casts ?? []
        let today = casts.first
        let code = TencentWeather.weatherCode(item.weather)
        let hour = Calendar.current.component(.hour, from: Date())
        let dailyWidgetItems = casts.prefix(5).enumerated().compactMap {
            index, cast -> WeatherWidgetEntry.DailyItem? in
            guard let dateText = cast.date,
                  let date = APIDate.parse(dateText, timeZone: timeZone)
            else { return nil }
            return WeatherWidgetEntry.DailyItem(
                label: APIDate.weekdayLabel(date, timeZone: timeZone,
                                            isToday: index == 0),
                weekday: APIDate.weekdayLabel(date, timeZone: timeZone,
                                              isToday: false),
                isToday: index == 0,
                weatherCode: TencentWeather.weatherCode(
                    index == 0 ? (cast.nightweather ?? cast.dayweather)
                               : cast.dayweather),
                low: [cast.daytempFloat?.value ?? cast.daytemp?.value,
                      cast.nighttempFloat?.value ?? cast.nighttemp?.value]
                    .compactMap { $0 }.min(),
                high: [cast.daytempFloat?.value ?? cast.daytemp?.value,
                       cast.nighttempFloat?.value ?? cast.nighttemp?.value]
                    .compactMap { $0 }.max(),
                precipitationProbability: nil)
        }
        return WeatherWidgetEntry(
            date: Date(),
            placeName: place.name,
            temperature: item.temperatureFloat?.value
                ?? item.temperature?.value,
            weatherCode: code,
            isDay: (7..<19).contains(hour),
            high: [today?.daytempFloat?.value ?? today?.daytemp?.value,
                   today?.nighttempFloat?.value ?? today?.nighttemp?.value]
                .compactMap { $0 }.max(),
            low: [today?.daytempFloat?.value ?? today?.daytemp?.value,
                  today?.nighttempFloat?.value ?? today?.nighttemp?.value]
                .compactMap { $0 }.min(),
            precipitationProbability: nil,
            hourly: [],
            rainHourly: [],
            usAQI: nil,
            sceneCode: code,
            windSpeed: TencentWeather.windSpeedKmh(item.windpower),
            sunrise: nil,
            sunset: nil,
            daily: dailyWidgetItems
        )
    }
}

private struct WidgetAmapRegeo: Decodable {
    var status: String?
    var regeocode: Regeocode?
    struct Regeocode: Decodable {
        var addressComponent: AddressComponent?
    }
    struct AddressComponent: Decodable {
        var adcode: WidgetFlexString?
    }
}

private struct WidgetFlexString: Decodable {
    var value: String?
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let text = try? container.decode(String.self) {
            value = text
        } else if let number = try? container.decode(Int.self) {
            value = String(number)
        } else {
            value = nil
        }
    }
}

private struct WidgetAmapWeather: Decodable {
    var status: String?
    var lives: [Live]?
    var forecasts: [Forecast]?
    struct Live: Decodable {
        var weather: String?
        var temperature: WidgetFlexDouble?
        var temperatureFloat: WidgetFlexDouble?
        var windpower: String?
        enum CodingKeys: String, CodingKey {
            case weather, temperature, windpower
            case temperatureFloat = "temperature_float"
        }
    }
    struct Forecast: Decodable {
        var casts: [Cast]?
        struct Cast: Decodable {
            var date: String?
            var dayweather: String?
            var nightweather: String?
            var daytemp: WidgetFlexDouble?
            var nighttemp: WidgetFlexDouble?
            var daytempFloat: WidgetFlexDouble?
            var nighttempFloat: WidgetFlexDouble?
            enum CodingKeys: String, CodingKey {
                case date, dayweather, nightweather, daytemp, nighttemp
                case daytempFloat = "daytemp_float"
                case nighttempFloat = "nighttemp_float"
            }
        }
    }
}
