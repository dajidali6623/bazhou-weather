import Foundation
import SwiftUI

enum ForecastServiceError: LocalizedError {
    case badURL
    case http(Int)
    case emptyResponse
    case caiyun(String)
    case seniverse(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "请求地址拼装失败。"
        case .http(let code): return "彩云天气返回错误（HTTP \(code)），请稍后重试。"
        case .emptyResponse: return "彩云天气没有返回数据。"
        case .caiyun(let message): return message
        case .seniverse(let message): return message
        }
    }
}

/// 数据层：设置里切换彩云/心知（da 2026-12-29 定版），选哪个用哪个，
/// 不混源（逐日不足 10 天时缺的天数补齐并在数据源名注明）。
/// Key 由用户在设置里填，存 Keychain 并同步到 App Group 共享区供小组件读，
/// 代码/仓库里绝不内置 Key。城市搜索仍用地理编码服务（非天气数据）。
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

    static func seniverseKey() -> String? {
        if let key = KeychainStore.read(.seniverse) {
            SharedPlaceStore.saveSeniverseKey(key)
            return key
        }
        return SharedPlaceStore.loadSeniverseKey()
    }

    /// 当前选中的数据源：主 App 设置优先，共享区兜底，默认彩云。
    static var selectedSource: WeatherDataSource {
        if let raw = UserDefaults.standard.string(forKey: SettingsKeys.dataSource),
           let source = WeatherDataSource(rawValue: raw) {
            return source
        }
        return SharedPlaceStore.loadDataSource()
    }

    // MARK: 完整抓取（按设置切换彩云/心知）

    func fetchBundle(for place: Place) async throws -> WeatherBundle {
        switch Self.selectedSource {
        case .caiyun: return try await fetchCaiyunBundle(for: place)
        case .seniverse: return try await fetchSeniverseBundle(for: place)
        }
    }

    private func emptyBundle(place: Place, source: WeatherDataSource) -> WeatherBundle {
        let timeZone = TimeZone.current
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
            dataSourceName: "\(source.title)（未填 Key）",
            caiyunConfigured: false,
            forecastKeypoint: nil,
            fetchedAt: Date()
        )
    }

    private func fetchCaiyunBundle(for place: Place) async throws -> WeatherBundle {
        let timeZone = TimeZone.current
        guard let token = Self.caiyunToken() else {
            // 没填 Token：返回空预报 + 标记，首页横幅提示去设置填写，
            // 不拿其他数据源冒充。
            return emptyBundle(place: place, source: .caiyun)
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

    // MARK: 心知天气（设置切换到心知时）

    /// 心知 V3：实况 + 逐日 + 逐小时 + 空气质量四个接口并发。
    /// 免费用户只有实况和未来 3 天逐日，逐小时/空气接口会报错——
    /// 这两个失败不拖垮整包，对应卡片隐藏/留空。逐日不足 10 天
    /// 同彩云口径补齐缺的天数并在数据源名注明。
    private func fetchSeniverseBundle(for place: Place) async throws -> WeatherBundle {
        let timeZone = TimeZone.current
        guard let key = Self.seniverseKey() else {
            return emptyBundle(place: place, source: .seniverse)
        }
        async let nowTask = fetchSeniverseNow(place: place, key: key)
        async let dailyTask = fetchSeniverseDaily(place: place, key: key)
        async let hourlyTask = try? fetchSeniverseHourly(place: place, key: key)
        async let airTask = try? fetchSeniverseAir(place: place, key: key)
        let now = try await nowTask
        let daily = try await dailyTask
        let hourly = await hourlyTask
        let air = await airTask

        var forecast = Self.buildSeniverseForecast(now: now, daily: daily,
                                                   hourly: hourly,
                                                   timeZone: timeZone)
        let seniverseDailyCount = forecast.daily?.time.count ?? 0
        print("[Forecast] seniverse returned daily=\(seniverseDailyCount)")
        var supplemented = false
        if seniverseDailyCount < 10,
           let supplement = try? await fetchDailySupplement(place: place) {
            forecast.daily = Self.mergeDaily(caiyun: forecast.daily,
                                             supplement: supplement)
            supplemented = (forecast.daily?.time.count ?? 0) > seniverseDailyCount
        }
        return WeatherBundle(
            place: place,
            timeZone: timeZone,
            main: forecast,
            consensus: ConsensusInfo(spread: nil, sourceCount: 1),
            modelForecasts: [:],
            modelPrecipitation: [:],
            domesticToday: [],
            airQuality: air.flatMap(Self.seniverseAirQuality),
            minutePrecipitation: nil,
            dataSourceName: supplemented ? "心知天气（逐日不足部分补齐）" : "心知天气",
            caiyunConfigured: true,
            forecastKeypoint: nil,
            fetchedAt: Date()
        )
    }

    private func seniverseURL(path: String, place: Place, key: String,
                              extra: [URLQueryItem] = []) throws -> URL {
        var components = URLComponents(string: "https://api.seniverse.com/v3/\(path)")
        components?.queryItems = [
            URLQueryItem(name: "key", value: key),
            // 心知经纬度格式：纬度:经度
            URLQueryItem(name: "location", value: "\(place.latitude):\(place.longitude)"),
            URLQueryItem(name: "language", value: "zh-Hans"),
            URLQueryItem(name: "unit", value: "c")
        ] + extra
        guard let url = components?.url else { throw ForecastServiceError.badURL }
        return url
    }

    private func fetchSeniverseNow(place: Place, key: String) async throws -> SeniverseNowResponse {
        let url = try seniverseURL(path: "weather/now.json", place: place, key: key)
        let response = try await get(url, as: SeniverseNowResponse.self, timeout: 10)
        guard response.results?.first?.now != nil else {
            throw ForecastServiceError.seniverse(
                "心知返回异常，请检查 Key 是否正确、额度是否用完。")
        }
        return response
    }

    /// 逐日先要 15 天（付费），失败/不足时退到 3 天（免费上限）再试。
    private func fetchSeniverseDaily(place: Place, key: String) async throws -> SeniverseDailyResponse {
        for days in [15, 3] {
            let url = try seniverseURL(path: "weather/daily.json", place: place, key: key,
                                       extra: [URLQueryItem(name: "start", value: "0"),
                                               URLQueryItem(name: "days", value: String(days))])
            if let response = try? await get(url, as: SeniverseDailyResponse.self, timeout: 10),
               !(response.results?.first?.daily ?? []).isEmpty {
                return response
            }
        }
        throw ForecastServiceError.seniverse(
            "心知逐日预报返回异常，请检查 Key 是否正确、额度是否用完。")
    }

    /// 逐小时先要 72 小时，失败退 24 小时；免费用户无此接口，失败抛错由上层容错。
    private func fetchSeniverseHourly(place: Place, key: String) async throws -> SeniverseHourlyResponse {
        for hours in [72, 24] {
            let url = try seniverseURL(path: "weather/hourly.json", place: place, key: key,
                                       extra: [URLQueryItem(name: "start", value: "0"),
                                               URLQueryItem(name: "hours", value: String(hours))])
            if let response = try? await get(url, as: SeniverseHourlyResponse.self, timeout: 10),
               !(response.results?.first?.hourly ?? []).isEmpty {
                return response
            }
        }
        throw ForecastServiceError.emptyResponse
    }

    private func fetchSeniverseAir(place: Place, key: String) async throws -> SeniverseAirResponse {
        let url = try seniverseURL(path: "air/now.json", place: place, key: key,
                                   extra: [URLQueryItem(name: "scope", value: "city")])
        return try await get(url, as: SeniverseAirResponse.self, timeout: 10)
    }

    /// 心知 → 内部预报结构。心知数值多为字符串，FlexDouble 容错解析；
    /// 没有的字段（阵风、露点、UV 等）留空，界面隐藏。
    private static func buildSeniverseForecast(now: SeniverseNowResponse,
                                               daily: SeniverseDailyResponse,
                                               hourly: SeniverseHourlyResponse?,
                                               timeZone: TimeZone) -> ForecastResponse {
        let dailyItems = daily.results?.first?.daily ?? []
        let sunrise = dailyItems.first?.sunrise
        let sunset = dailyItems.first?.sunset
        func isDay(at date: Date) -> Int {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = timeZone
            formatter.dateFormat = "HH:mm"
            let nowText = formatter.string(from: date)
            if let sunrise, let sunset, !sunrise.isEmpty, !sunset.isEmpty {
                return (nowText >= sunrise && nowText < sunset) ? 1 : 0
            }
            let hour = Calendar.current.component(.hour, from: date)
            return (7..<19).contains(hour) ? 1 : 0
        }

        var current: CurrentWeather?
        if let item = now.results?.first?.now {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = timeZone
            formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
            current = CurrentWeather(
                time: formatter.string(from: Date()),
                temperature: item.temperature?.value,
                humidity: item.humidity?.value,
                apparentTemperature: item.feelsLike?.value,
                isDay: isDay(at: Date()),
                precipitation: nil,
                weatherCode: SeniverseCode.weatherCode(item.code),
                windSpeed: item.windSpeed?.value,
                windDirection: item.windDirectionDegree?.value,
                windGusts: nil,
                surfacePressure: item.pressure?.value,
                pressureMSL: item.pressure?.value,
                cloudCover: item.clouds?.value
            )
        }

        var hourlyWeather: HourlyWeather?
        if let items = hourly?.results?.first?.hourly, !items.isEmpty {
            // 心知 time 形如 2026-12-29T13:00:00+08:00，截到分钟与内部格式对齐。
            let times = items.map { String(($0.time ?? "").prefix(16)) }
            hourlyWeather = HourlyWeather(
                time: times,
                temperature: items.map { $0.temperature?.value },
                precipitationProbability: items.map { _ in nil },
                precipitation: items.map { $0.rainfall?.value ?? $0.precipitation?.value },
                weatherCode: items.map { SeniverseCode.weatherCode($0.code) },
                isDay: times.map { text in
                    APIDate.parse(text, timeZone: timeZone).map { isDay(at: $0) }
                },
                uvIndex: items.map { _ in nil },
                dewPoint: items.map { _ in nil },
                visibility: items.map { _ in nil },
                surfacePressure: items.map { $0.pressure?.value },
                windSpeed: items.map { $0.windSpeed?.value },
                windDirection: items.map { $0.windDirectionDegree?.value },
                windGusts: items.map { _ in nil },
                cloudCover: items.map { $0.clouds?.value },
                humidity: items.map { $0.humidity?.value },
                apparentTemperature: items.map { $0.feelsLike?.value }
            )
        }

        var dailyWeather: DailyWeather?
        if !dailyItems.isEmpty {
            dailyWeather = DailyWeather(
                time: dailyItems.map { $0.date ?? "" },
                weatherCode: dailyItems.map { SeniverseCode.weatherCode($0.codeDay) },
                temperatureMax: dailyItems.map { $0.high?.value },
                temperatureMin: dailyItems.map { $0.low?.value },
                sunrise: dailyItems.map { item in
                    item.sunrise.map { "\(item.date ?? "")T\($0)" }
                },
                sunset: dailyItems.map { item in
                    item.sunset.map { "\(item.date ?? "")T\($0)" }
                },
                uvIndexMax: dailyItems.map { _ in nil },
                precipitationProbabilityMax: dailyItems.map {
                    $0.precip?.value.map { $0 <= 1 ? $0 * 100 : $0 }
                },
                windSpeedMax: dailyItems.map { $0.windSpeed?.value },
                windDirectionDominant: dailyItems.map { $0.windDirectionDegree?.value },
                usAQI: dailyItems.map { _ in nil }
            )
        }

        return ForecastResponse(timezone: timeZone.identifier,
                                current: current, hourly: hourlyWeather,
                                daily: dailyWeather)
    }

    /// 心知空气质量：AQI 是国标口径，界面标的是 US AQI，
    /// 所以按 PM2.5/PM10 浓度换算 US AQI（EPA 断点），不直接套国标数值。
    private static func seniverseAirQuality(_ response: SeniverseAirResponse) -> AirQualityCurrent? {
        guard let city = response.results?.first?.air?.city else { return nil }
        let usAQI = [city.pm25?.value.flatMap { usAQIFromPM25($0) },
                     city.pm10?.value.flatMap { usAQIFromPM10($0) }]
            .compactMap { $0 }.max()
        guard usAQI != nil || city.pm25?.value != nil else { return nil }
        return AirQualityCurrent(
            time: nil, pm10: city.pm10?.value, pm25: city.pm25?.value,
            carbonMonoxide: city.co?.value.map { $0 * 1000 },
            nitrogenDioxide: city.no2?.value, sulphurDioxide: city.so2?.value,
            ozone: city.o3?.value,
            usAQI: usAQI,
            europeanAQI: nil)
    }

    private static func usAQIFromPM25(_ concentration: Double) -> Double? {
        // EPA PM2.5 断点（μg/m³ → AQI）
        let breakpoints: [(Double, Double, Double, Double)] = [
            (0, 12.0, 0, 50), (12.1, 35.4, 51, 100), (35.5, 55.4, 101, 150),
            (55.5, 150.4, 151, 200), (150.5, 250.4, 201, 300),
            (250.5, 350.4, 301, 400), (350.5, 500.4, 401, 500)
        ]
        return interpolateAQI(concentration, breakpoints: breakpoints)
    }

    private static func usAQIFromPM10(_ concentration: Double) -> Double? {
        let breakpoints: [(Double, Double, Double, Double)] = [
            (0, 54, 0, 50), (55, 154, 51, 100), (155, 254, 101, 150),
            (255, 354, 151, 200), (355, 424, 201, 300),
            (425, 504, 301, 400), (505, 604, 401, 500)
        ]
        return interpolateAQI(concentration, breakpoints: breakpoints)
    }

    private static func interpolateAQI(
        _ concentration: Double,
        breakpoints: [(Double, Double, Double, Double)]) -> Double? {
        guard concentration >= 0 else { return nil }
        for (low, high, aqiLow, aqiHigh) in breakpoints where concentration <= high {
            guard high > low else { return aqiHigh }
            return aqiLow + (aqiHigh - aqiLow) * (concentration - low) / (high - low)
        }
        return 500
    }

    // MARK: 城市列表摘要（按选中数据源，逐城市并发）

    func fetchSummaries(for places: [Place]) async -> [String: CitySummary] {
        if Self.selectedSource == .seniverse {
            return await fetchSeniverseSummaries(for: places)
        }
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

    /// 心知城市摘要：逐城市并发实况 + 今日逐日。
    private func fetchSeniverseSummaries(for places: [Place]) async -> [String: CitySummary] {
        guard !places.isEmpty, let key = Self.seniverseKey() else { return [:] }
        return await withTaskGroup(of: (String, CitySummary?).self) { group in
            for place in places {
                group.addTask {
                    async let nowTask = try? fetchSeniverseNow(place: place, key: key)
                    async let dailyTask = try? fetchSeniverseDaily(place: place, key: key)
                    let now = await nowTask
                    let daily = await dailyTask
                    guard now != nil || daily != nil else {
                        return (place.favoriteKey, nil)
                    }
                    let item = now?.results?.first?.now
                    let today = daily?.results?.first?.daily?.first
                    let hour = Calendar.current.component(.hour, from: Date())
                    return (place.favoriteKey, CitySummary(
                        temperature: item?.temperature?.value,
                        weatherCode: SeniverseCode.weatherCode(item?.code),
                        isDay: (7..<19).contains(hour),
                        high: today?.high?.value, low: today?.low?.value,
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
    /// 数据源选择（WeatherDataSource.rawValue）：彩云 / 心知。
    static let dataSource = "settings.dataSource"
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


// MARK: - 心知响应结构（数值多为字符串，FlexDouble 容错）

/// 心知数值字段可能是字符串也可能是数字，统一解析成 Double。
struct FlexDouble: Decodable {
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

struct SeniverseNowResponse: Decodable {
    var results: [Result]?
    struct Result: Decodable { var now: Now?; var lastUpdate: String?
        enum CodingKeys: String, CodingKey { case now; case lastUpdate = "last_update" } }
    struct Now: Decodable {
        var text: String?
        var code: String?
        var temperature: FlexDouble?
        var feelsLike: FlexDouble?
        var humidity: FlexDouble?
        var pressure: FlexDouble?
        var visibility: FlexDouble?
        var windDirection: String?
        var windDirectionDegree: FlexDouble?
        var windSpeed: FlexDouble?
        var clouds: FlexDouble?
        enum CodingKeys: String, CodingKey {
            case text, code, temperature, humidity, pressure, visibility, clouds
            case feelsLike = "feels_like"
            case windDirection = "wind_direction"
            case windDirectionDegree = "wind_direction_degree"
            case windSpeed = "wind_speed"
        }
    }
}

struct SeniverseDailyResponse: Decodable {
    var results: [Result]?
    struct Result: Decodable { var daily: [Day]? }
    struct Day: Decodable {
        var date: String?
        var textDay: String?
        var codeDay: String?
        var textNight: String?
        var codeNight: String?
        var high: FlexDouble?
        var low: FlexDouble?
        var precip: FlexDouble?
        var rainfall: FlexDouble?
        var windDirection: String?
        var windDirectionDegree: FlexDouble?
        var windSpeed: FlexDouble?
        var humidity: FlexDouble?
        var sunrise: String?
        var sunset: String?
        enum CodingKeys: String, CodingKey {
            case date, high, low, precip, rainfall, humidity, sunrise, sunset
            case textDay = "text_day"
            case codeDay = "code_day"
            case textNight = "text_night"
            case codeNight = "code_night"
            case windDirection = "wind_direction"
            case windDirectionDegree = "wind_direction_degree"
            case windSpeed = "wind_speed"
        }
    }
}

struct SeniverseHourlyResponse: Decodable {
    var results: [Result]?
    struct Result: Decodable { var hourly: [Hour]? }
    struct Hour: Decodable {
        var time: String?
        var text: String?
        var code: String?
        var temperature: FlexDouble?
        var feelsLike: FlexDouble?
        var humidity: FlexDouble?
        var pressure: FlexDouble?
        var windDirection: String?
        var windDirectionDegree: FlexDouble?
        var windSpeed: FlexDouble?
        var clouds: FlexDouble?
        var rainfall: FlexDouble?
        var precipitation: FlexDouble?
        enum CodingKeys: String, CodingKey {
            case time, text, code, temperature, humidity, pressure, clouds,
                 rainfall, precipitation
            case feelsLike = "feels_like"
            case windDirection = "wind_direction"
            case windDirectionDegree = "wind_direction_degree"
            case windSpeed = "wind_speed"
        }
    }
}

struct SeniverseAirResponse: Decodable {
    var results: [Result]?
    struct Result: Decodable { var air: Air? }
    struct Air: Decodable { var city: City? }
    struct City: Decodable {
        var aqi: FlexDouble?
        var pm25: FlexDouble?
        var pm10: FlexDouble?
        var so2: FlexDouble?
        var no2: FlexDouble?
        var co: FlexDouble?
        var o3: FlexDouble?
    }
}
