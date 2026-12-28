import Foundation
import SwiftUI

enum ForecastServiceError: LocalizedError {
    case badURL
    case http(Int)
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .badURL: return "请求地址拼装失败。"
        case .http(let code): return "天气服务返回错误（HTTP \(code)），请稍后重试。"
        case .emptyResponse: return "天气服务没有返回数据。"
        }
    }
}

/// Open-Meteo 免费 API（无需 Key）+ 国内数据源（用户自填 Key）抓取层。
struct ForecastService {
    private let session: URLSession

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            // 一次刷新要并行发近十个请求（多模型+降水概率+国内源+空气质量），
            // 提高同主机并发连接数，避免请求在连接池里排队串行化。
            let config = URLSessionConfiguration.default
            config.httpMaximumConnectionsPerHost = 10
            config.timeoutIntervalForRequest = 12
            config.waitsForConnectivity = false
            self.session = URLSession(configuration: config)
        }
    }

    // MARK: 完整抓取

    /// 并发抓取：基准预报（兜底）+ 多个模型 + 各模型降水概率 + 国内数据源。
    /// 抓完在内部做共识合成，界面只显示最终预报，不逐个列数据源；
    /// 单个模型或国内数据源失败不会拖垮整体。
    func fetchBundle(for place: Place) async throws -> WeatherBundle {
        // 全部请求一开始就并行发出：基准、多模型、国内源、空气质量互不等待。
        // （此前国内源/空气质量等模型组跑完才开始，启动要多等一轮网络。）
        async let mainTask = fetchForecast(place: place, model: nil, kind: .main)
        async let domesticTask = fetchDomesticToday(place: place)  // (entries, minutely)
        async let airQualityTask = fetchAirQuality(place: place)

        var modelForecasts: [WeatherModel: ForecastResponse] = [:]
        var modelPrecipitation: [WeatherModel: ForecastResponse] = [:]

        await withTaskGroup(of: (WeatherModel, ForecastResponse?, ForecastResponse?).self) { group in
            for model in WeatherModel.allCases {
                group.addTask {
                    // 完整字段与降水概率并行抓，不再一前一后。
                    async let fullTask = try? fetchForecast(place: place, model: model, kind: .modelFull)
                    async let precipTask = try? fetchForecast(place: place, model: model, kind: .modelPrecipitation)
                    var forecast = await fullTask
                    if forecast == nil {
                        // 个别模型不支持某些变量时退回温度字段。
                        forecast = try? await fetchForecast(place: place, model: model, kind: .modelTemperature)
                    }
                    return (model, forecast, await precipTask)
                }
            }
            for await (model, forecast, precip) in group {
                if let forecast { modelForecasts[model] = forecast }
                if let precip { modelPrecipitation[model] = precip }
            }
        }

        let main = try await mainTask
        let domesticResult = await domesticTask
        let domestic = domesticResult.entries
        var airQuality = await airQualityTask
        let timeZone = main.timezone.flatMap { TimeZone(identifier: $0) } ?? .current

        let synthesized = synthesizeConsensus(
            fallback: main,
            modelForecasts: modelForecasts,
            modelPrecipitation: modelPrecipitation,
            domesticToday: domestic
        )
        // 彩云为主数据源：填了 Token 且请求成功时，实时/逐小时/逐日/AQI
        // 全部以彩云覆盖合成结果；彩云缺的字段（露点、阵风、10 日后段等）
        // 保留 Open-Meteo 多模型回退。无 Token 或彩云失败则整包回退，
        // 界面页脚标注实际数据源，未填 Token 时首页提示去设置填写。
        var forecast = synthesized.forecast
        var sourceName = "Open-Meteo 多模型（回退）"
        if let caiyun = domesticResult.caiyun {
            forecast = Self.applyCaiyun(caiyun, to: forecast, timeZone: timeZone)
            if let caiyunAir = Self.caiyunAirQuality(caiyun) {
                airQuality = caiyunAir
            }
            sourceName = "彩云天气"
        }
        return WeatherBundle(
            place: place,
            timeZone: timeZone,
            main: forecast,
            consensus: synthesized.info,
            modelForecasts: modelForecasts,
            modelPrecipitation: modelPrecipitation,
            domesticToday: domestic,
            airQuality: airQuality,
            minutePrecipitation: domesticResult.minutely,
            dataSourceName: sourceName,
            caiyunConfigured: domesticResult.caiyunConfigured,
            forecastKeypoint: domesticResult.caiyun?.result?.forecastKeypoint,
            fetchedAt: Date()
        )
    }


    // MARK: 共识合成（内部选源，界面不列明细）

    /// 共识算法说明（重要口径）：
    /// 1. 先算各数据源的共识：每个数值字段取中位数（今日高低温把可选的
    ///    国内数据源也纳入中位数，抵消单个数据源的极端偏差）。
    /// 2. 再给每个完整模型打分：它与共识的距离（未来 7 天高低温、未来
    ///    24 小时温度、降水概率的平均绝对偏差，降水按 20%≈1° 折算）。
    ///    距离最小者视为「最接近共识的数据源」。
    /// 3. 最终预报的数值字段直接用中位数合成（通常比单选一家更稳），
    ///    天气代码、日出日落、风向等分类/方向字段取最接近共识的模型。
    /// 这是「共识接近度」选择，不是拿历史实况回测出的准确率排名，
    /// 因此界面只说「已自动选择最接近共识的数据源」，不宣称某家最准。
    private func synthesizeConsensus(
        fallback: ForecastResponse,
        modelForecasts: [WeatherModel: ForecastResponse],
        modelPrecipitation: [WeatherModel: ForecastResponse],
        domesticToday: [ComparisonEntry]
    ) -> (forecast: ForecastResponse, info: ConsensusInfo) {
        let candidates = WeatherModel.allCases.compactMap { model -> (WeatherModel, ForecastResponse)? in
            guard let forecast = modelForecasts[model] else { return nil }
            return (model, forecast)
        }
        let domestic = domesticToday.filter(\.isAvailable)
        guard !candidates.isEmpty else {
            return (fallback, ConsensusInfo(spread: nil, sourceCount: 1))
        }

        func median(_ values: [Double]) -> Double? { ConsensusMath.median(values) }
        func dailyValues(_ keyPath: KeyPath<DailyWeather, [Double?]?>,
                         index: Int, includeDomestic: Bool = false) -> [Double] {
            var values = candidates.compactMap { $0.1.daily?[keyPath: keyPath]?[safe: index] ?? nil }
            if includeDomestic && index == 0 {
                if keyPath == \DailyWeather.temperatureMax {
                    values += domestic.compactMap(\.high)
                } else if keyPath == \DailyWeather.temperatureMin {
                    values += domestic.compactMap(\.low)
                }
            }
            return values
        }
        func hourlyMap(_ forecast: ForecastResponse,
                       _ keyPath: KeyPath<HourlyWeather, [Double?]?>) -> [String: Double] {
            guard let hourly = forecast.hourly else { return [:] }
            let values = hourly[keyPath: keyPath] ?? []
            return Dictionary(zip(hourly.time, values).compactMap { pair in
                pair.1.map { (pair.0, $0) }
            }, uniquingKeysWith: { first, _ in first })
        }

        // 未来 24 小时时间轴（以兜底预报的当前小时为起点）
        let currentHourKey = fallback.current.map { String($0.time.prefix(13)) }
        let hourKeys: [String] = {
            guard let hourly = fallback.hourly else { return [] }
            let start = currentHourKey.flatMap { key in
                hourly.time.firstIndex { $0 >= key }
            } ?? 0
            return Array(hourly.time[start...].prefix(24))
        }()

        // 给每个模型算与共识的距离，选最小者承接分类字段。
        let selected = candidates.min { lhs, rhs in
            consensusDistance(lhs, candidates: candidates,
                              modelPrecipitation: modelPrecipitation,
                              domestic: domestic, hourKeys: hourKeys)
                < consensusDistance(rhs, candidates: candidates,
                                    modelPrecipitation: modelPrecipitation,
                                    domestic: domestic, hourKeys: hourKeys)
        }!.1

        var result = selected
        result.timezone = fallback.timezone ?? selected.timezone

        // 当前天气：数值取中位数，天气代码/昼夜取最接近共识的模型。
        if var current = result.current ?? fallback.current {
            current.temperature = median(candidates.compactMap { $0.1.current?.temperature })
                ?? current.temperature
            current.apparentTemperature = median(candidates.compactMap { $0.1.current?.apparentTemperature })
                ?? current.apparentTemperature
            current.humidity = median(candidates.compactMap { $0.1.current?.humidity })
                ?? current.humidity
            current.precipitation = median(candidates.compactMap { $0.1.current?.precipitation })
                ?? current.precipitation
            current.windSpeed = median(candidates.compactMap { $0.1.current?.windSpeed })
                ?? current.windSpeed
            current.windGusts = median(candidates.compactMap { $0.1.current?.windGusts })
                ?? current.windGusts
            current.surfacePressure = median(candidates.compactMap { $0.1.current?.surfacePressure })
                ?? current.surfacePressure
            current.pressureMSL = median(candidates.compactMap { $0.1.current?.pressureMSL })
                ?? current.pressureMSL
            current.cloudCover = median(candidates.compactMap { $0.1.current?.cloudCover })
                ?? current.cloudCover
            result.current = current
        }

        // 逐小时：按时刻对齐后逐字段取中位数；降水概率来自单独的概率请求。
        if var hourly = result.hourly ?? fallback.hourly {
            let temperatureMaps = candidates.map { hourlyMap($0.1, \.temperature) }
            let precipitationMaps = candidates.map { hourlyMap($0.1, \.precipitation) }
            let probabilityMaps = candidates.map { candidate in
                modelPrecipitation[candidate.0].map { hourlyMap($0, \.precipitationProbability) } ?? [:]
            }
            let uvMaps = candidates.map { hourlyMap($0.1, \.uvIndex) }
            let dewMaps = candidates.map { hourlyMap($0.1, \.dewPoint) }
            let visibilityMaps = candidates.map { hourlyMap($0.1, \.visibility) }
            let pressureMaps = candidates.map { hourlyMap($0.1, \.surfacePressure) }
            let windMaps = candidates.map { hourlyMap($0.1, \.windSpeed) }
            let gustMaps = candidates.map { hourlyMap($0.1, \.windGusts) }
            let cloudMaps = candidates.map { hourlyMap($0.1, \.cloudCover) }
            let humidityMaps = candidates.map { hourlyMap($0.1, \.humidity) }
            let apparentMaps = candidates.map { hourlyMap($0.1, \.apparentTemperature) }

            func medianSeries(_ maps: [[String: Double]],
                              fallback values: [Double?]?) -> [Double?]? {
                guard maps.contains(where: { !$0.isEmpty }) else { return values }
                return hourly.time.enumerated().map { index, key in
                    median(maps.compactMap { $0[key] }) ?? (values?[safe: index] ?? nil)
                }
            }
            hourly.temperature = medianSeries(temperatureMaps, fallback: hourly.temperature)
            hourly.precipitation = medianSeries(precipitationMaps, fallback: hourly.precipitation)
            hourly.precipitationProbability = medianSeries(probabilityMaps,
                                                           fallback: fallback.hourly?.precipitationProbability)
            hourly.uvIndex = medianSeries(uvMaps, fallback: hourly.uvIndex)
            hourly.dewPoint = medianSeries(dewMaps, fallback: hourly.dewPoint)
            hourly.visibility = medianSeries(visibilityMaps, fallback: hourly.visibility)
            hourly.surfacePressure = medianSeries(pressureMaps, fallback: hourly.surfacePressure)
            hourly.windSpeed = medianSeries(windMaps, fallback: hourly.windSpeed)
            hourly.windGusts = medianSeries(gustMaps, fallback: hourly.windGusts)
            hourly.cloudCover = medianSeries(cloudMaps, fallback: hourly.cloudCover)
            hourly.humidity = medianSeries(humidityMaps, fallback: hourly.humidity)
            hourly.apparentTemperature = medianSeries(apparentMaps, fallback: hourly.apparentTemperature)
            result.hourly = hourly
        }

        // 每日：高低温/降水概率/UV/风速取中位数，代码与日出日落取选定模型。
        if var daily = result.daily ?? fallback.daily {
            func medianDaily(_ keyPath: KeyPath<DailyWeather, [Double?]?>,
                             includeDomestic: Bool = false,
                             fallback values: [Double?]?) -> [Double?]? {
                daily.time.indices.map { index in
                    median(dailyValues(keyPath, index: index,
                                       includeDomestic: includeDomestic))
                        ?? (values?[safe: index] ?? nil)
                }
            }
            daily.temperatureMax = medianDaily(\.temperatureMax, includeDomestic: true,
                                               fallback: daily.temperatureMax)
            daily.temperatureMin = medianDaily(\.temperatureMin, includeDomestic: true,
                                               fallback: daily.temperatureMin)
            daily.uvIndexMax = medianDaily(\.uvIndexMax, fallback: daily.uvIndexMax)
            daily.windSpeedMax = medianDaily(\.windSpeedMax, fallback: daily.windSpeedMax)
            daily.precipitationProbabilityMax = daily.time.indices.map { index in
                let values = candidates.compactMap {
                    modelPrecipitation[$0.0]?.daily?.precipitationProbabilityMax?[safe: index] ?? nil
                } + (index == 0 ? domestic.compactMap(\.precipitationProbability) : [])
                return median(values)
                    ?? (fallback.daily?.precipitationProbabilityMax?[safe: index] ?? nil)
            }
            result.daily = daily
        }

        // 今日分歧：各数据源高/低温极差的较大者，只用于一句可信度提示。
        let highs = dailyValues(\.temperatureMax, index: 0, includeDomestic: true)
        let lows = dailyValues(\.temperatureMin, index: 0, includeDomestic: true)
        let spread: Double? = {
            guard highs.count > 1, lows.count > 1,
                  let hMax = highs.max(), let hMin = highs.min(),
                  let lMax = lows.max(), let lMin = lows.min() else { return nil }
            return max(hMax - hMin, lMax - lMin)
        }()
        return (result, ConsensusInfo(spread: spread,
                                      sourceCount: candidates.count + domestic.count))
    }

    /// 单个模型与共识（中位数）的平均距离，越小越接近共识。
    private func consensusDistance(
        _ candidate: (WeatherModel, ForecastResponse),
        candidates: [(WeatherModel, ForecastResponse)],
        modelPrecipitation: [WeatherModel: ForecastResponse],
        domestic: [ComparisonEntry],
        hourKeys: [String]
    ) -> Double {
        func median(_ values: [Double]) -> Double? { ConsensusMath.median(values) }
        var weightedError = 0.0
        var weight = 0.0

        // 未来 7 天高低温（权重 2；今日中位数含国内数据源）
        for index in 0..<10 {
            for isHigh in [true, false] {
                var values = candidates.compactMap { item -> Double? in
                    let daily = item.1.daily
                    return (isHigh ? daily?.temperatureMax : daily?.temperatureMin)?[safe: index] ?? nil
                }
                if index == 0 {
                    values += domestic.compactMap { isHigh ? $0.high : $0.low }
                }
                let ownDaily = candidate.1.daily
                guard let consensus = median(values),
                      let own = (isHigh ? ownDaily?.temperatureMax : ownDaily?.temperatureMin)?[safe: index] ?? nil
                else { continue }
                weightedError += abs(own - consensus) * 2
                weight += 2
            }
        }

        // 未来 24 小时温度（权重 1）与降水概率（20% 折算 1°，权重 0.5）
        func tempMap(_ forecast: ForecastResponse) -> [String: Double] {
            guard let hourly = forecast.hourly else { return [:] }
            return Dictionary(zip(hourly.time, hourly.temperature ?? []).compactMap { pair in
                pair.1.map { (pair.0, $0) }
            }, uniquingKeysWith: { first, _ in first })
        }
        func probabilityMap(_ model: WeatherModel) -> [String: Double] {
            guard let hourly = modelPrecipitation[model]?.hourly else { return [:] }
            return Dictionary(zip(hourly.time, hourly.precipitationProbability ?? []).compactMap { pair in
                pair.1.map { (pair.0, $0) }
            }, uniquingKeysWith: { first, _ in first })
        }
        let tempMaps = candidates.map { tempMap($0.1) }
        let ownTemp = tempMap(candidate.1)
        let probabilityMaps = candidates.map { probabilityMap($0.0) }
        let ownProbability = probabilityMap(candidate.0)
        for key in hourKeys {
            if let consensus = median(tempMaps.compactMap { $0[key] }),
               let own = ownTemp[key] {
                weightedError += abs(own - consensus)
                weight += 1
            }
            if let consensus = median(probabilityMaps.compactMap { $0[key] }),
               let own = ownProbability[key] {
                weightedError += abs(own - consensus) / 20 * 0.5
                weight += 0.5
            }
        }
        return weight > 0 ? weightedError / weight : .greatestFiniteMagnitude
    }

    // MARK: Open-Meteo

    private enum ForecastKind {
        case main               // 当前 + 逐小时 + 7 天（best_match）
        case modelFull          // 单模型完整字段（与基准同口径，不含降水概率）
        case modelTemperature   // 单模型逐小时温度 + 每日最高/最低（完整字段失败时兜底）
        case modelPrecipitation // 单模型降水概率（可选，失败可忽略）
    }

    private func fetchForecast(place: Place, model: WeatherModel?, kind: ForecastKind) async throws -> ForecastResponse {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        var query: [URLQueryItem] = [
            URLQueryItem(name: "latitude", value: String(place.latitude)),
            URLQueryItem(name: "longitude", value: String(place.longitude)),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "10")
        ]
        switch kind {
        case .main:
            query.append(URLQueryItem(name: "current",
                value: "temperature_2m,relative_humidity_2m,apparent_temperature,is_day,precipitation,weather_code,wind_speed_10m,wind_direction_10m,wind_gusts_10m,surface_pressure,pressure_msl,cloud_cover"))
            query.append(URLQueryItem(name: "hourly",
                value: "temperature_2m,precipitation_probability,precipitation,weather_code,is_day,uv_index,dew_point_2m,visibility,surface_pressure,wind_speed_10m,wind_direction_10m,wind_gusts_10m,cloud_cover,relative_humidity_2m,apparent_temperature"))
            query.append(URLQueryItem(name: "daily",
                value: "weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,uv_index_max,precipitation_probability_max,wind_speed_10m_max,wind_direction_10m_dominant"))
        case .modelFull:
            query.append(URLQueryItem(name: "current",
                value: "temperature_2m,relative_humidity_2m,apparent_temperature,is_day,precipitation,weather_code,wind_speed_10m,wind_direction_10m,wind_gusts_10m,surface_pressure,pressure_msl,cloud_cover"))
            query.append(URLQueryItem(name: "hourly",
                value: "temperature_2m,precipitation,weather_code,is_day,uv_index,dew_point_2m,visibility,surface_pressure,wind_speed_10m,wind_direction_10m,wind_gusts_10m,cloud_cover,relative_humidity_2m,apparent_temperature"))
            query.append(URLQueryItem(name: "daily",
                value: "weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,uv_index_max,wind_speed_10m_max,wind_direction_10m_dominant"))
        case .modelTemperature:
            query.append(URLQueryItem(name: "hourly", value: "temperature_2m"))
            query.append(URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min"))
        case .modelPrecipitation:
            query.append(URLQueryItem(name: "hourly", value: "precipitation_probability"))
            query.append(URLQueryItem(name: "daily", value: "precipitation_probability_max"))
        }
        if let model {
            query.append(URLQueryItem(name: "models", value: model.rawValue))
        }
        components?.queryItems = query
        guard let url = components?.url else { throw ForecastServiceError.badURL }
        // 基准预报是主体给足 12s；模型/降水概率是可选增益，超时就放弃不拖启动。
        let timeout: TimeInterval = switch kind {
        case .main: 12
        case .modelFull, .modelTemperature: 8
        case .modelPrecipitation: 6
        }
        return try await get(url, as: ForecastResponse.self, timeout: timeout)
    }

    /// 空气质量：Open-Meteo Air Quality API（CAMS 模型估算，非监测站实测），失败返回 nil。
    private func fetchAirQuality(place: Place) async -> AirQualityCurrent? {
        var components = URLComponents(string: "https://air-quality-api.open-meteo.com/v1/air-quality")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(place.latitude)),
            URLQueryItem(name: "longitude", value: String(place.longitude)),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "current",
                         value: "pm10,pm2_5,carbon_monoxide,nitrogen_dioxide,sulphur_dioxide,ozone,us_aqi,european_aqi")
        ]
        guard let url = components?.url else { return nil }
        return (try? await get(url, as: AirQualityResponse.self, timeout: 6))?.current
    }

    /// 城市列表批量摘要：Open-Meteo 支持经纬度逗号分隔多地点，
    /// 一次请求拿全部城市的当前温度/状况/今日高低温，不逐个城市发请求。
    /// 单地点返回对象、多地点返回数组，两种都兼容；失败返回空表（界面用缓存）。
    func fetchSummaries(for places: [Place]) async -> [String: CitySummary] {
        guard !places.isEmpty else { return [:] }
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude",
                         value: places.map { String($0.latitude) }.joined(separator: ",")),
            URLQueryItem(name: "longitude",
                         value: places.map { String($0.longitude) }.joined(separator: ",")),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "1")
        ]
        guard let url = components?.url else { return [:] }
        let responses: [ForecastResponse]
        if places.count == 1 {
            guard let single = try? await get(url, as: ForecastResponse.self, timeout: 8) else { return [:] }
            responses = [single]
        } else {
            guard let list = try? await get(url, as: [ForecastResponse].self, timeout: 8) else { return [:] }
            responses = list
        }
        let now = Date()
        var summaries: [String: CitySummary] = [:]
        for (place, response) in zip(places, responses) {
            summaries[place.favoriteKey] = CitySummary(response: response, fetchedAt: now)
        }
        return summaries
    }

    /// 城市搜索（支持中文名）。
    func searchPlaces(keyword: String) async throws -> [Place] {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        components?.queryItems = [
            URLQueryItem(name: "name", value: keyword),
            URLQueryItem(name: "count", value: "20"),
            URLQueryItem(name: "language", value: "zh"),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let url = components?.url else { throw ForecastServiceError.badURL }
        let response = try await get(url, as: GeocodingResponse.self, timeout: 8)
        return (response.results ?? []).map(\.place)
    }

    // MARK: 国内数据源（用户自填 Key，只参与内部共识）

    private func fetchDomesticToday(place: Place) async
        -> (entries: [ComparisonEntry], minutely: MinutePrecipitation?,
            caiyun: CaiyunResponse?, caiyunConfigured: Bool) {
        async let qweather = fetchQWeatherToday(place: place)
        async let caiyun = fetchCaiyunToday(place: place)
        let caiyunResult = await caiyun
        return (await [qweather, caiyunResult.entry], caiyunResult.minutely,
                caiyunResult.response, caiyunResult.configured)
    }

    /// 和风天气：先用经纬度查 LocationID，再查 3 天预报取今天。
    private func fetchQWeatherToday(place: Place) async -> ComparisonEntry {
        var entry = ComparisonEntry(
            id: "qweather", name: "和风天气", origin: "国内商业气象",
            color: .teal, high: nil, low: nil,
            precipitationProbability: nil, conditionText: nil,
            status: .notConfigured
        )
        guard let key = KeychainStore.read(.qweather) else { return entry }

        // 和风新版控制台会给每个账号分配专属 API Host，可在设置里改；默认旧版 devapi。
        let host = UserDefaults.standard.string(forKey: SettingsKeys.qweatherHost)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let apiHost = (host?.isEmpty == false) ? host! : "devapi.qweather.com"

        do {
            // LocationID 按坐标缓存：同一城市只查一次，之后直接查预报，
            // 和风从两次串行请求变成一次。
            let idCacheKey = "qweather.locationID.\(place.favoriteKey)"
            let locationID: String
            if let cachedID = UserDefaults.standard.string(forKey: idCacheKey) {
                locationID = cachedID
            } else {
                var lookup = URLComponents(string: "https://\(apiHost)/v7/city/lookup")
                lookup?.queryItems = [
                    URLQueryItem(name: "location", value: "\(place.longitude),\(place.latitude)"),
                    URLQueryItem(name: "key", value: key)
                ]
                guard let lookupURL = lookup?.url else { throw ForecastServiceError.badURL }
                let lookupResponse = try await get(lookupURL, as: QWeatherLookupResponse.self, timeout: 6)
                guard lookupResponse.code == "200",
                      let foundID = lookupResponse.location?.first?.id else {
                    entry.status = .failed("城市查询失败（code \(lookupResponse.code ?? "?")），请检查 Key / API Host")
                    return entry
                }
                locationID = foundID
                UserDefaults.standard.set(foundID, forKey: idCacheKey)
            }

            var forecast = URLComponents(string: "https://\(apiHost)/v7/weather/3d")
            forecast?.queryItems = [
                URLQueryItem(name: "location", value: locationID),
                URLQueryItem(name: "key", value: key)
            ]
            guard let forecastURL = forecast?.url else { throw ForecastServiceError.badURL }
            let response = try await get(forecastURL, as: QWeatherDailyResponse.self, timeout: 8)
            guard response.code == "200", let today = response.daily?.first else {
                entry.status = .failed("预报查询失败（code \(response.code ?? "?")）")
                return entry
            }
            entry.high = today.tempMax.flatMap(Double.init)
            entry.low = today.tempMin.flatMap(Double.init)
            entry.conditionText = today.textDay
            // 和风 3 天预报给的是降水量(mm)不是概率，概率留空显示「—」。
            entry.status = .available
            return entry
        } catch {
            entry.status = .failed(error.localizedDescription)
            return entry
        }
    }

    /// 彩云天气：按经纬度直接查，token 在 URL 路径里（彩云接口设计如此）。
    private func fetchCaiyunToday(place: Place) async
        -> (entry: ComparisonEntry, minutely: MinutePrecipitation?,
            response: CaiyunResponse?, configured: Bool) {
        var entry = ComparisonEntry(
            id: "caiyun", name: "彩云天气", origin: "国内商业气象",
            color: .pink, high: nil, low: nil,
            precipitationProbability: nil, conditionText: nil,
            status: .notConfigured
        )
        guard let key = KeychainStore.read(.caiyun) else { return (entry, nil, nil, false) }

        do {
            let urlString = "https://api.caiyunapp.com/v2.6/\(key)/\(place.longitude),\(place.latitude)/weather"
            var components = URLComponents(string: urlString)
            components?.queryItems = [
                URLQueryItem(name: "alert", value: "false"),
                URLQueryItem(name: "dailysteps", value: "10"),
                URLQueryItem(name: "hourlysteps", value: "48"),
                // metric:v2 让分钟降水返回 mm/h（默认 metric 是 0~1 雷达强度）；
                // 温度仍是摄氏度，不影响今日高低温共识。
                URLQueryItem(name: "unit", value: "metric:v2"),
                URLQueryItem(name: "lang", value: "zh_CN")
            ]
            guard let url = components?.url else { throw ForecastServiceError.badURL }
            let response = try await get(url, as: CaiyunResponse.self, timeout: 8)
            guard response.status == "ok" else {
                entry.status = .failed("彩云返回异常（status \(response.status ?? "?")），请检查 Key")
                return (entry, nil, nil, true)
            }
            // 分钟级降水单独解析：套餐无 minutely 权限时该字段缺失，
            // 只让降水卡回退逐小时提示，不影响今日高低温参与共识。
            let minutely = Self.parseMinutely(response.result)
            guard let temperature = response.result?.daily?.temperature?.first else {
                entry.status = .failed("彩云未返回今日温度")
                return (entry, minutely, response, true)
            }
            entry.high = temperature.max
            entry.low = temperature.min
            entry.conditionText = CaiyunSkycon.text(
                response.result?.daily?.skycon?.first?.value
            )
            entry.precipitationProbability =
                response.result?.daily?.precipitation?.first?.probability.map { $0 * 100 }
            entry.status = .available
            return (entry, minutely, response, true)
        } catch {
            entry.status = .failed(error.localizedDescription)
            return (entry, nil, nil, true)
        }
    }

    /// 彩云 minutely 容错解析：precipitation_2h 正常为 120 个逐分钟强度，
    /// 也兼容 24 个（每 5 分钟）/ 60 个（逐分钟 1 小时）等长度；
    /// 数组元素可为 null，概率可为 0~1 或 0~100。解析不出返回 nil。
    private static func parseMinutely(_ result: CaiyunResponse.ResultBody?) -> MinutePrecipitation? {
        guard let minutely = result?.minutely,
              minutely.status == nil || minutely.status == "ok" else { return nil }
        let raw = (minutely.precipitation2h ?? minutely.precipitation ?? [])
            .map { max($0 ?? 0, 0) }
        guard !raw.isEmpty else { return nil }
        // 每档分钟数：24 个按每 5 分钟，其余按逐分钟。
        let minutesPerItem = raw.count == 24 ? 5 : 1
        var sums = [Double](repeating: 0, count: 24)
        var counts = [Int](repeating: 0, count: 24)
        for (index, value) in raw.enumerated() {
            let bucket = index * minutesPerItem / 5
            guard bucket < 24 else { break }
            sums[bucket] += value
            counts[bucket] += 1
        }
        let buckets = zip(sums, counts).map { pair in
            pair.1 > 0 ? pair.0 / Double(pair.1) : 0
        }
        let probability = (minutely.probability ?? []).compactMap { $0 }.map {
            min(max($0 > 1 ? $0 / 100 : $0, 0), 1)
        }
        let description = [minutely.description, result?.forecastKeypoint]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        return MinutePrecipitation(buckets: buckets,
                                   probability: probability,
                                   description: description)
    }

    // MARK: 彩云主数据源覆盖

    /// 把彩云实时/逐小时/逐日覆盖到回退预报上。彩云逐小时按整点对齐，
    /// 逐日按日期对齐；对不齐或缺失的字段保留回退值，不清零。
    private static func applyCaiyun(_ caiyun: CaiyunResponse,
                                    to base: ForecastResponse,
                                    timeZone: TimeZone) -> ForecastResponse {
        var result = base
        let body = caiyun.result

        if var current = result.current, let rt = body?.realtime {
            if let v = rt.temperature { current.temperature = v }
            if let v = rt.apparentTemperature { current.apparentTemperature = v }
            if let v = rt.humidity { current.humidity = v * 100 }
            if let code = CaiyunSkycon.weatherCode(rt.skycon) { current.weatherCode = code }
            if rt.skycon != nil { current.isDay = CaiyunSkycon.isNight(rt.skycon) ? 0 : 1 }
            if let v = rt.precipitation?.local?.intensity { current.precipitation = v }
            if let v = rt.wind?.speed { current.windSpeed = v }
            if let v = rt.wind?.direction { current.windDirection = v }
            if let v = rt.pressure { current.surfacePressure = v / 100; current.pressureMSL = v / 100 }
            if let v = rt.cloudrate { current.cloudCover = v * 100 }
            result.current = current
        }

        if var hourly = result.hourly, let cy = body?.hourly {
            func map<T>(_ items: [T]?, _ key: (T) -> String?) -> [String: T] {
                var dict: [String: T] = [:]
                for item in items ?? [] {
                    if let raw = key(item), raw.count >= 13 {
                        dict[String(raw.prefix(13))] = item
                    }
                }
                return dict
            }
            let temps = map(cy.temperature) { $0.datetime }
            let skycons = map(cy.skycon) { $0.datetime }
            let precips = map(cy.precipitation) { $0.datetime }
            let winds = map(cy.wind) { $0.datetime }
            let visibilities = map(cy.visibility) { $0.datetime }
            let pressures = map(cy.pressure) { $0.datetime }
            let clouds = map(cy.cloudrate) { $0.datetime }
            let humidities = map(cy.humidity) { $0.datetime }
            let hourTimes = hourly.time
            func overlay(_ values: [Double?]?,
                         _ pick: (String) -> Double?) -> [Double?]? {
                guard var values else { return nil }
                for index in hourTimes.indices where index < values.count {
                    if let v = pick(String(hourTimes[index].prefix(13))) {
                        values[index] = v
                    }
                }
                return values
            }
            hourly.temperature = overlay(hourly.temperature) { temps[$0]?.value }
            hourly.precipitation = overlay(hourly.precipitation) { precips[$0]?.value }
            hourly.precipitationProbability = overlay(hourly.precipitationProbability) {
                precips[$0]?.probability.map { $0 <= 1 ? $0 * 100 : $0 }
            }
            hourly.windSpeed = overlay(hourly.windSpeed) { winds[$0]?.speed }
            hourly.windDirection = overlay(hourly.windDirection) { winds[$0]?.direction }
            hourly.visibility = overlay(hourly.visibility) {
                visibilities[$0]?.value.map { $0 * 1000 }  // km → m
            }
            hourly.surfacePressure = overlay(hourly.surfacePressure) {
                pressures[$0]?.value.map { $0 / 100 }      // Pa → hPa
            }
            hourly.cloudCover = overlay(hourly.cloudCover) {
                clouds[$0]?.value.map { $0 * 100 }
            }
            hourly.humidity = overlay(hourly.humidity) {
                humidities[$0]?.value.map { $0 <= 1 ? $0 * 100 : $0 }
            }
            if var codes = hourly.weatherCode {
                for index in hourTimes.indices where index < codes.count {
                    let key = String(hourTimes[index].prefix(13))
                    if let code = CaiyunSkycon.weatherCode(skycons[key]?.value) {
                        codes[index] = code
                    }
                }
                hourly.weatherCode = codes
            }
            result.hourly = hourly
        }

        if var daily = result.daily, let cy = body?.daily {
            func byDate<T>(_ items: [T]?, _ key: (T) -> String?) -> [String: T] {
                var dict: [String: T] = [:]
                for item in items ?? [] {
                    if let raw = key(item), raw.count >= 10 {
                        dict[String(raw.prefix(10))] = item
                    }
                }
                return dict
            }
            let temps = byDate(cy.temperature) { $0.date }
            let skycons = byDate(cy.skycon) { $0.date }
            let precips = byDate(cy.precipitation) { $0.date }
            let astros = byDate(cy.astro) { $0.date }
            for index in daily.time.indices {
                let day = String(daily.time[index].prefix(10))
                if let v = temps[day]?.max, index < (daily.temperatureMax?.count ?? 0) {
                    daily.temperatureMax?[index] = v
                }
                if let v = temps[day]?.min, index < (daily.temperatureMin?.count ?? 0) {
                    daily.temperatureMin?[index] = v
                }
                if let code = CaiyunSkycon.weatherCode(skycons[day]?.value),
                   index < (daily.weatherCode?.count ?? 0) {
                    daily.weatherCode?[index] = code
                }
                if let p = precips[day]?.probability,
                   index < (daily.precipitationProbabilityMax?.count ?? 0) {
                    daily.precipitationProbabilityMax?[index] = p <= 1 ? p * 100 : p
                }
                if let t = astros[day]?.sunrise?.time,
                   index < (daily.sunrise?.count ?? 0) {
                    daily.sunrise?[index] = "\(day)T\(t)"
                }
                if let t = astros[day]?.sunset?.time,
                   index < (daily.sunset?.count ?? 0) {
                    daily.sunset?[index] = "\(day)T\(t)"
                }
            }
            result.daily = daily
        }
        return result
    }

    /// 彩云空气质量 → 现有 AQI 卡结构（US AQI 口径优先，无则用中国 AQI 数值）。
    private static func caiyunAirQuality(_ caiyun: CaiyunResponse) -> AirQualityCurrent? {
        guard let aq = caiyun.result?.realtime?.airQuality,
              aq.aqi?.usa != nil || aq.aqi?.chn != nil else { return nil }
        return AirQualityCurrent(
            time: nil, pm10: aq.pm10, pm25: aq.pm25,
            carbonMonoxide: aq.co.map { $0 * 1000 },
            nitrogenDioxide: aq.no2, sulphurDioxide: aq.so2, ozone: aq.o3,
            usAQI: aq.aqi?.usa ?? aq.aqi?.chn,
            europeanAQI: nil)
    }

    // MARK: 通用 GET

    private func get<T: Decodable>(_ url: URL, as type: T.Type,
                                   timeout: TimeInterval = 10) async throws -> T {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw ForecastServiceError.http(http.statusCode)
        }
        guard !data.isEmpty else { throw ForecastServiceError.emptyResponse }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

/// 设置项的 UserDefaults 键（API Key 本身存 Keychain，不在这里）。
enum SettingsKeys {
    static let qweatherHost = "settings.qweatherHost"
    /// 外观模式（AppearanceMode.rawValue）：跟随系统 / 始终浅色 / 始终深色。
    static let appearanceMode = "settings.appearanceMode"
}

// MARK: - 国内数据源响应结构

private struct QWeatherLookupResponse: Decodable {
    var code: String?
    var location: [Item]?
    struct Item: Decodable { var id: String? }
}

private struct QWeatherDailyResponse: Decodable {
    var code: String?
    var daily: [Day]?
    struct Day: Decodable {
        var fxDate: String?
        var tempMax: String?
        var tempMin: String?
        var textDay: String?
    }
}

struct CaiyunResponse: Decodable {
    var status: String?
    var result: ResultBody?
    struct ResultBody: Decodable {
        var realtime: Realtime?
        var hourly: Hourly?
        var daily: Daily?
        var minutely: Minutely?
        var forecastKeypoint: String?
        enum CodingKeys: String, CodingKey {
            case realtime, hourly, daily, minutely
            case forecastKeypoint = "forecast_keypoint"
        }
    }
    struct Wind: Decodable { var speed: Double?; var direction: Double? }
    struct AirQuality: Decodable {
        var pm25: Double?
        var pm10: Double?
        var o3: Double?
        var so2: Double?
        var no2: Double?
        var co: Double?
        var aqi: AQI?
        struct AQI: Decodable { var chn: Double?; var usa: Double? }
    }
    struct Realtime: Decodable {
        var temperature: Double?
        var apparentTemperature: Double?
        var humidity: Double?          // 0~1
        var cloudrate: Double?         // 0~1
        var skycon: String?
        var visibility: Double?        // km
        var wind: Wind?
        var pressure: Double?          // Pa
        var precipitation: PrecipitationNow?
        var airQuality: AirQuality?
        enum CodingKeys: String, CodingKey {
            case temperature, humidity, cloudrate, skycon, visibility, wind, pressure, precipitation
            case apparentTemperature = "apparent_temperature"
            case airQuality = "air_quality"
        }
        struct PrecipitationNow: Decodable {
            var local: Local?
            struct Local: Decodable { var intensity: Double? }  // mm/h
        }
    }
    struct Hourly: Decodable {
        var temperature: [Value]?
        var skycon: [SkyconValue]?
        var precipitation: [PrecipitationValue]?
        var humidity: [Value]?
        var wind: [WindValue]?
        var visibility: [Value]?
        var pressure: [Value]?
        var cloudrate: [Value]?
        struct Value: Decodable { var datetime: String?; var value: Double? }
        struct SkyconValue: Decodable { var datetime: String?; var value: String? }
        struct PrecipitationValue: Decodable {
            var datetime: String?; var value: Double?; var probability: Double?
        }
        struct WindValue: Decodable {
            var datetime: String?; var speed: Double?; var direction: Double?
        }
    }
    struct Minutely: Decodable {
        var status: String?
        var description: String?
        var probability: [Double?]?
        var precipitation2h: [Double?]?
        var precipitation: [Double?]?
        enum CodingKeys: String, CodingKey {
            case status, description, probability, precipitation
            case precipitation2h = "precipitation_2h"
        }
    }
    struct Daily: Decodable {
        var temperature: [Temperature]?
        var skycon: [Skycon]?
        var precipitation: [Precipitation]?
        var astro: [Astro]?
    }
    struct Temperature: Decodable { var date: String?; var max: Double?; var min: Double? }
    struct Skycon: Decodable { var date: String?; var value: String? }
    struct Precipitation: Decodable { var date: String?; var probability: Double? }
    struct Astro: Decodable {
        var date: String?
        var sunrise: SunTime?
        var sunset: SunTime?
        struct SunTime: Decodable { var time: String? }  // "HH:mm"
    }
}
