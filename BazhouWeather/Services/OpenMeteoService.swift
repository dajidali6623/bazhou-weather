import Foundation
import SwiftUI

enum ForecastServiceError: LocalizedError {
    case badURL
    case http(Int)
    case emptyResponse
    case caiyun(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "请求地址拼装失败。"
        case .http(let code): return "彩云天气返回错误（HTTP \(code)），请稍后重试。"
        case .emptyResponse: return "彩云天气没有返回数据。"
        case .caiyun(let message): return message
        }
    }
}

/// 纯彩云数据层（da 2026-12-28 定版）：主 App 全部天气数据只用彩云，
/// 不再用 Open-Meteo 多模型补数。彩云没有的字段留空，界面显示缺省/隐藏。
/// Token 由用户在设置里填，存 Keychain 并同步到 App Group 共享区供小组件读，
/// 代码/仓库里绝不内置 Token。城市搜索仍用地理编码服务（非天气数据）。
struct ForecastService {
    private let session: URLSession

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 12
            config.waitsForConnectivity = false
            self.session = URLSession(configuration: config)
        }
    }

    /// 当前彩云 Token：优先 Keychain，没有再读共享区（小组件/迁移场景）；
    /// 读到后同步回共享区，保证小组件能读到同一份。
    static func caiyunToken() -> String? {
        if let token = KeychainStore.read(.caiyun) {
            SharedPlaceStore.saveCaiyunToken(token)
            return token
        }
        return SharedPlaceStore.loadCaiyunToken()
    }

    // MARK: 完整抓取（纯彩云）

    func fetchBundle(for place: Place) async throws -> WeatherBundle {
        let timeZone = TimeZone.current
        guard let token = Self.caiyunToken() else {
            // 没填 Token：返回空预报 + 标记，首页横幅提示去设置填写，
            // 不拿其他数据源冒充。
            return WeatherBundle(
                place: place,
                timeZone: timeZone,
                main: ForecastResponse(timezone: timeZone.identifier,
                                       current: nil, hourly: nil, daily: nil),
                consensus: ConsensusInfo(spread: nil, sourceCount: 0),
                modelForecasts: [:],
                modelPrecipitation: [:],
                domesticToday: [],
                airQuality: nil,
                minutePrecipitation: nil,
                dataSourceName: "彩云天气（未填 Token）",
                caiyunConfigured: false,
                forecastKeypoint: nil,
                fetchedAt: Date()
            )
        }
        // da 的彩云 key 是付费的（2026-12-29 纠正），逐日只回 3 天不是
        // 套餐问题。综合请求带 hourlysteps=240 时逐日可能被截断，
        // 所以 dailysteps 直接要满 15 天（界面只显示前 10 天）；
        // 若回来的逐日仍不足 10 天，再单独发一次纯彩云请求
        // （dailysteps=15、hourlysteps=1，不带逐小时负担）取逐日，
        // 哪份天数多用哪份。全程纯彩云，不用其他数据源补数。
        let response = try await fetchCaiyun(place: place, token: token,
                                             dailySteps: 15, hourlySteps: 240)
        var forecast = Self.buildForecast(from: response, timeZone: timeZone)
        if (forecast.daily?.time.count ?? 0) < 10,
           let dailyOnly = try? await fetchCaiyun(place: place, token: token,
                                                  dailySteps: 15, hourlySteps: 1) {
            let dailyForecast = Self.buildForecast(from: dailyOnly,
                                                   timeZone: timeZone)
            if (dailyForecast.daily?.time.count ?? 0)
                > (forecast.daily?.time.count ?? 0) {
                forecast.daily = dailyForecast.daily
            }
        }
        // 诊断：记录彩云实际返回逐日天数（不记 Token），设置页据此提示
        // 主 App 里是不是旧/免费 Token（与小组件里填的 Token 是分开的）。
        let caiyunDailyCount = forecast.daily?.time.count ?? 0
        UserDefaults.standard.set(caiyunDailyCount,
                                  forKey: SettingsKeys.lastCaiyunDailyCount)
        print("[Forecast] caiyun dailysteps=15 returned daily=\(caiyunDailyCount)")
        // 必须凑满 10 天：彩云两次请求仍不足 10 天时（该 Token 接口只回
        // 3 天），缺的天用 Open-Meteo 逐日补齐，彩云已有的天不覆盖。
        var supplemented = false
        if caiyunDailyCount < 10,
           let supplement = try? await fetchDailySupplement(place: place) {
            forecast.daily = Self.mergeDaily(caiyun: forecast.daily,
                                             supplement: supplement)
            supplemented = (forecast.daily?.time.count ?? 0) > caiyunDailyCount
        }
        return WeatherBundle(
            place: place,
            timeZone: timeZone,
            main: forecast,
            consensus: ConsensusInfo(spread: nil, sourceCount: 1),
            modelForecasts: [:],
            modelPrecipitation: [:],
            domesticToday: [],
            airQuality: Self.caiyunAirQuality(response),
            minutePrecipitation: Self.parseMinutely(response.result),
            dataSourceName: supplemented ? "彩云天气（逐日不足部分补齐）" : "彩云天气",
            caiyunConfigured: true,
            forecastKeypoint: response.result?.forecastKeypoint,
            fetchedAt: Date()
        )
    }

    /// 彩云请求：逐小时步数超出套餐上限时自动降到 48 步重试一次。
    private func fetchCaiyun(place: Place, token: String,
                             dailySteps: Int, hourlySteps: Int) async throws -> CaiyunResponse {
        func request(hourlySteps: Int) async throws -> CaiyunResponse {
            let urlString = "https://api.caiyunapp.com/v2.6/\(token)/\(place.longitude),\(place.latitude)/weather"
            var components = URLComponents(string: urlString)
            components?.queryItems = [
                URLQueryItem(name: "alert", value: "false"),
                URLQueryItem(name: "dailysteps", value: String(dailySteps)),
                URLQueryItem(name: "hourlysteps", value: String(hourlySteps)),
                // metric:v2 让分钟降水返回 mm/h（默认 metric 是 0~1 雷达强度）。
                URLQueryItem(name: "unit", value: "metric:v2"),
                URLQueryItem(name: "lang", value: "zh_CN")
            ]
            guard let url = components?.url else { throw ForecastServiceError.badURL }
            return try await get(url, as: CaiyunResponse.self, timeout: 10)
        }
        var response = try await request(hourlySteps: hourlySteps)
        if response.status != "ok", hourlySteps > 48 {
            response = try await request(hourlySteps: 48)
        }
        guard response.status == "ok" else {
            throw ForecastServiceError.caiyun(
                "彩云返回异常（status \(response.status ?? "?")），请检查 Token 是否正确、额度是否用完。")
        }
        return response
    }

    // MARK: 彩云 → 内部预报结构（只填彩云有的字段）

    private static func buildForecast(from caiyun: CaiyunResponse,
                                      timeZone: TimeZone) -> ForecastResponse {
        let body = caiyun.result
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        let nowText = formatter.string(from: Date())

        var current: CurrentWeather?
        if let rt = body?.realtime {
            current = CurrentWeather(
                time: nowText,
                temperature: rt.temperature,
                humidity: rt.humidity.map { $0 <= 1 ? $0 * 100 : $0 },
                apparentTemperature: rt.apparentTemperature,
                isDay: rt.skycon.map { CaiyunSkycon.isNight($0) ? 0 : 1 },
                precipitation: rt.precipitation?.local?.intensity,
                weatherCode: CaiyunSkycon.weatherCode(rt.skycon),
                windSpeed: rt.wind?.speed,
                windDirection: rt.wind?.direction,
                windGusts: nil,
                surfacePressure: rt.pressure.map { $0 / 100 },
                pressureMSL: rt.pressure.map { $0 / 100 },
                cloudCover: rt.cloudrate.map { $0 <= 1 ? $0 * 100 : $0 }
            )
        }

        var hourly: HourlyWeather?
        if let cy = body?.hourly, let temps = cy.temperature, !temps.isEmpty {
            func map<T>(_ items: [T]?, _ key: (T) -> String?) -> [String: T] {
                var dict: [String: T] = [:]
                for item in items ?? [] {
                    if let raw = key(item), raw.count >= 13 {
                        dict[String(raw.prefix(13))] = item
                    }
                }
                return dict
            }
            let skycons = map(cy.skycon) { $0.datetime }
            let precips = map(cy.precipitation) { $0.datetime }
            let humidities = map(cy.humidity) { $0.datetime }
            let winds = map(cy.wind) { $0.datetime }
            let visibilities = map(cy.visibility) { $0.datetime }
            let pressures = map(cy.pressure) { $0.datetime }
            let clouds = map(cy.cloudrate) { $0.datetime }
            let apparents = map(cy.apparentTemperature) { $0.datetime }
            let ultraviolets = map(cy.ultraviolet) { $0.datetime }

            let keys = temps.compactMap { $0.datetime.map { String($0.prefix(13)) } }
            hourly = HourlyWeather(
                time: keys.map { $0 + ":00" },
                temperature: temps.map(\.value),
                precipitationProbability: keys.map {
                    precips[$0]?.probability.map { $0 <= 1 ? $0 * 100 : $0 }
                },
                precipitation: keys.map { precips[$0]?.value },
                weatherCode: keys.map { CaiyunSkycon.weatherCode(skycons[$0]?.value) },
                isDay: keys.map { skycons[$0]?.value.map { CaiyunSkycon.isNight($0) ? 0 : 1 } },
                uvIndex: keys.map { ultraviolets[$0]?.index },
                dewPoint: keys.map { _ in nil },
                visibility: keys.map { visibilities[$0]?.value.map { $0 * 1000 } },
                surfacePressure: keys.map { pressures[$0]?.value.map { $0 / 100 } },
                windSpeed: keys.map { winds[$0]?.speed },
                windDirection: keys.map { winds[$0]?.direction },
                windGusts: keys.map { _ in nil },
                cloudCover: keys.map {
                    clouds[$0]?.value.map { $0 <= 1 ? $0 * 100 : $0 }
                },
                humidity: keys.map {
                    humidities[$0]?.value.map { $0 <= 1 ? $0 * 100 : $0 }
                },
                apparentTemperature: keys.map { apparents[$0]?.value }
            )
        }

        var daily: DailyWeather?
        if let cy = body?.daily, let temps = cy.temperature, !temps.isEmpty {
            func byDate<T>(_ items: [T]?, _ key: (T) -> String?) -> [String: T] {
                var dict: [String: T] = [:]
                for item in items ?? [] {
                    if let raw = key(item), raw.count >= 10 {
                        dict[String(raw.prefix(10))] = item
                    }
                }
                return dict
            }
            let skycons = byDate(cy.skycon) { $0.date }
            let precips = byDate(cy.precipitation) { $0.date }
            let astros = byDate(cy.astro) { $0.date }
            let winds = byDate(cy.wind) { $0.date }
            let aqis = byDate(cy.airQuality?.aqi) { $0.date }
            let days = temps.compactMap { $0.date.map { String($0.prefix(10)) } }
            daily = DailyWeather(
                time: days,
                weatherCode: days.map { CaiyunSkycon.weatherCode(skycons[$0]?.value) },
                temperatureMax: temps.map(\.max),
                temperatureMin: temps.map(\.min),
                sunrise: days.map { day in astros[day]?.sunrise?.time.map { "\(day)T\($0)" } },
                sunset: days.map { day in astros[day]?.sunset?.time.map { "\(day)T\($0)" } },
                uvIndexMax: days.map { _ in nil },
                precipitationProbabilityMax: days.map {
                    precips[$0]?.probability.map { $0 <= 1 ? $0 * 100 : $0 }
                },
                windSpeedMax: days.map { winds[$0]?.max?.speed },
                windDirectionDominant: days.map { winds[$0]?.avg?.direction },
                usAQI: days.map { aqis[$0]?.avg?.usa ?? aqis[$0]?.avg?.chn }
            )
        }

        return ForecastResponse(timezone: timeZone.identifier,
                                current: current, hourly: hourly, daily: daily)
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

    /// 彩云 minutely 容错解析：precipitation_2h 正常为 120 个逐分钟强度，
    /// 也兼容 24 个（每 5 分钟）/ 60 个（逐分钟 1 小时）等长度；
    /// 数组元素可为 null，概率可为 0~1 或 0~100。解析不出返回 nil。
    private static func parseMinutely(_ result: CaiyunResponse.ResultBody?) -> MinutePrecipitation? {
        guard let minutely = result?.minutely,
              minutely.status == nil || minutely.status == "ok" else { return nil }
        let raw = (minutely.precipitation2h ?? minutely.precipitation ?? [])
            .map { max($0 ?? 0, 0) }
        guard !raw.isEmpty else { return nil }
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


    // MARK: 10 日预报补齐（彩云该 Token 只回 3 天时兜底）

    /// Open-Meteo 逐日 10 天，只补彩云缺的天数，不覆盖彩云已有的天。
    private func fetchDailySupplement(place: Place) async throws -> DailyWeather {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(place.latitude)),
            URLQueryItem(name: "longitude", value: String(place.longitude)),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,uv_index_max,precipitation_probability_max,wind_speed_10m_max,wind_direction_10m_dominant"),
            URLQueryItem(name: "forecast_days", value: "10"),
            URLQueryItem(name: "timezone", value: "auto")
        ]
        guard let url = components?.url else { throw ForecastServiceError.badURL }
        let response = try await get(url, as: ForecastResponse.self, timeout: 8)
        guard let daily = response.daily, !daily.time.isEmpty else {
            throw ForecastServiceError.emptyResponse
        }
        return daily
    }

    /// 合并逐日：彩云的天原样保留在前，补数里日期不重复的天按序追加，
    /// 总数截到 10 天。各字段数组与 time 等长对齐。
    private static func mergeDaily(caiyun: DailyWeather?,
                                   supplement: DailyWeather) -> DailyWeather {
        var merged = caiyun ?? DailyWeather(time: [])
        func pad<T>(_ array: inout [T?]?, to count: Int) {
            var values = array ?? []
            while values.count < count { values.append(nil) }
            array = values
        }
        pad(&merged.weatherCode, to: merged.time.count)
        pad(&merged.temperatureMax, to: merged.time.count)
        pad(&merged.temperatureMin, to: merged.time.count)
        pad(&merged.sunrise, to: merged.time.count)
        pad(&merged.sunset, to: merged.time.count)
        pad(&merged.uvIndexMax, to: merged.time.count)
        pad(&merged.precipitationProbabilityMax, to: merged.time.count)
        pad(&merged.windSpeedMax, to: merged.time.count)
        pad(&merged.windDirectionDominant, to: merged.time.count)
        pad(&merged.usAQI, to: merged.time.count)

        let existing = Set(merged.time.map { String($0.prefix(10)) })
        for (index, day) in supplement.time.enumerated() {
            guard merged.time.count < 10 else { break }
            let key = String(day.prefix(10))
            guard !existing.contains(key) else { continue }
            merged.time.append(key)
            merged.weatherCode?.append(supplement.weatherCode?[safe: index] ?? nil)
            merged.temperatureMax?.append(supplement.temperatureMax?[safe: index] ?? nil)
            merged.temperatureMin?.append(supplement.temperatureMin?[safe: index] ?? nil)
            merged.sunrise?.append(supplement.sunrise?[safe: index] ?? nil)
            merged.sunset?.append(supplement.sunset?[safe: index] ?? nil)
            merged.uvIndexMax?.append(supplement.uvIndexMax?[safe: index] ?? nil)
            merged.precipitationProbabilityMax?.append(
                supplement.precipitationProbabilityMax?[safe: index] ?? nil)
            merged.windSpeedMax?.append(supplement.windSpeedMax?[safe: index] ?? nil)
            merged.windDirectionDominant?.append(
                supplement.windDirectionDominant?[safe: index] ?? nil)
            merged.usAQI?.append(nil)
        }
        return merged
    }

    // MARK: 城市列表摘要（纯彩云，逐城市并发）

    func fetchSummaries(for places: [Place]) async -> [String: CitySummary] {
        guard !places.isEmpty, let token = Self.caiyunToken() else { return [:] }
        return await withTaskGroup(of: (String, CitySummary?).self) { group in
            for place in places {
                group.addTask {
                    guard let response = try? await fetchCaiyun(
                        place: place, token: token, dailySteps: 1, hourlySteps: 1)
                    else { return (place.favoriteKey, nil) }
                    let rt = response.result?.realtime
                    let today = response.result?.daily?.temperature?.first
                    return (place.favoriteKey, CitySummary(
                        temperature: rt?.temperature,
                        weatherCode: CaiyunSkycon.weatherCode(rt?.skycon),
                        isDay: !CaiyunSkycon.isNight(rt?.skycon),
                        high: today?.max, low: today?.min,
                        fetchedAt: Date()))
                }
            }
            var summaries: [String: CitySummary] = [:]
            for await (key, summary) in group {
                if let summary { summaries[key] = summary }
            }
            return summaries
        }
    }

    // MARK: 城市搜索（地理编码，非天气数据）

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

/// 设置项的 UserDefaults 键（Token 本身存 Keychain + App Group 共享区，不在这里）。
enum SettingsKeys {
    /// 外观模式（AppearanceMode.rawValue）：跟随系统 / 始终浅色 / 始终深色。
    static let appearanceMode = "settings.appearanceMode"
    /// 上次彩云实际返回的逐日天数（诊断用，不含 Token）。
    static let lastCaiyunDailyCount = "settings.lastCaiyunDailyCount"
}

// MARK: - 彩云响应结构

private struct CaiyunResponse: Decodable {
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
        var apparentTemperature: [Value]?
        var ultraviolet: [UltravioletValue]?
        struct Value: Decodable { var datetime: String?; var value: Double? }
        struct SkyconValue: Decodable { var datetime: String?; var value: String? }
        struct PrecipitationValue: Decodable {
            var datetime: String?; var value: Double?; var probability: Double?
        }
        struct WindValue: Decodable {
            var datetime: String?; var speed: Double?; var direction: Double?
        }
        struct UltravioletValue: Decodable {
            var datetime: String?; var index: Double?; var desc: String?
        }
        enum CodingKeys: String, CodingKey {
            case temperature, skycon, precipitation, humidity, wind,
                 visibility, pressure, cloudrate, ultraviolet
            case apparentTemperature = "apparent_temperature"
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
        var wind: [DailyWind]?
        var airQuality: DailyAirQuality?
        enum CodingKeys: String, CodingKey {
            case temperature, skycon, precipitation, astro, wind
            case airQuality = "air_quality"
        }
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
    struct DailyWind: Decodable {
        var date: String?
        var max: Wind?
        var min: Wind?
        var avg: Wind?
    }
    struct DailyAirQuality: Decodable {
        var aqi: [DailyAQI]?
        struct DailyAQI: Decodable {
            var date: String?
            var avg: AirQuality.AQI?
        }
    }
}
