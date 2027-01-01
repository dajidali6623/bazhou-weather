import Foundation
import SwiftUI

enum ForecastServiceError: LocalizedError {
    case badURL
    case http(Int)
    case emptyResponse
    case caiyun(String)
    case tencent(String)
    case amap(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "请求地址拼装失败。"
        case .http(let code):
            switch code {
            case 401, 403: return "Key 无效或没有权限，请在设置里检查。"
            case 429: return "请求太频繁或额度用完，请稍后再试。"
            default: return "数据源返回错误（HTTP \(code)），请稍后重试。"
            }
        case .emptyResponse: return "数据源没有返回数据。"
        case .caiyun(let message): return message
        case .tencent(let message): return message
        case .amap(let message): return message
        }
    }
}

/// 数据层：设置里切换彩云/腾讯/高德（da 2026-12-29 定版，心知已去掉），选哪个用哪个，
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

    static func tencentKey() -> String? {
        if let key = KeychainStore.read(.tencent) {
            SharedPlaceStore.saveTencentKey(key)
            return key
        }
        return SharedPlaceStore.loadTencentKey()
    }

    static func amapKey() -> String? {
        if let key = KeychainStore.read(.amap) {
            SharedPlaceStore.saveAmapKey(key)
            return key
        }
        return SharedPlaceStore.loadAmapKey()
    }

    /// 当前选中的数据源：主 App 设置优先，共享区兜底，默认彩云。
    static var selectedSource: WeatherDataSource {
        if let raw = UserDefaults.standard.string(forKey: SettingsKeys.dataSource),
           let source = WeatherDataSource(rawValue: raw) {
            return source
        }
        return SharedPlaceStore.loadDataSource()
    }

    // MARK: 完整抓取（按设置切换彩云/腾讯/高德）

    func fetchBundle(for place: Place) async throws -> WeatherBundle {
        var bundle: WeatherBundle
        switch Self.selectedSource {
        case .caiyun: bundle = try await fetchCaiyunBundle(for: place)
        case .tencent: bundle = try await fetchTencentBundle(for: place)
        case .amap: bundle = try await fetchAmapBundle(for: place)
        }
        // 降雨图必须是未来 2 小时分钟级（da 多次强调，他是分钟级数据源）。
        // 综合接口没带 minutely、或当前选的不是彩云时，只要填了彩云
        // Token 就单独请求分钟接口补上，首页不再退回长跨度逐小时柱。
        if bundle.minutePrecipitation == nil,
           let token = Self.caiyunToken(),
           let minutely = try? await fetchCaiyunMinutely(place: place,
                                                          token: token) {
            bundle.minutePrecipitation = minutely
        }
        return bundle
    }

    /// 彩云分钟级降水专用接口（综合接口不带 minutely 时的补数路径）。
    private func fetchCaiyunMinutely(place: Place,
                                     token: String) async throws -> MinutePrecipitation {
        let urlString = "https://api.caiyunapp.com/v2.6/\(token)/\(place.longitude),\(place.latitude)/minutely"
        var components = URLComponents(string: urlString)
        components?.queryItems = [
            URLQueryItem(name: "unit", value: "metric:v2"),
            URLQueryItem(name: "lang", value: "zh_CN")
        ]
        guard let url = components?.url else { throw ForecastServiceError.badURL }
        let response = try await get(url, as: CaiyunResponse.self, timeout: 10)
        guard let minutely = Self.parseMinutely(response.result) else {
            throw ForecastServiceError.emptyResponse
        }
        return minutely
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
        var forecast = Self.buildForecast(from: response, place: place, timeZone: timeZone)
        if (forecast.daily?.time.count ?? 0) < 10,
           let dailyOnly = try? await fetchCaiyun(place: place, token: token,
                                                  dailySteps: 15, hourlySteps: 1) {
            let dailyForecast = Self.buildForecast(from: dailyOnly, place: place,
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
                                      place: Place,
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
                apparentTemperature: rt.apparentTemperature
                    ?? body?.hourly?.apparentTemperature?.first?.value
                    ?? ApparentTemperature.estimate(
                        temperature: rt.temperature,
                        humidityPercent: rt.humidity.map { $0 <= 1 ? $0 * 100 : $0 },
                        windKmh: rt.wind?.speed),
                isDay: CaiyunSkycon.isDay(rt.skycon, date: Date(),
                                         latitude: place.latitude,
                                         longitude: place.longitude) ? 1 : 0,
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
                isDay: keys.map { key -> Int? in
                    guard let date = APIDate.parse(key + ":00", timeZone: timeZone)
                    else { return nil }
                    return CaiyunSkycon.isDay(skycons[key]?.value, date: date,
                                              latitude: place.latitude,
                                              longitude: place.longitude) ? 1 : 0
                },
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
                weatherCode: days.map {
                    CaiyunSkycon.weatherCode(skycons[$0]?.dayValue ?? skycons[$0]?.value)
                },
                nightWeatherCode: days.map {
                    CaiyunSkycon.weatherCode(skycons[$0]?.nightValue ?? skycons[$0]?.value)
                },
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
                usAQI: days.map { aqis[$0]?.avg?.usa }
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
            usAQI: aq.aqi?.usa,
            europeanAQI: nil)
    }

    /// 彩云 minutely 容错解析：precipitation_2h 正常为 120 个逐分钟强度，
    /// 也兼容 24 个（每 5 分钟）/ 60 个（逐分钟 1 小时）等长度；
    /// 数组元素可为 null，概率可为 0~1 或 0~100。解析不出返回 nil。
    private static func parseMinutely(_ result: CaiyunResponse.ResultBody?) -> MinutePrecipitation? {
        // 不以 status 把关：有降水数组就用，状态字段各套餐写法不一。
        guard let minutely = result?.minutely else { return nil }
        let raw = (minutely.precipitation2h ?? minutely.precipitation ?? [])
            .map { max($0?.value ?? 0, 0) }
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
        let probability = (minutely.probability ?? []).compactMap { $0?.value }.map {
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
        pad(&merged.nightWeatherCode, to: merged.time.count)
        pad(&merged.temperatureMax, to: merged.time.count)
        pad(&merged.temperatureMin, to: merged.time.count)
        pad(&merged.sunrise, to: merged.time.count)
        pad(&merged.sunset, to: merged.time.count)
        pad(&merged.uvIndexMax, to: merged.time.count)
        pad(&merged.precipitationProbabilityMax, to: merged.time.count)
        pad(&merged.windSpeedMax, to: merged.time.count)
        pad(&merged.windDirectionDominant, to: merged.time.count)
        pad(&merged.usAQI, to: merged.time.count)

        // 已有天缺的日出/日落/UV/降水概率用补数同日填（腾讯不给这些）。
        for (index, day) in merged.time.enumerated() {
            let key = String(day.prefix(10))
            guard let sIndex = supplement.time.firstIndex(
                where: { String($0.prefix(10)) == key }) else { continue }
            if merged.sunrise?[safe: index] ?? nil == nil {
                merged.sunrise?[index] = supplement.sunrise?[safe: sIndex] ?? nil
            }
            if merged.sunset?[safe: index] ?? nil == nil {
                merged.sunset?[index] = supplement.sunset?[safe: sIndex] ?? nil
            }
            if merged.uvIndexMax?[safe: index] ?? nil == nil {
                merged.uvIndexMax?[index] =
                    supplement.uvIndexMax?[safe: sIndex] ?? nil
            }
            if merged.precipitationProbabilityMax?[safe: index] ?? nil == nil {
                merged.precipitationProbabilityMax?[index] =
                    supplement.precipitationProbabilityMax?[safe: sIndex] ?? nil
            }
        }
        let existing = Set(merged.time.map { String($0.prefix(10)) })
        for (index, day) in supplement.time.enumerated() {
            guard merged.time.count < 10 else { break }
            let key = String(day.prefix(10))
            guard !existing.contains(key) else { continue }
            merged.time.append(key)
            merged.weatherCode?.append(supplement.weatherCode?[safe: index] ?? nil)
            merged.nightWeatherCode?.append(supplement.nightWeatherCode?[safe: index] ?? nil)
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

    // MARK: 腾讯位置（设置切换到腾讯时）

    /// 腾讯位置 WebService 天气：实况（带空气质量）+ 未来 7 天 +
    /// 未来 24 小时三个请求串行限速（腾讯每秒请求量有上限，
    /// da 2026-12-29 实测，并发会被限流）。逐小时失败不拖垮整包。
    /// 逐日只有 7 天，不足 10 天同彩云口径补齐缺的天数并注明。
    private func fetchTencentBundle(for place: Place) async throws -> WeatherBundle {
        let timeZone = TimeZone.current
        guard let key = Self.tencentKey() else {
            return emptyBundle(place: place, source: .tencent)
        }
        // 串行请求，不要并发打腾讯（每秒请求量上限）。
        let now = try await fetchTencent(place: place, key: key, type: "now",
                                         extra: [URLQueryItem(name: "added_fields",
                                                              value: "air")])
        let future = try await fetchTencent(place: place, key: key, type: "future",
                                            extra: [URLQueryItem(name: "get_md",
                                                                 value: "1"),
                                                    URLQueryItem(name: "added_fields",
                                                                 value: "air")])
        let hours = try? await fetchTencent(place: place, key: key,
                                            type: "hours")
        guard now.result?.realtime?.first?.infos != nil
                || !(future.result?.forecast?.first?.infos ?? []).isEmpty else {
            throw ForecastServiceError.tencent(
                "腾讯返回异常，请检查 Key 是否正确、是否勾了 WebServiceAPI、额度是否用完。")
        }

        var forecast = Self.buildTencentForecast(now: now, future: future,
                                                 hours: hours, place: place,
                                                 timeZone: timeZone)
        let tencentDailyCount = forecast.daily?.time.count ?? 0
        print("[Forecast] tencent returned daily=\(tencentDailyCount)")
        var supplemented = false
        if tencentDailyCount < 10,
           let supplement = try? await fetchDailySupplement(place: place) {
            forecast.daily = Self.mergeDaily(caiyun: forecast.daily,
                                             supplement: supplement)
            supplemented = (forecast.daily?.time.count ?? 0) > tencentDailyCount
            // 腾讯不给日出/日落，逐小时昼夜按补齐后的逐日日出日落校正。
            forecast.hourly = Self.fixHourlyIsDay(forecast.hourly,
                                                  daily: forecast.daily)
        }
        return WeatherBundle(
            place: place,
            timeZone: timeZone,
            main: forecast,
            consensus: ConsensusInfo(spread: nil, sourceCount: 1),
            modelForecasts: [:],
            modelPrecipitation: [:],
            domesticToday: [],
            airQuality: Self.tencentAirQuality(now),
            minutePrecipitation: nil,
            dataSourceName: supplemented ? "腾讯位置（逐日不足部分补齐）" : "腾讯位置",
            caiyunConfigured: true,
            forecastKeypoint: nil,
            fetchedAt: Date()
        )
    }

    private func fetchTencent(place: Place, key: String, type: String,
                              extra: [URLQueryItem] = []) async throws -> TencentResponse {
        var components = URLComponents(string: "https://apis.map.qq.com/ws/weather/v1/")
        components?.queryItems = [
            URLQueryItem(name: "key", value: key),
            // 腾讯经纬度格式：纬度,经度
            URLQueryItem(name: "location",
                         value: "\(place.latitude),\(place.longitude)"),
            URLQueryItem(name: "type", value: type),
            URLQueryItem(name: "output", value: "json")
        ] + extra
        guard let url = components?.url else { throw ForecastServiceError.badURL }
        // 所有腾讯请求过串行限速闸（城市摘要、主页刷新共用），
        // 不并发、间隔至少 550ms，避免触发每秒请求量上限。
        for attempt in 0..<2 {
            await TencentRequestGate.shared.acquire()
            let response: TencentResponse
            do {
                response = try await get(url, as: TencentResponse.self, timeout: 10)
            } catch {
                await TencentRequestGate.shared.release()
                throw error
            }
            await TencentRequestGate.shared.release()
            if response.status == 0 { return response }
            let message = response.message ?? ""
            let rateLimited = message.contains("每秒") || message.contains("上限")
                || message.contains("频率") || message.contains("限流")
            // 限流（多半是小组件同刻也在请求）：等一等再串行重试一次。
            if rateLimited, attempt == 0 {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                continue
            }
            throw ForecastServiceError.tencent(
                rateLimited
                    ? "腾讯请求太频繁（每秒请求量上限），已串行限速，请稍后下拉刷新。"
                    : "腾讯返回异常（\(message.isEmpty ? "status \(response.status ?? -1)" : message)），请检查 Key 是否正确、是否勾了 WebServiceAPI、额度是否用完。")
        }
        throw ForecastServiceError.tencent("腾讯请求太频繁，请稍后下拉刷新。")
    }

    /// 腾讯 → 内部预报结构。没有的字段（体感、阵风、UV、降水概率等）
    /// 留空，界面隐藏；日出/日落由补齐逐日填（见 mergeDaily）。
    private static func buildTencentForecast(now: TencentResponse,
                                             future: TencentResponse,
                                             hours: TencentResponse?,
                                             place: Place,
                                             timeZone: TimeZone) -> ForecastResponse {
        let dailyItems = future.result?.forecast?.first?.infos ?? []

        var current: CurrentWeather?
        if let info = now.result?.realtime?.first?.infos {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = timeZone
            formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
            current = CurrentWeather(
                time: formatter.string(from: Date()),
                temperature: info.temperature?.value,
                humidity: info.humidity?.value,
                apparentTemperature: ApparentTemperature.estimate(
                    temperature: info.temperature?.value,
                    humidityPercent: info.humidity?.value,
                    windKmh: TencentWeather.windSpeedKmh(
                        info.windPowerV2 ?? info.windPower)),
                isDay: SolarDaylight.isDay(date: Date(), latitude: place.latitude,
                                           longitude: place.longitude) ? 1 : 0,
                precipitation: nil,
                weatherCode: TencentWeather.weatherCode(info.weather),
                windSpeed: TencentWeather.windSpeedKmh(
                    info.windPowerV2 ?? info.windPower),
                windDirection: TencentWeather.windDirectionDegrees(
                    info.windDirection),
                windGusts: nil,
                surfacePressure: info.airPressure?.value,
                pressureMSL: info.airPressure?.value,
                cloudCover: nil
            )
        }

        var hourlyWeather: HourlyWeather?
        if let items = hours?.result?.forecastHours?.first?.infos,
           !items.isEmpty {
            // 腾讯 hour 形如 "2026-12-29 13:00"，转成内部 "2026-12-29T13:00"。
            let times = items.map {
                String(($0.hour ?? "").prefix(16)).replacingOccurrences(
                    of: " ", with: "T")
            }
            hourlyWeather = HourlyWeather(
                time: times,
                temperature: items.map { $0.info?.temperature?.value },
                precipitationProbability: items.map { _ in nil },
                precipitation: items.map { _ in nil },
                weatherCode: items.map {
                    TencentWeather.weatherCode($0.info?.weather)
                },
                isDay: times.map { text -> Int? in
                    guard let date = APIDate.parse(text, timeZone: timeZone)
                    else { return nil }
                    return SolarDaylight.isDay(date: date, latitude: place.latitude,
                                               longitude: place.longitude) ? 1 : 0
                },
                uvIndex: items.map { _ in nil },
                dewPoint: items.map { _ in nil },
                visibility: items.map { _ in nil },
                surfacePressure: items.map { _ in nil },
                windSpeed: items.map {
                    TencentWeather.windSpeedKmh($0.info?.windPower)
                },
                windDirection: items.map {
                    TencentWeather.windDirectionDegrees($0.info?.windDirection)
                },
                windGusts: items.map { _ in nil },
                cloudCover: items.map { _ in nil },
                humidity: items.map { _ in nil },
                apparentTemperature: items.map { _ in nil }
            )
        }

        var dailyWeather: DailyWeather?
        if !dailyItems.isEmpty {
            dailyWeather = DailyWeather(
                time: dailyItems.map { $0.date ?? "" },
                weatherCode: dailyItems.map {
                    TencentWeather.weatherCode($0.day?.weather)
                },
                nightWeatherCode: dailyItems.map {
                    TencentWeather.weatherCode($0.night?.weather ?? $0.day?.weather)
                },
                temperatureMax: dailyItems.map { item in
                    [item.day?.temperature?.value,
                     item.night?.temperature?.value].compactMap { $0 }.max()
                },
                temperatureMin: dailyItems.map { item in
                    [item.day?.temperature?.value,
                     item.night?.temperature?.value].compactMap { $0 }.min()
                },
                sunrise: dailyItems.map { _ in nil },
                sunset: dailyItems.map { _ in nil },
                uvIndexMax: dailyItems.map { _ in nil },
                precipitationProbabilityMax: dailyItems.map { _ in nil },
                windSpeedMax: dailyItems.map {
                    TencentWeather.windSpeedKmh($0.day?.windPower)
                },
                windDirectionDominant: dailyItems.map {
                    TencentWeather.windDirectionDegrees($0.day?.windDirection)
                },
                usAQI: dailyItems.map { _ in nil }
            )
        }

        return ForecastResponse(timezone: timeZone.identifier,
                                current: current, hourly: hourlyWeather,
                                daily: dailyWeather)
    }

    /// 逐小时昼夜按逐日日出/日落校正（腾讯不给日出日落，
    /// 补齐逐日里有；校正不了的保持原值）。
    private static func fixHourlyIsDay(_ hourly: HourlyWeather?,
                                       daily: DailyWeather?) -> HourlyWeather? {
        guard var hourly, let daily,
              let sunrises = daily.sunrise, let sunsets = daily.sunset
        else { return hourly }
        var sunByDay: [String: (String, String)] = [:]
        for (index, day) in daily.time.enumerated() {
            if let rise = sunrises[safe: index] ?? nil,
               let set = sunsets[safe: index] ?? nil {
                sunByDay[String(day.prefix(10))] =
                    (String(rise.suffix(5)), String(set.suffix(5)))
            }
        }
        guard !sunByDay.isEmpty else { return hourly }
        hourly.isDay = hourly.time.map { text in
            let day = String(text.prefix(10))
            let clock = String(text.dropFirst(11).prefix(5))
            guard let sun = sunByDay[day] else { return nil }
            return (clock >= sun.0 && clock < sun.1) ? 1 : 0
        }
        return hourly
    }

    /// 腾讯空气质量：aqi 是国标口径，界面标 US AQI，
    /// 按 PM2.5/PM10 浓度换算，不直接套国标数值。
    private static func tencentAirQuality(_ now: TencentResponse) -> AirQualityCurrent? {
        guard let air = now.result?.realtime?.first?.air else { return nil }
        let usAQI = USAQI.fromPM(pm25: air.pm25?.value, pm10: air.pm10?.value)
        guard usAQI != nil || air.pm25?.value != nil else { return nil }
        return AirQualityCurrent(
            time: nil, pm10: air.pm10?.value, pm25: air.pm25?.value,
            carbonMonoxide: air.co?.value,
            nitrogenDioxide: air.no2?.value, sulphurDioxide: air.so2?.value,
            ozone: air.o3?.value,
            usAQI: usAQI,
            europeanAQI: nil)
    }


    // MARK: 高德地图（设置切换到高德时）

    /// 高德 Web 服务天气：先逆地理编码拿 adcode，再实况 + 未来 4 天并发。
    /// 高德没有逐小时和空气质量，对应卡片留空；逐日不足 10 天补齐并注明。
    private func fetchAmapBundle(for place: Place) async throws -> WeatherBundle {
        let timeZone = TimeZone.current
        guard let key = Self.amapKey() else {
            return emptyBundle(place: place, source: .amap)
        }
        let adcode = try await fetchAmapAdcode(place: place, key: key)
        async let liveTask = fetchAmapWeather(adcode: adcode, key: key,
                                              extensions: "base")
        async let forecastTask = fetchAmapWeather(adcode: adcode, key: key,
                                                  extensions: "all")
        let live = try await liveTask
        let forecastResponse = try await forecastTask
        guard live.lives?.first != nil
                || !(forecastResponse.forecasts?.first?.casts ?? []).isEmpty
        else {
            throw ForecastServiceError.amap(
                "高德返回异常，请检查 Key 是否正确、服务平台是否选了「Web服务」、额度是否用完。")
        }

        var forecast = Self.buildAmapForecast(live: live,
                                              forecast: forecastResponse,
                                              place: place, timeZone: timeZone)
        let amapDailyCount = forecast.daily?.time.count ?? 0
        print("[Forecast] amap returned daily=\(amapDailyCount)")
        var supplemented = false
        if amapDailyCount < 10,
           let supplement = try? await fetchDailySupplement(place: place) {
            forecast.daily = Self.mergeDaily(caiyun: forecast.daily,
                                             supplement: supplement)
            supplemented = (forecast.daily?.time.count ?? 0) > amapDailyCount
        }
        return WeatherBundle(
            place: place,
            timeZone: timeZone,
            main: forecast,
            consensus: ConsensusInfo(spread: nil, sourceCount: 1),
            modelForecasts: [:],
            modelPrecipitation: [:],
            domesticToday: [],
            airQuality: nil,
            minutePrecipitation: nil,
            dataSourceName: supplemented ? "高德地图（逐日不足部分补齐）" : "高德地图",
            caiyunConfigured: true,
            forecastKeypoint: nil,
            fetchedAt: Date()
        )
    }

    /// 经纬度 → adcode（高德天气只认城市编码）。
    private func fetchAmapAdcode(place: Place, key: String) async throws -> String {
        var components = URLComponents(
            string: "https://restapi.amap.com/v3/geocode/regeo")
        components?.queryItems = [
            URLQueryItem(name: "key", value: key),
            // 高德经纬度格式：经度,纬度
            URLQueryItem(name: "location",
                         value: "\(place.longitude),\(place.latitude)"),
            URLQueryItem(name: "output", value: "JSON")
        ]
        guard let url = components?.url else { throw ForecastServiceError.badURL }
        let response = try await get(url, as: AmapRegeoResponse.self, timeout: 10)
        guard response.status == "1",
              let adcode = response.regeocode?.addressComponent?.adcode?.value,
              !adcode.isEmpty else {
            throw ForecastServiceError.amap(
                "高德定位城市失败（\(response.info ?? "未知错误")），请检查 Key 是否正确、服务平台是否选了「Web服务」。")
        }
        return adcode
    }

    private func fetchAmapWeather(adcode: String, key: String,
                                  extensions: String) async throws -> AmapWeatherResponse {
        var components = URLComponents(
            string: "https://restapi.amap.com/v3/weather/weatherInfo")
        components?.queryItems = [
            URLQueryItem(name: "key", value: key),
            URLQueryItem(name: "city", value: adcode),
            URLQueryItem(name: "extensions", value: extensions),
            URLQueryItem(name: "output", value: "JSON")
        ]
        guard let url = components?.url else { throw ForecastServiceError.badURL }
        let response = try await get(url, as: AmapWeatherResponse.self, timeout: 10)
        guard response.status == "1" else {
            throw ForecastServiceError.amap(
                "高德返回异常（\(response.info ?? "未知错误")），请检查 Key 是否正确、服务平台是否选了「Web服务」、额度是否用完。")
        }
        return response
    }

    /// 高德 → 内部预报结构。没有逐小时/空气质量/体感/气压，留空隐藏；
    /// 日出/日落由补齐逐日填（见 mergeDaily）。
    private static func buildAmapForecast(live: AmapWeatherResponse,
                                          forecast: AmapWeatherResponse,
                                          place: Place,
                                          timeZone: TimeZone) -> ForecastResponse {
        let casts = forecast.forecasts?.first?.casts ?? []

        var current: CurrentWeather?
        if let item = live.lives?.first {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = timeZone
            formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
            current = CurrentWeather(
                time: formatter.string(from: Date()),
                temperature: item.temperatureFloat?.value
                    ?? item.temperature?.value,
                humidity: item.humidityFloat?.value ?? item.humidity?.value,
                apparentTemperature: ApparentTemperature.estimate(
                    temperature: item.temperatureFloat?.value
                        ?? item.temperature?.value,
                    humidityPercent: item.humidityFloat?.value
                        ?? item.humidity?.value,
                    windKmh: TencentWeather.windSpeedKmh(item.windpower)),
                isDay: SolarDaylight.isDay(date: Date(), latitude: place.latitude,
                                           longitude: place.longitude) ? 1 : 0,
                precipitation: nil,
                weatherCode: TencentWeather.weatherCode(item.weather),
                windSpeed: TencentWeather.windSpeedKmh(item.windpower),
                windDirection: TencentWeather.windDirectionDegrees(
                    item.winddirection),
                windGusts: nil,
                surfacePressure: nil,
                pressureMSL: nil,
                cloudCover: nil
            )
        }

        var dailyWeather: DailyWeather?
        if !casts.isEmpty {
            dailyWeather = DailyWeather(
                time: casts.map { $0.date ?? "" },
                weatherCode: casts.map {
                    TencentWeather.weatherCode($0.dayweather)
                },
                nightWeatherCode: casts.map {
                    TencentWeather.weatherCode($0.nightweather ?? $0.dayweather)
                },
                temperatureMax: casts.map { cast in
                    [cast.daytempFloat?.value ?? cast.daytemp?.value,
                     cast.nighttempFloat?.value ?? cast.nighttemp?.value]
                        .compactMap { $0 }.max()
                },
                temperatureMin: casts.map { cast in
                    [cast.daytempFloat?.value ?? cast.daytemp?.value,
                     cast.nighttempFloat?.value ?? cast.nighttemp?.value]
                        .compactMap { $0 }.min()
                },
                sunrise: casts.map { _ in nil },
                sunset: casts.map { _ in nil },
                uvIndexMax: casts.map { _ in nil },
                precipitationProbabilityMax: casts.map { _ in nil },
                windSpeedMax: casts.map {
                    TencentWeather.windSpeedKmh($0.daypower)
                },
                windDirectionDominant: casts.map {
                    TencentWeather.windDirectionDegrees($0.daywind)
                },
                usAQI: casts.map { _ in nil }
            )
        }

        return ForecastResponse(timezone: timeZone.identifier,
                                current: current, hourly: nil,
                                daily: dailyWeather)
    }


    // MARK: 城市列表摘要（按选中数据源，逐城市并发）

    func fetchSummaries(for places: [Place]) async -> [String: CitySummary] {
        if Self.selectedSource == .tencent {
            return await fetchTencentSummaries(for: places)
        }
        if Self.selectedSource == .amap {
            return await fetchAmapSummaries(for: places)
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
                        isDay: CaiyunSkycon.isDay(rt?.skycon, date: Date(),
                                                latitude: place.latitude,
                                                longitude: place.longitude),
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

    /// 腾讯城市摘要：逐城市串行限速（实况 + 今日逐日），
    /// 不并发打腾讯（每秒请求量上限，da 2026-12-29 实测）。
    private func fetchTencentSummaries(for places: [Place]) async -> [String: CitySummary] {
        guard !places.isEmpty, let key = Self.tencentKey() else { return [:] }
        var summaries: [String: CitySummary] = [:]
        for place in places {
            let now = try? await fetchTencent(
                place: place, key: key, type: "now")
            let future = try? await fetchTencent(
                place: place, key: key, type: "future")
            guard now != nil || future != nil else { continue }
            let info = now?.result?.realtime?.first?.infos
            let today = future?.result?.forecast?.first?.infos?.first
            summaries[place.favoriteKey] = CitySummary(
                temperature: info?.temperature?.value,
                weatherCode: TencentWeather.weatherCode(info?.weather),
                isDay: SolarDaylight.isDay(date: Date(), latitude: place.latitude,
                                           longitude: place.longitude),
                high: [today?.day?.temperature?.value,
                       today?.night?.temperature?.value]
                    .compactMap { $0 }.max(),
                low: [today?.day?.temperature?.value,
                      today?.night?.temperature?.value]
                    .compactMap { $0 }.min(),
                fetchedAt: Date())
        }
        return summaries
    }

    /// 高德城市摘要：逐城市逆地理编码 + 实况 + 今日逐日。
    private func fetchAmapSummaries(for places: [Place]) async -> [String: CitySummary] {
        guard !places.isEmpty, let key = Self.amapKey() else { return [:] }
        return await withTaskGroup(of: (String, CitySummary?).self) { group in
            for place in places {
                group.addTask {
                    guard let adcode = try? await fetchAmapAdcode(
                        place: place, key: key) else {
                        return (place.favoriteKey, nil)
                    }
                    async let liveTask = try? fetchAmapWeather(
                        adcode: adcode, key: key, extensions: "base")
                    async let forecastTask = try? fetchAmapWeather(
                        adcode: adcode, key: key, extensions: "all")
                    let live = await liveTask
                    let forecast = await forecastTask
                    guard live != nil || forecast != nil else {
                        return (place.favoriteKey, nil)
                    }
                    let item = live?.lives?.first
                    let today = forecast?.forecasts?.first?.casts?.first
                    return (place.favoriteKey, CitySummary(
                        temperature: item?.temperatureFloat?.value
                            ?? item?.temperature?.value,
                        weatherCode: TencentWeather.weatherCode(item?.weather),
                        isDay: SolarDaylight.isDay(date: Date(),
                                                   latitude: place.latitude,
                                                   longitude: place.longitude),
                        high: [today?.daytempFloat?.value
                                   ?? today?.daytemp?.value,
                               today?.nighttempFloat?.value
                                   ?? today?.nighttemp?.value]
                            .compactMap { $0 }.max(),
                        low: [today?.daytempFloat?.value
                                  ?? today?.daytemp?.value,
                              today?.nighttempFloat?.value
                                  ?? today?.nighttemp?.value]
                            .compactMap { $0 }.min(),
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
        request.cachePolicy = .reloadIgnoringLocalCacheData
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
    /// 数据源选择（WeatherDataSource.rawValue）：彩云 / 腾讯 / 高德。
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
        // 数值容错：元素可能是数字也可能是字符串，统一 FlexDouble。
        var probability: [FlexDouble?]?
        var precipitation2h: [FlexDouble?]?
        var precipitation: [FlexDouble?]?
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
    struct Skycon: Decodable {
        var date: String?
        var value: String?
        var dayValue: String?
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


// MARK: - 腾讯位置响应结构（数值容错 FlexDouble）

/// 数值字段可能是字符串也可能是数字，统一解析成 Double。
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

/// 腾讯位置天气响应：type=now 返回 realtime，future 返回 forecast，
/// hours 返回 forecast_hours；status 0 为正常。
struct TencentResponse: Decodable {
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
            var temperature: FlexDouble?
            var windDirection: String?
            var windPower: String?
            var windPowerV2: String?
            var humidity: FlexDouble?
            var airPressure: FlexDouble?
            enum CodingKeys: String, CodingKey {
                case weather, temperature, humidity
                case windDirection = "wind_direction"
                case windPower = "wind_power"
                case windPowerV2 = "wind_power_v2"
                case airPressure = "air_pressure"
            }
        }
        struct Air: Decodable {
            var aqi: FlexDouble?
            var pm10: FlexDouble?
            var pm25: FlexDouble?
            var no2: FlexDouble?
            var o3: FlexDouble?
            var so2: FlexDouble?
            var co: FlexDouble?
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
                var temperature: FlexDouble?
                var windDirection: String?
                var windPower: String?
                var humidity: FlexDouble?
                enum CodingKeys: String, CodingKey {
                    case weather, temperature, humidity
                    case windDirection = "wind_direction"
                    case windPower = "wind_power"
                }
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
                var temperature: FlexDouble?
                var windDirection: String?
                var windPower: String?
                enum CodingKeys: String, CodingKey {
                    case weather, temperature
                    case windDirection = "wind_direction"
                    case windPower = "wind_power"
                }
            }
        }
    }
}

// MARK: - 高德响应结构

/// 高德逆地理编码响应（只取 adcode；adcode 偶尔是空数组，容错解析）。
struct AmapRegeoResponse: Decodable {
    var status: String?
    var info: String?
    var regeocode: Regeocode?
    struct Regeocode: Decodable {
        var addressComponent: AddressComponent?
    }
    struct AddressComponent: Decodable {
        var adcode: FlexString?
    }
}

/// 字符串字段容错：字符串原样，数字转字符串，数组/其他为 nil。
struct FlexString: Decodable {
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

/// 高德天气响应：extensions=base 返回 lives，all 返回 forecasts。
struct AmapWeatherResponse: Decodable {
    var status: String?
    var info: String?
    var lives: [Live]?
    var forecasts: [Forecast]?
    struct Live: Decodable {
        var weather: String?
        var temperature: FlexDouble?
        var temperatureFloat: FlexDouble?
        var winddirection: String?
        var windpower: String?
        var humidity: FlexDouble?
        var humidityFloat: FlexDouble?
        enum CodingKeys: String, CodingKey {
            case weather, temperature, winddirection, windpower, humidity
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
            var daytemp: FlexDouble?
            var nighttemp: FlexDouble?
            var daytempFloat: FlexDouble?
            var nighttempFloat: FlexDouble?
            var daywind: String?
            var nightwind: String?
            var daypower: String?
            var nightpower: String?
            enum CodingKeys: String, CodingKey {
                case date, dayweather, nightweather, daytemp, nighttemp
                case daywind, nightwind, daypower, nightpower
                case daytempFloat = "daytemp_float"
                case nighttempFloat = "nighttemp_float"
            }
        }
    }
}
