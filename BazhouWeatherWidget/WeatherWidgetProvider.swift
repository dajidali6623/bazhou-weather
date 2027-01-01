import CryptoKit
import Foundation
import WidgetKit

/// 小组件一帧数据。温度等字段可空：请求失败时显示「—」而不是假数据。
struct WeatherWidgetEntry: TimelineEntry {
    var date: Date
    var placeName: String
    /// 定位街道名（如秦巴大道），小组件标题照晚霞显街道+箭头。
    var streetName: String? = nil
    var humidity: Double? = nil
    var temperature: Double?
    var apparentTemperature: Double? = nil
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
    /// 背景场景代码：只跟当前实际状况（未来降水/AQI 高不提前切）；
    /// nil 时背景跟随当前 weatherCode。
    var sceneCode: Int? = nil
    /// 当前风速 km/h（中尺寸右下显示），取不到为 nil。
    var windSpeed: Double? = nil
    /// 今日日出/日落 "HH:mm"（晨昏背景判定用），取不到为 nil。
    var sunrise: String? = nil
    var sunset: String? = nil
    /// 未来 5 日预报（大尺寸逐日温度条用），取不到为空。
    var daily: [DailyItem] = []
    /// 没填 Key：小组件提示长按编辑填 Key（数据源默认跟随 App，不用选）。
    var needsToken: Bool = false
    /// 显示的是回退的旧快照（抓取失败时不横线，更新行标日期+源名）。
    var isStaleFallback: Bool = false
    var isCurrentLocation: Bool = false
    var sourceTitle: String? = nil
    var isFailed: Bool = false
    /// 失败原因分类，界面据此给不同人话提示（Key 错/没填/限流/断网分开）。
    var failure: FailureKind? = nil
    /// 占位示例数据（添加小组件预览用），界面必须标「示例」，不当真天气。
    var isExample: Bool = false
    /// 视觉风格 raw：minimal / classic / classicPorcelain（编辑里选，默认跟随 App）。
    var styleRaw: String = "minimal"

    enum FailureKind {
        case missingKey        // 没填 Key
        case invalidKey        // Key 错/无权限
        case rateLimited       // 限流/额度
        case network           // 断网/超时
        case noData            // 暂无数据（无快照且抓取失败）
    }

    struct DailyItem: Identifiable {
        var id: String { label }
        var label: String
        /// 星期标签（今天也显示星期，苹果夜间小组件式）；空时回退 label。
        var weekday: String = ""
        var isToday: Bool
        /// 白天值，与主 App 逐日行一致（大号/中号白天版今天行用）。
        var weatherCode: Int?
        /// 夜间值，仅夜间版中号今天行用。
        var nightWeatherCode: Int? = nil
        var low: Double?
        var high: Double?
        var precipitationProbability: Double?
        /// yyyy-MM-dd，逐日不足 5 天补齐时按日期去重。
        var dateKey: String = ""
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

    /// 数据抓取时间「更新 HH:mm」；回退旧快照跨天时带日期，不冒充刚更新的。
    /// 无数据（请求失败且无旧快照）时不显示，避免误导。
    var updatedText: String? {
        guard temperature != nil else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = Calendar.current.isDateInToday(date)
            ? "HH:mm" : "M月d日 HH:mm"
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
        var entry = WeatherWidgetEntry(
            date: date,
            placeName: Place.bazhou.name,
            temperature: 8,
            apparentTemperature: 5,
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
        entry.isExample = true
        entry.sourceTitle = "示例"
        return entry
    }
}

/// Timeline 提供者：成功约 20 分钟刷新，断网 5 分钟重试，
/// Key 类问题等用户改配置（改完系统会 reload），不频繁空转。
struct WeatherWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WeatherWidgetEntry {
        .placeholder()
    }

    func snapshot(for configuration: WeatherWidgetConfigurationIntent,
                  in context: Context) async -> WeatherWidgetEntry {
        if context.isPreview {
            var preview = WeatherWidgetEntry.placeholder()
            preview.styleRaw = configuration.visualStyle.resolvedRaw
            return preview
        }
        // snapshot 不拉网络。快照优先：只要有温度非空的快照就展示，
        // 不再因共享区数据源对不上/超过 6 小时就横线——快照本身就是
        // 主 App（或小组件上次）成功抓到的数据，更新行标日期+源名。
        // 仅当共享区明确是另一个城市时才不用旧城市快照。
        let currentPlace = SharedPlaceStore.loadIfPresent()
        if let snapshot = SharedPlaceStore.loadSnapshot(),
           currentPlace == nil
               || snapshot.place.favoriteKey == currentPlace?.favoriteKey {
            var entry = WidgetWeatherFetcher.snapshotEntry(snapshot)
            entry.styleRaw = configuration.visualStyle.resolvedRaw
            entry.isStaleFallback =
                Date().timeIntervalSince(snapshot.fetchedAt) > 50 * 60
            return entry
        }
        let source = configuration.dataSource.source
            ?? SharedPlaceStore.loadDataSourceIfPresent()
        var entry = WeatherWidgetEntry(
            date: Date(), placeName: (currentPlace ?? .bazhou).name,
            temperature: nil, weatherCode: nil, isDay: true,
            high: nil, low: nil, precipitationProbability: nil,
            hourly: [], rainHourly: [], usAQI: nil,
            isFailed: true, failure: .noData)
        entry.sourceTitle = source?.shortTitle
        entry.styleRaw = configuration.visualStyle.resolvedRaw
        return entry
    }

    func timeline(for configuration: WeatherWidgetConfigurationIntent,
                  in context: Context) async -> Timeline<WeatherWidgetEntry> {
        var entry = await WidgetWeatherFetcher.fetchEntry(
            configuredKey: configuration.caiyunToken,
            configuredSource: configuration.dataSource.source,
            followLocation: configuration.followLocation)
        entry.styleRaw = configuration.visualStyle.resolvedRaw
        let minutes: Int
        if entry.temperature != nil {
            // 回退旧数据时早点重试抓新数据，不等满 20 分钟。
            minutes = entry.isStaleFallback ? 10 : 20
        } else {
            switch entry.failure {
            case .network, .noData, nil: minutes = 5
            case .rateLimited, .missingKey, .invalidKey: minutes = 30
            }
        }
        let next = Calendar.current.date(byAdding: .minute, value: minutes, to: Date())
            ?? Date().addingTimeInterval(Double(minutes) * 60)
        return Timeline(entries: [entry], policy: .after(next))
    }
}

/// 小组件数据源规则（da 2026-12-29：默认跟随 App，不要让他选源）：
/// - 编辑里默认「跟随 App」：优先用主 App 快照（与首页同一份），
///   其次按快照源/共享区源抓取。编辑里以前明确选过源的仍尊重，
///   但不要求选——没选也照常工作。
/// - 编辑 Key 在跟随模式下直接可用，不再因「无法确认归属」拦下：
///   先按推断的源用（快照源 → 共享区源 → Key 格式识别 → 上次
///   成功识别结果），失败再依次试其他源，哪个源认这个 Key 就用
///   哪个，并记住识别结果下次直达。共享区 Key 按槽对应源使用，
///   共享源过期/对不上时其他槽的 Key 也会兜底试。
/// - 抓取全失败时回退旧快照（不限时长，更新行标日期+源名），
///   不显示横线；只有从没成功过、又没 Key 时才提示填 Key。
/// - 小组件自己抓成功后把结果存为快照（本机+共享区），共享区
///   不通时下次失败也能回退自己上次的数据。
/// - 城市优先共享区当前城市，其次快照城市，最后默认巴州区。
enum WidgetWeatherFetcher {
    static func fetchEntry(configuredKey: String? = nil,
                           configuredSource: WeatherDataSource? = nil,
                           followLocation: Bool = true) async -> WeatherWidgetEntry {
        let sharedSource = SharedPlaceStore.loadDataSourceIfPresent()
        let sharedPlace = SharedPlaceStore.loadIfPresent()
        let snapshot = SharedPlaceStore.loadSnapshot()
        // 自动跟随当前定位：优先带街道的定位地点；关掉则用 App 里选定的城市。
        let locatedPlace = [sharedPlace, snapshot?.place]
            .compactMap { $0 }.first { $0.isCurrentLocation }
        let currentPlace = followLocation
            ? (locatedPlace ?? sharedPlace) : sharedPlace
        let place = currentPlace ?? snapshot?.place ?? .bazhou
        let snapshotMatchesPlace = snapshot != nil
            && (currentPlace == nil
                || snapshot?.place.favoriteKey == currentPlace?.favoriteKey)

        // 快照优先：2 小时内同城市直接用，与首页完全一致（da 定版：
        // 小组件和主界面一致，不各查各的对不上）。
        // 不校验共享区数据源——共享源可能是过期的旧值（主 App 已切
        // 腾讯、共享区还停在彩云），快照才是最近一次成功抓取的实据，
        // 源名在更新行如实标注。
        if let snapshot, snapshotMatchesPlace,
           Date().timeIntervalSince(snapshot.fetchedAt) <= 2 * 3600 {
            return await supplementDaily(snapshotEntry(snapshot), place: place)
        }

        let editKey = configuredKey?
            .components(separatedBy: .whitespacesAndNewlines).joined()
        let usableEditKey = (editKey?.isEmpty == false) ? editKey : nil
        let sharedKeys = SharedPlaceStore.loadAllKeys()

        // 源的尝试顺序：证据越强越靠前。
        var sourceOrder: [WeatherDataSource] = []
        func pushSource(_ source: WeatherDataSource?) {
            if let source, !sourceOrder.contains(source) {
                sourceOrder.append(source)
            }
        }
        pushSource(configuredSource)
        if configuredSource == nil {
            // 跟随 App：快照源是主 App 最近实际用的源，最可信；
            // 其次共享区记录的源；再其次按编辑 Key 格式/上次识别推断；
            // 共享区只填了一个槽的 Key 时，那个源也是证据。
            pushSource(snapshot.flatMap {
                WeatherDataSource(rawValue: $0.sourceRaw)
            })
            pushSource(sharedSource)
            pushSource(inferredSource(forEditKey: usableEditKey))
            if sharedKeys.count == 1 {
                pushSource(sharedKeys.keys.first)
            }
        }
        let hasEvidence = !sourceOrder.isEmpty
        for source in WeatherDataSource.allCases { pushSource(source) }

        // 尝试清单：先首选源（共享 Key、编辑 Key），再其他共享槽，
        // 最后编辑 Key 依次试其余源（自动识别 Key 对应源）。
        var attempts: [(source: WeatherDataSource, key: String)] = []
        func addAttempt(_ source: WeatherDataSource, _ key: String?) {
            guard let key, !key.isEmpty,
                  !attempts.contains(where: {
                      $0.source == source && $0.key == key
                  }) else { return }
            attempts.append((source, key))
        }
        if hasEvidence, let preferred = sourceOrder.first {
            addAttempt(preferred, sharedKeys[preferred])
            addAttempt(preferred, usableEditKey)
        }
        for source in sourceOrder { addAttempt(source, sharedKeys[source]) }
        for source in sourceOrder { addAttempt(source, usableEditKey) }

        var lastFailure: WeatherWidgetEntry?
        if attempts.isEmpty {
            lastFailure = emptyEntry(place: place, failure: .missingKey)
        }
        for attempt in attempts {
            let fetched: WeatherWidgetEntry
            switch attempt.source {
            case .tencent:
                fetched = await fetchTencentEntry(place: place, key: attempt.key)
            case .amap:
                fetched = await fetchAmapEntry(place: place, key: attempt.key)
            case .caiyun:
                fetched = await fetchCaiyunEntry(place: place, key: attempt.key)
            }
            var entry = fetched
            entry.isCurrentLocation = place.isCurrentLocation
            entry.sourceTitle = attempt.source.shortTitle
            if entry.temperature != nil {
                let supplemented = await supplementDaily(entry, place: place)
                // 存为快照供下次回退；编辑 Key 识别出的源记住，
                // 下次跟随模式直达，不再逐个源试。
                persistSnapshot(supplemented, place: place,
                                source: attempt.source)
                if let usableEditKey, attempt.key == usableEditKey {
                    SharedPlaceStore.saveInferredSource(
                        attempt.source,
                        forKeyFingerprint: fingerprint(usableEditKey))
                }
                return supplemented
            }
            lastFailure = entry
            // 断网时换源也没用，立刻回退旧快照，别把小组件时间预算耗光。
            if entry.failure == .network { break }
        }

        // 抓取失败回退旧快照：不限时长、不看源对不对得上，
        // 城市以快照标注为准、更新行标日期+源名，不横线。
        if let snapshot {
            var entry = snapshotEntry(snapshot)
            entry.isStaleFallback =
                Date().timeIntervalSince(snapshot.fetchedAt) > 50 * 60
            return await supplementDaily(entry, place: snapshot.place)
        }
        var entry = lastFailure ?? emptyEntry(place: place, failure: .noData)
        entry.isCurrentLocation = place.isCurrentLocation
        if entry.sourceTitle == nil {
            entry.sourceTitle = sourceOrder.first?.shortTitle
        }
        entry.isFailed = entry.failure != .missingKey
        entry.needsToken = entry.failure == .missingKey
            || entry.failure == .invalidKey
        return entry
    }

    /// 编辑 Key 对应源推断：上次成功识别结果优先，其次看格式——
    /// 腾讯 Key 是多段连字符分组，高德是 32 位十六进制，
    /// 彩云 Token 是无连字符的字母数字串。推断错了抓取失败后
    /// 还会依次试其他源，这里只决定先试哪个。
    static func inferredSource(forEditKey key: String?) -> WeatherDataSource? {
        guard let key, !key.isEmpty else { return nil }
        if let remembered = SharedPlaceStore.loadInferredSource(
            forKeyFingerprint: fingerprint(key)) {
            return remembered
        }
        let parts = key.split(separator: "-")
        if parts.count >= 4,
           parts.allSatisfy({ part in
               part.count >= 4 && part.allSatisfy { $0.isLetter || $0.isNumber }
           }) {
            return .tencent
        }
        if key.count == 32, key.allSatisfy({ $0.isHexDigit }) {
            return .amap
        }
        return .caiyun
    }

    /// Key 指纹（SHA-256 十六进制）：只存指纹+识别出的源，不存 Key 本身。
    static func fingerprint(_ key: String) -> String {
        SHA256.hash(data: Data(key.utf8))
            .map { String(format: "%02x", $0) }.joined()
    }

    /// 小组件抓成功后存快照（本机标准区+共享区），下次失败回退用。
    static func persistSnapshot(_ entry: WeatherWidgetEntry, place: Place,
                                source: WeatherDataSource) {
        guard entry.temperature != nil else { return }
        SharedPlaceStore.saveSnapshot(SharedWeatherSnapshot(
            place: place,
            sourceRaw: source.rawValue,
            fetchedAt: entry.date,
            temperature: entry.temperature,
            apparentTemperature: entry.apparentTemperature,
            humidity: entry.humidity,
            weatherCode: entry.weatherCode,
            isDay: entry.isDay,
            high: entry.high, low: entry.low,
            precipitationProbability: entry.precipitationProbability,
            hourly: entry.hourly.map {
                .init(label: $0.label, temperature: $0.temperature,
                      weatherCode: $0.weatherCode, isDay: $0.isDay,
                      precipitationProbability: $0.precipitationProbability,
                      isSunset: $0.isSunset, isSunrise: $0.isSunrise)
            },
            daily: entry.daily.map {
                .init(label: $0.label, weekday: $0.weekday,
                      isToday: $0.isToday, weatherCode: $0.weatherCode,
                      nightWeatherCode: $0.nightWeatherCode,
                      low: $0.low, high: $0.high,
                      precipitationProbability: $0.precipitationProbability)
            },
            usAQI: entry.usAQI,
            windSpeed: entry.windSpeed,
            sunrise: entry.sunrise, sunset: entry.sunset))
    }

    static func dateKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    /// 逐日不足 5 天补齐到 5 天（彩云只回 3 天、高德 4 天时
    /// 夜间版只有 3 行，da 2026-12-29 实测）。已有天原样保留，
    /// 缺的天用 Open-Meteo 逐日按日期补，与主 App 补齐口径一致。
    static func supplementDaily(_ entry: WeatherWidgetEntry,
                                place: Place) async -> WeatherWidgetEntry {
        guard entry.daily.count < 5 else { return entry }
        var components = URLComponents(
            string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(place.latitude)),
            URLQueryItem(name: "longitude", value: String(place.longitude)),
            URLQueryItem(name: "daily",
                         value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            URLQueryItem(name: "forecast_days", value: "7"),
            URLQueryItem(name: "timezone", value: "auto")
        ]
        guard let url = components?.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let decoded = try? JSONDecoder().decode(
                WidgetSupplementResponse.self, from: data),
              let daily = decoded.daily else { return entry }
        var result = entry
        let existing = Set(result.daily.map(\.dateKey))
        let timeZone = TimeZone.current
        for (index, day) in daily.time.enumerated() {
            guard result.daily.count < 5 else { break }
            let key = String(day.prefix(10))
            guard !existing.contains(key),
                  let date = APIDate.parse(key, timeZone: timeZone)
            else { continue }
            // 只补今天及以后，不把过去的天塞进来。
            guard date >= Calendar.current.startOfDay(for: Date())
            else { continue }
            result.daily.append(.init(
                label: APIDate.weekdayLabel(date, timeZone: timeZone,
                                            isToday: false),
                weekday: APIDate.weekdayLabel(date, timeZone: timeZone,
                                              isToday: false),
                isToday: false,
                weatherCode: daily.weatherCode?[safe: index] ?? nil,
                nightWeatherCode: daily.weatherCode?[safe: index] ?? nil,
                low: daily.temperatureMin?[safe: index] ?? nil,
                high: daily.temperatureMax?[safe: index] ?? nil,
                precipitationProbability:
                    daily.precipitationProbabilityMax?[safe: index] ?? nil,
                dateKey: key))
        }
        result.daily.sort { $0.dateKey < $1.dateKey }
        if !result.daily.isEmpty {
            result.daily[0].isToday = true
            result.daily[0].label = "今天"
        }
        return result
    }

    static func emptyEntry(place: Place,
                           failure: WeatherWidgetEntry.FailureKind)
        -> WeatherWidgetEntry {
        WeatherWidgetEntry(
            date: Date(), placeName: place.name,
            temperature: nil, weatherCode: nil, isDay: true,
            high: nil, low: nil, precipitationProbability: nil,
            hourly: [], rainHourly: [], usAQI: nil,
            needsToken: failure == .missingKey
                || failure == .invalidKey,
            isFailed: failure != .missingKey,
            failure: failure)
    }

    /// HTTP 状态/服务端消息 → 失败原因（Key 错、限流分开提示）。
    static func classify(httpStatus: Int?, message: String?)
        -> WeatherWidgetEntry.FailureKind {
        if httpStatus == 401 || httpStatus == 403 { return .invalidKey }
        if httpStatus == 429 { return .rateLimited }
        let text = (message ?? "").lowercased()
        if text.contains("每秒") || text.contains("上限")
            || text.contains("频率") || text.contains("限流")
            || text.contains("quota") || text.contains("额度")
            || text.contains("次数") || text.contains("too many")
            || text.contains("limit") || text.contains("over_query") {
            return .rateLimited
        }
        if text.contains("token") || text.contains("key")
            || text.contains("invalid") || text.contains("unauthorized")
            || text.contains("permission") || text.contains("鉴权")
            || text.contains("无效") || text.contains("未授权")
            || text.contains("没有权限") || text.contains("incorrect") {
            return .invalidKey
        }
        return .noData
    }

    /// detail 里存的街道名校验：带「·」的是省市说明，不是街道。
    static func streetName(from detail: String?) -> String? {
        guard let detail, !detail.isEmpty, !detail.contains("·") else {
            return nil
        }
        return detail
    }

    static func snapshotEntry(_ snapshot: SharedWeatherSnapshot) -> WeatherWidgetEntry {
        // 快照跨天时逐日整体前移：昨天那行不能还标「今天」。
        let elapsedDays = Calendar.current.dateComponents(
            [.day],
            from: Calendar.current.startOfDay(for: snapshot.fetchedAt),
            to: Calendar.current.startOfDay(for: Date())).day ?? 0
        var snapshotDaily = Array(snapshot.daily.dropFirst(max(elapsedDays, 0)))
        if !snapshotDaily.isEmpty {
            snapshotDaily[0].label = "今天"
            snapshotDaily[0].isToday = true
            for index in snapshotDaily.indices.dropFirst() {
                snapshotDaily[index].isToday = false
            }
        }
        return WeatherWidgetEntry(
            date: snapshot.fetchedAt,
            placeName: snapshot.place.name,
            streetName: snapshot.place.isCurrentLocation
                ? Self.streetName(from: snapshot.place.detail) : nil,
            humidity: snapshot.humidity,
            temperature: snapshot.temperature,
            apparentTemperature: snapshot.apparentTemperature
                ?? ApparentTemperature.estimate(
                    temperature: snapshot.temperature,
                    humidityPercent: snapshot.humidity,
                    windKmh: snapshot.windSpeed),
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
            daily: snapshotDaily.enumerated().map { index, day in
                .init(label: day.label, weekday: day.weekday, isToday: day.isToday,
                      weatherCode: day.weatherCode,
                      nightWeatherCode: day.nightWeatherCode,
                      low: day.low, high: day.high,
                      precipitationProbability: day.precipitationProbability,
                      dateKey: Self.dateKey(
                        Calendar.current.date(
                            byAdding: .day, value: index,
                            to: Calendar.current.startOfDay(for: Date())) ?? Date()))
            },
            isCurrentLocation: snapshot.place.isCurrentLocation,
            sourceTitle: WeatherDataSource(rawValue: snapshot.sourceRaw)?.shortTitle)
    }

    private static func fetchCaiyunEntry(place: Place,
                                         key token: String) async -> WeatherWidgetEntry {
        let (response, failure) = await fetchCaiyun(place: place, token: token)
        guard let response, response.status == "ok",
              response.result?.realtime?.temperature != nil else {
            return emptyEntry(place: place, failure: failure ?? .noData)
        }
        let timeZone = TimeZone.current
        let body = response.result
        let rt = body?.realtime
        let code = CaiyunSkycon.weatherCode(rt?.skycon)
        let usAQI = rt?.airQuality?.aqi?.usa
        let hourly = hourlyItems(from: response, place: place, timeZone: timeZone)
        let rain = rainItems(from: response, timeZone: timeZone)
        // 背景只跟当前状况：真报霾（49）才雾霾背景，AQI 高/未来降水不切。
        let sceneCode = WeatherSceneResolver.effectiveCode(
            currentCode: code,
            upcomingCodes: hourly.map(\.weatherCode),
            upcomingProbabilities: hourly.map(\.precipitationProbability),
            upcomingTemperatures: hourly.map(\.temperature),
            usAQI: usAQI)
        return WeatherWidgetEntry(
            date: Date(),
            placeName: place.name,
            streetName: place.isCurrentLocation
                ? streetName(from: place.detail) : nil,
            humidity: rt?.humidity.map { $0 <= 1 ? $0 * 100 : $0 },
            temperature: rt?.temperature,
            apparentTemperature: rt?.apparentTemperature
                ?? ApparentTemperature.estimate(
                    temperature: rt?.temperature,
                    humidityPercent: rt?.humidity.map { $0 <= 1 ? $0 * 100 : $0 },
                    windKmh: rt?.wind?.speed),
            weatherCode: code,
            isDay: CaiyunSkycon.isDay(rt?.skycon, date: Date(),
                                      latitude: place.latitude,
                                      longitude: place.longitude),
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

    private static func fetchCaiyun(place: Place, token: String)
        async -> (WidgetCaiyunResponse?, WeatherWidgetEntry.FailureKind?) {
        var components = URLComponents(
            string: "https://api.caiyunapp.com/v2.6/\(token)/\(place.longitude),\(place.latitude)/weather")
        components?.queryItems = [
            URLQueryItem(name: "alert", value: "false"),
            URLQueryItem(name: "dailysteps", value: "10"),
            URLQueryItem(name: "hourlysteps", value: "48"),
            URLQueryItem(name: "unit", value: "metric:v2"),
            URLQueryItem(name: "lang", value: "zh_CN")
        ]
        guard let url = components?.url else { return (nil, .noData) }
        var lastFailure: WeatherWidgetEntry.FailureKind = .network
        // 网络抖动重试一次；Key 错不重试（重试也不会变对）。
        for attempt in 0..<2 {
            if attempt > 0 {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
            var request = URLRequest(url: url)
            request.timeoutInterval = 8
            request.cachePolicy = .reloadIgnoringLocalCacheData
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                let httpStatus = (response as? HTTPURLResponse)?.statusCode
                let decoded = try? JSONDecoder().decode(
                    WidgetCaiyunResponse.self, from: data)
                if let decoded, decoded.status == "ok",
                   (httpStatus.map { (200..<300).contains($0) } ?? true) {
                    return (decoded, nil)
                }
                lastFailure = classify(httpStatus: httpStatus,
                                       message: decoded?.error ?? decoded?.status)
                if lastFailure == .invalidKey { break }
            } catch {
                lastFailure = .network
            }
        }
        return (nil, lastFailure)
    }

    /// 未来 5 小时（下一整点起）+ 日落/日出格按时刻插入，最多 6 列。
    private static func hourlyItems(from response: WidgetCaiyunResponse,
                                    place: Place,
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
                isDay: CaiyunSkycon.isDay(skycons[key]?.value, date: date,
                                          latitude: place.latitude,
                                          longitude: place.longitude),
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
                // 今天行白天值与主 App 逐日一致；夜间值单独存，
                // 只给夜间版中号今天行用。
                weatherCode: CaiyunSkycon.weatherCode(
                    skycons[day]?.dayValue ?? skycons[day]?.value),
                nightWeatherCode: CaiyunSkycon.weatherCode(
                    skycons[day]?.nightValue ?? skycons[day]?.value),
                low: temp.min,
                high: temp.max,
                precipitationProbability: precips[day]?.probability
                    .map { $0 <= 1 ? $0 * 100 : $0 },
                dateKey: day
            )
        }
    }
}

// MARK: - 彩云响应（小组件只取需要的字段）

private struct WidgetCaiyunResponse: Decodable {
    var status: String?
    var error: String?
    var result: ResultBody?
    struct ResultBody: Decodable {
        var realtime: Realtime?
        var hourly: Hourly?
        var daily: Daily?
    }
    struct Wind: Decodable { var speed: Double?; var direction: Double? }
    struct Realtime: Decodable {
        var temperature: Double?
        var apparentTemperature: Double?
        var humidity: Double?
        var skycon: String?
        var wind: Wind?
        var airQuality: AirQuality?
        enum CodingKeys: String, CodingKey {
            case temperature, humidity, skycon, wind
            case apparentTemperature = "apparent_temperature"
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
    /// Key 由调用方按源选好传入（共享优先、同源编辑 Key 兜底）。
    static func fetchTencentEntry(place: Place,
                                  key: String) async -> WeatherWidgetEntry {
        func fetch(type: String,
                   extra: [URLQueryItem] = [])
            async -> (WidgetTencentResponse?, WeatherWidgetEntry.FailureKind?) {
            var components = URLComponents(
                string: "https://apis.map.qq.com/ws/weather/v1/")
            components?.queryItems = [
                URLQueryItem(name: "key", value: key),
                URLQueryItem(name: "location",
                             value: "\(place.latitude),\(place.longitude)"),
                URLQueryItem(name: "type", value: type),
                URLQueryItem(name: "output", value: "json")
            ] + extra
            guard let url = components?.url else { return (nil, .noData) }
            var lastFailure: WeatherWidgetEntry.FailureKind = .network
            for attempt in 0..<2 {
                if attempt > 0 {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                }
                var request = URLRequest(url: url)
                request.timeoutInterval = 8
                request.cachePolicy = .reloadIgnoringLocalCacheData
                // 串行限速闸：不并发打腾讯（每秒请求量上限）。
                await TencentRequestGate.shared.acquire()
                let result: (Data, URLResponse)?
                do {
                    result = try await URLSession.shared.data(for: request)
                } catch {
                    result = nil
                    lastFailure = .network
                }
                await TencentRequestGate.shared.release()
                guard let (data, response) = result else { continue }
                let httpStatus = (response as? HTTPURLResponse)?.statusCode
                let decoded = try? JSONDecoder().decode(
                    WidgetTencentResponse.self, from: data)
                if let decoded, decoded.status == 0,
                   (httpStatus.map { (200..<300).contains($0) } ?? true) {
                    return (decoded, nil)
                }
                lastFailure = classify(httpStatus: httpStatus,
                                       message: decoded?.message)
                if lastFailure == .invalidKey { break }
            }
            return (nil, lastFailure)
        }

        // 串行请求，不要并发打腾讯（每秒请求量上限）。
        // 实况失败就直接报原因，不再白打后面两个请求。
        let (now, nowFailure) = await fetch(
            type: "now",
            extra: [URLQueryItem(name: "added_fields", value: "air")])
        guard let info = now?.result?.realtime?.first?.infos,
              info.temperature?.value != nil else {
            return emptyEntry(place: place, failure: nowFailure ?? .noData)
        }
        let (future, _) = await fetch(
            type: "future",
            extra: [URLQueryItem(name: "get_md", value: "1")])
        let (hours, _) = await fetch(type: "hours")

        let timeZone = TimeZone.current
        let dailyItems = future?.result?.forecast?.first?.infos ?? []
        let today = dailyItems.first
        let code = TencentWeather.weatherCode(info.weather)
        // 腾讯不给日出日落：按经纬度算昼夜，不写死 7–19 点。
        let isDay = SolarDaylight.isDay(date: Date(), latitude: place.latitude,
                                        longitude: place.longitude)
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
                    isDay: SolarDaylight.isDay(date: date,
                                               latitude: place.latitude,
                                               longitude: place.longitude),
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
                // 今天行白天值与主 App 逐日一致，夜间值单独存。
                weatherCode: TencentWeather.weatherCode(day.day?.weather),
                nightWeatherCode: TencentWeather.weatherCode(
                    day.night?.weather ?? day.day?.weather),
                low: [day.day?.temperature?.value,
                      day.night?.temperature?.value].compactMap { $0 }.min(),
                high: [day.day?.temperature?.value,
                       day.night?.temperature?.value].compactMap { $0 }.max(),
                precipitationProbability: nil,
                dateKey: String(dateText.prefix(10)))
        }
        return WeatherWidgetEntry(
            date: Date(),
            placeName: place.name,
            streetName: place.isCurrentLocation
                ? streetName(from: place.detail) : nil,
            humidity: info.humidity?.value,
            temperature: info.temperature?.value,
            apparentTemperature: ApparentTemperature.estimate(
                temperature: info.temperature?.value,
                humidityPercent: info.humidity?.value,
                windKmh: TencentWeather.windSpeedKmh(
                    info.windPowerV2 ?? info.windPower)),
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
    var message: String?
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
            var humidity: WidgetFlexDouble?
            var windPower: String?
            var windPowerV2: String?
            enum CodingKeys: String, CodingKey {
                case weather, temperature, humidity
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
    /// 高德没有逐小时，逐小时行留空；Key 由调用方按源选好传入。
    static func fetchAmapEntry(place: Place,
                               key: String) async -> WeatherWidgetEntry {
        func fetch<T: Decodable>(_ type: T.Type, url: URL)
            async -> (T?, WeatherWidgetEntry.FailureKind?) {
            var lastFailure: WeatherWidgetEntry.FailureKind = .network
            for attempt in 0..<2 {
                if attempt > 0 {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                }
                var request = URLRequest(url: url)
                request.timeoutInterval = 8
                request.cachePolicy = .reloadIgnoringLocalCacheData
                do {
                    let (data, response) = try await URLSession.shared.data(for: request)
                    let httpStatus = (response as? HTTPURLResponse)?.statusCode
                    if let decoded = try? JSONDecoder().decode(T.self, from: data) {
                        return (decoded, nil)
                    }
                    lastFailure = classify(httpStatus: httpStatus, message: nil)
                } catch {
                    lastFailure = .network
                }
            }
            return (nil, lastFailure)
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
                URLQueryItem(name: "output", value: "JSON")]) else {
            return emptyEntry(place: place, failure: .noData)
        }
        let (regeo, regeoFailure) = await fetch(WidgetAmapRegeo.self, url: regeoURL)
        guard let regeo, regeo.status == "1",
              let adcode = regeo.regeocode?.addressComponent?.adcode?.value,
              !adcode.isEmpty else {
            return emptyEntry(
                place: place,
                failure: regeoFailure
                    ?? classify(httpStatus: nil, message: regeo?.info))
        }
        func weatherURL(_ extensions: String) -> URL? {
            url("https://restapi.amap.com/v3/weather/weatherInfo", [
                URLQueryItem(name: "key", value: key),
                URLQueryItem(name: "city", value: adcode),
                URLQueryItem(name: "extensions", value: extensions),
                URLQueryItem(name: "output", value: "JSON")])
        }
        async let liveTask: (WidgetAmapWeather?, WeatherWidgetEntry.FailureKind?) = {
            guard let liveURL = weatherURL("base") else { return (nil, .noData) }
            return await fetch(WidgetAmapWeather.self, url: liveURL)
        }()
        async let forecastTask: (WidgetAmapWeather?, WeatherWidgetEntry.FailureKind?) = {
            guard let forecastURL = weatherURL("all") else { return (nil, .noData) }
            return await fetch(WidgetAmapWeather.self, url: forecastURL)
        }()
        let (live, liveFailure) = await liveTask
        let (forecast, _) = await forecastTask
        guard let item = live?.lives?.first, live?.status == "1",
              (item.temperatureFloat?.value ?? item.temperature?.value) != nil else {
            return emptyEntry(
                place: place,
                failure: liveFailure
                    ?? classify(httpStatus: nil, message: live?.info))
        }

        let timeZone = TimeZone.current
        let casts = forecast?.forecasts?.first?.casts ?? []
        let today = casts.first
        let code = TencentWeather.weatherCode(item.weather)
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
                // 今天行白天值与主 App 逐日一致，夜间值单独存。
                weatherCode: TencentWeather.weatherCode(cast.dayweather),
                nightWeatherCode: TencentWeather.weatherCode(
                    cast.nightweather ?? cast.dayweather),
                low: [cast.daytempFloat?.value ?? cast.daytemp?.value,
                      cast.nighttempFloat?.value ?? cast.nighttemp?.value]
                    .compactMap { $0 }.min(),
                high: [cast.daytempFloat?.value ?? cast.daytemp?.value,
                       cast.nighttempFloat?.value ?? cast.nighttemp?.value]
                    .compactMap { $0 }.max(),
                precipitationProbability: nil,
                dateKey: String(dateText.prefix(10)))
        }
        return WeatherWidgetEntry(
            date: Date(),
            placeName: place.name,
            streetName: place.isCurrentLocation
                ? streetName(from: place.detail) : nil,
            humidity: item.humidityFloat?.value ?? item.humidity?.value,
            temperature: item.temperatureFloat?.value
                ?? item.temperature?.value,
            apparentTemperature: ApparentTemperature.estimate(
                temperature: item.temperatureFloat?.value
                    ?? item.temperature?.value,
                humidityPercent: item.humidityFloat?.value
                    ?? item.humidity?.value,
                windKmh: TencentWeather.windSpeedKmh(item.windpower)),
            weatherCode: code,
            isDay: SolarDaylight.isDay(date: Date(),
                                       latitude: place.latitude,
                                       longitude: place.longitude),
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
    var info: String?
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
    var info: String?
    var lives: [Live]?
    var forecasts: [Forecast]?
    struct Live: Decodable {
        var weather: String?
        var temperature: WidgetFlexDouble?
        var temperatureFloat: WidgetFlexDouble?
        var humidity: WidgetFlexDouble?
        var humidityFloat: WidgetFlexDouble?
        var windpower: String?
        enum CodingKeys: String, CodingKey {
            case weather, temperature, humidity, windpower
            case temperatureFloat = "temperature_float"
            case humidityFloat = "humidity_float"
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

/// Open-Meteo 逐日补齐响应（小组件逐日不足 5 天时用）。
private struct WidgetSupplementResponse: Decodable {
    var daily: Daily?
    struct Daily: Decodable {
        var time: [String]
        var weatherCode: [Int?]?
        var temperatureMax: [Double?]?
        var temperatureMin: [Double?]?
        var precipitationProbabilityMax: [Double?]?
        enum CodingKeys: String, CodingKey {
            case time
            case weatherCode = "weather_code"
            case temperatureMax = "temperature_2m_max"
            case temperatureMin = "temperature_2m_min"
            case precipitationProbabilityMax = "precipitation_probability_max"
        }
    }
}
