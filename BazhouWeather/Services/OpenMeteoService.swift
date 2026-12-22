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

    init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: 完整抓取

    /// 并发抓取：基准预报 + 三个模型 + 各模型降水概率 + 国内数据源。
    /// 单个模型或国内数据源失败不会拖垮整体，只在对比表里标注。
    func fetchBundle(for place: Place) async throws -> WeatherBundle {
        async let mainTask = fetchForecast(place: place, model: nil, kind: .main)

        var modelForecasts: [WeatherModel: ForecastResponse] = [:]
        var modelPrecipitation: [WeatherModel: ForecastResponse] = [:]

        await withTaskGroup(of: (WeatherModel, ForecastResponse?, ForecastResponse?).self) { group in
            for model in WeatherModel.allCases {
                group.addTask {
                    let forecast = try? await fetchForecast(place: place, model: model, kind: .modelTemperature)
                    // 降水概率单独请求：个别模型不支持该变量时不影响温度数据。
                    let precip = try? await fetchForecast(place: place, model: model, kind: .modelPrecipitation)
                    return (model, forecast, precip)
                }
            }
            for await (model, forecast, precip) in group {
                if let forecast { modelForecasts[model] = forecast }
                if let precip { modelPrecipitation[model] = precip }
            }
        }

        async let domesticTask = fetchDomesticToday(place: place)
        async let appleTask = AppleWeatherService().fetchToday(place: place)
        // 空气质量失败只让卡片显示暂无数据，不影响天气主体。
        async let airQualityTask = fetchAirQuality(place: place)

        let main = try await mainTask
        let domestic = await domesticTask
        let apple = await appleTask
        let airQuality = await airQualityTask
        let timeZone = main.timezone.flatMap { TimeZone(identifier: $0) } ?? .current

        return WeatherBundle(
            place: place,
            timeZone: timeZone,
            main: main,
            modelForecasts: modelForecasts,
            modelPrecipitation: modelPrecipitation,
            domesticToday: domestic,
            appleToday: apple.entry,
            minuteRain: apple.minuteRain,
            appleAttributionURL: apple.attributionURL,
            airQuality: airQuality,
            fetchedAt: Date()
        )
    }

    // MARK: Open-Meteo

    private enum ForecastKind {
        case main               // 当前 + 逐小时 + 7 天（best_match）
        case modelTemperature   // 单模型逐小时温度 + 每日最高/最低
        case modelPrecipitation // 单模型降水概率（可选，失败可忽略）
    }

    private func fetchForecast(place: Place, model: WeatherModel?, kind: ForecastKind) async throws -> ForecastResponse {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        var query: [URLQueryItem] = [
            URLQueryItem(name: "latitude", value: String(place.latitude)),
            URLQueryItem(name: "longitude", value: String(place.longitude)),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "7")
        ]
        switch kind {
        case .main:
            query.append(URLQueryItem(name: "current",
                value: "temperature_2m,relative_humidity_2m,apparent_temperature,is_day,precipitation,weather_code,wind_speed_10m,wind_direction_10m,wind_gusts_10m,surface_pressure,pressure_msl"))
            query.append(URLQueryItem(name: "hourly",
                value: "temperature_2m,precipitation_probability,weather_code,is_day,uv_index,dew_point_2m,visibility,surface_pressure,wind_speed_10m,wind_direction_10m,wind_gusts_10m"))
            query.append(URLQueryItem(name: "daily",
                value: "weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,uv_index_max,precipitation_probability_max,wind_speed_10m_max,wind_direction_10m_dominant"))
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
        return try await get(url, as: ForecastResponse.self)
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
        return (try? await get(url, as: AirQualityResponse.self))?.current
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
        let response = try await get(url, as: GeocodingResponse.self)
        return (response.results ?? []).map(\.place)
    }

    // MARK: 国内数据源（用户自填 Key，未填显示「未配置」）

    private func fetchDomesticToday(place: Place) async -> [ComparisonEntry] {
        async let qweather = fetchQWeatherToday(place: place)
        async let caiyun = fetchCaiyunToday(place: place)
        return await [qweather, caiyun]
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
            var lookup = URLComponents(string: "https://\(apiHost)/v7/city/lookup")
            lookup?.queryItems = [
                URLQueryItem(name: "location", value: "\(place.longitude),\(place.latitude)"),
                URLQueryItem(name: "key", value: key)
            ]
            guard let lookupURL = lookup?.url else { throw ForecastServiceError.badURL }
            let lookupResponse = try await get(lookupURL, as: QWeatherLookupResponse.self)
            guard lookupResponse.code == "200",
                  let locationID = lookupResponse.location?.first?.id else {
                entry.status = .failed("城市查询失败（code \(lookupResponse.code ?? "?")），请检查 Key / API Host")
                return entry
            }

            var forecast = URLComponents(string: "https://\(apiHost)/v7/weather/3d")
            forecast?.queryItems = [
                URLQueryItem(name: "location", value: locationID),
                URLQueryItem(name: "key", value: key)
            ]
            guard let forecastURL = forecast?.url else { throw ForecastServiceError.badURL }
            let response = try await get(forecastURL, as: QWeatherDailyResponse.self)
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
    private func fetchCaiyunToday(place: Place) async -> ComparisonEntry {
        var entry = ComparisonEntry(
            id: "caiyun", name: "彩云天气", origin: "国内商业气象",
            color: .pink, high: nil, low: nil,
            precipitationProbability: nil, conditionText: nil,
            status: .notConfigured
        )
        guard let key = KeychainStore.read(.caiyun) else { return entry }

        do {
            let urlString = "https://api.caiyunapp.com/v2.6/\(key)/\(place.longitude),\(place.latitude)/weather"
            var components = URLComponents(string: urlString)
            components?.queryItems = [
                URLQueryItem(name: "alert", value: "false"),
                URLQueryItem(name: "dailysteps", value: "3"),
                URLQueryItem(name: "hourlysteps", value: "24")
            ]
            guard let url = components?.url else { throw ForecastServiceError.badURL }
            let response = try await get(url, as: CaiyunResponse.self)
            guard response.status == "ok",
                  let temperature = response.result?.daily?.temperature?.first else {
                entry.status = .failed("彩云返回异常（status \(response.status ?? "?")），请检查 Key")
                return entry
            }
            entry.high = temperature.max
            entry.low = temperature.min
            entry.conditionText = CaiyunSkycon.text(
                response.result?.daily?.skycon?.first?.value
            )
            entry.precipitationProbability =
                response.result?.daily?.precipitation?.first?.probability.map { $0 * 100 }
            entry.status = .available
            return entry
        } catch {
            entry.status = .failed(error.localizedDescription)
            return entry
        }
    }

    // MARK: 通用 GET

    private func get<T: Decodable>(_ url: URL, as type: T.Type) async throws -> T {
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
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

private struct CaiyunResponse: Decodable {
    var status: String?
    var result: ResultBody?
    struct ResultBody: Decodable { var daily: Daily? }
    struct Daily: Decodable {
        var temperature: [Temperature]?
        var skycon: [Skycon]?
        var precipitation: [Precipitation]?
    }
    struct Temperature: Decodable { var max: Double?; var min: Double? }
    struct Skycon: Decodable { var value: String? }
    struct Precipitation: Decodable { var probability: Double? }
}
