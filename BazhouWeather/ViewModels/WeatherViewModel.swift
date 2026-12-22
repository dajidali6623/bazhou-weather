import Foundation
import WidgetKit

@MainActor
final class WeatherViewModel: ObservableObject {
    enum LoadState {
        case loading
        case loaded(WeatherBundle)
        case failed(String)
    }

    @Published private(set) var state: LoadState = .loading
    @Published private(set) var place: Place
    @Published private(set) var favorites: [Place] = []
    @Published private(set) var isRefreshing = false
    /// 定位失败等一次性提示，界面以横幅显示，可关闭。
    @Published var notice: String?

    private let service = ForecastService()
    let locationManager = LocationManager()

    private static let placeKey = "weather.selectedPlace"
    private static let favoritesKey = "weather.favorites"
    private static let launchedKey = "weather.hasLaunched"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.placeKey),
           let saved = try? JSONDecoder().decode(Place.self, from: data) {
            place = saved
        } else {
            place = .bazhou
        }
        if let data = UserDefaults.standard.data(forKey: Self.favoritesKey),
           let saved = try? JSONDecoder().decode([Place].self, from: data) {
            favorites = saved
        }
    }

    // MARK: 启动与刷新

    /// 首次启动尝试定位；之后用上次选的地点。定位失败回退默认巴州区并提示。
    func start() async {
        let firstLaunch = !UserDefaults.standard.bool(forKey: Self.launchedKey)
        UserDefaults.standard.set(true, forKey: Self.launchedKey)
        if firstLaunch {
            await locate(fallbackNotice: true)
        } else {
            await refresh()
        }
    }

    func refresh() async {
        if case .loaded = state { isRefreshing = true } else { state = .loading }
        defer { isRefreshing = false }
        do {
            let bundle = try await service.fetchBundle(for: place)
            state = .loaded(bundle)
        } catch {
            if case .loaded = state {
                notice = "刷新失败：\(error.localizedDescription)"
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }

    func select(_ newPlace: Place) async {
        place = newPlace
        persistPlace()
        await refresh()
    }

    /// 点定位按钮：成功切到当前位置，失败保持/回退默认地点并提示。
    func locate(fallbackNotice: Bool = true) async {
        do {
            let located = try await locationManager.currentPlace()
            await select(located)
        } catch {
            if fallbackNotice {
                notice = error.localizedDescription
            }
            // 之前没选过地点时回退默认巴州区；已在看别的城市则保持不变。
            if place.isCurrentLocation {
                place = .bazhou
                persistPlace()
            }
            await refresh()
        }
    }

    // MARK: 收藏城市

    func isFavorite(_ candidate: Place) -> Bool {
        favorites.contains { $0.favoriteKey == candidate.favoriteKey }
    }

    func toggleFavorite(_ candidate: Place) {
        if isFavorite(candidate) {
            favorites.removeAll { $0.favoriteKey == candidate.favoriteKey }
        } else {
            var saved = candidate
            saved.isCurrentLocation = false // 收藏的是这个地点本身，不带定位标记
            favorites.append(saved)
        }
        if let data = try? JSONEncoder().encode(favorites) {
            UserDefaults.standard.set(data, forKey: Self.favoritesKey)
        }
    }

    func removeFavorites(at offsets: IndexSet) {
        favorites.remove(atOffsets: offsets)
        if let data = try? JSONEncoder().encode(favorites) {
            UserDefaults.standard.set(data, forKey: Self.favoritesKey)
        }
    }

    func search(keyword: String) async throws -> [Place] {
        try await service.searchPlaces(keyword: keyword)
    }

    private func persistPlace() {
        if let data = try? JSONEncoder().encode(place) {
            UserDefaults.standard.set(data, forKey: Self.placeKey)
        }
        // 同步到 App Group 共享区并刷新小组件，让小组件跟随当前城市。
        SharedPlaceStore.save(place)
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: 对比数据组装

    /// 未来 7 天多方对比；今天这一行额外并入国内数据源（和风 / 彩云）。
    func dayComparisons(for bundle: WeatherBundle) -> [DayComparison] {
        guard let daily = bundle.main.daily else { return [] }
        return daily.time.enumerated().compactMap { index, dateKey in
            guard let date = APIDate.parse(dateKey, timeZone: bundle.timeZone) else { return nil }
            var entries: [ComparisonEntry] = WeatherModel.allCases.map { model in
                let forecast = bundle.modelForecasts[model]?.daily
                let precip = bundle.modelPrecipitation[model]?.daily
                let high = forecast?.temperatureMax?[safe: index] ?? nil
                let low = forecast?.temperatureMin?[safe: index] ?? nil
                let probability = precip?.precipitationProbabilityMax?[safe: index] ?? nil
                return ComparisonEntry(
                    id: model.rawValue,
                    name: model.displayName,
                    origin: model.origin,
                    color: model.color,
                    high: high,
                    low: low,
                    precipitationProbability: probability,
                    conditionText: nil,
                    status: (high == nil || low == nil) ? .failed("该模型暂无数据") : .available
                )
            }
            if index == 0 {
                entries.append(contentsOf: bundle.domesticToday)
            }
            return DayComparison(dateKey: dateKey, date: date, entries: entries)
        }
    }

    /// 未来 24 小时逐小时点：三模型叠加，或只看基准预报。
    func hourlyPoints(for bundle: WeatherBundle, showAllModels: Bool) -> [HourlyPoint] {
        guard let hourly = bundle.main.hourly,
              let currentTime = bundle.main.current?.time else { return [] }
        // 从当前小时开始取 24 个时间点
        let startIndex = hourly.time.firstIndex { $0 >= String(currentTime.prefix(13)) } ?? 0
        let slice = Array(hourly.time[startIndex...].prefix(24))

        if !showAllModels {
            return slice.enumerated().compactMap { offset, timeKey in
                guard let date = APIDate.parse(timeKey, timeZone: bundle.timeZone),
                      let temp = hourly.temperature?[safe: startIndex + offset] ?? nil
                else { return nil }
                return HourlyPoint(series: "综合基准", color: .blue, date: date, temperature: temp)
            }
        }

        var points: [HourlyPoint] = []
        for model in WeatherModel.allCases {
            guard let modelHourly = bundle.modelForecasts[model]?.hourly else { continue }
            let byTime = Dictionary(
                zip(modelHourly.time, modelHourly.temperature ?? []),
                uniquingKeysWith: { first, _ in first }
            )
            for timeKey in slice {
                guard let date = APIDate.parse(timeKey, timeZone: bundle.timeZone),
                      let temp = byTime[timeKey] ?? nil else { continue }
                points.append(HourlyPoint(
                    series: model.displayName, color: model.color,
                    date: date, temperature: temp
                ))
            }
        }
        return points
    }

    /// 未来 24 小时降水概率（基准预报），用于柱状图。
    func hourlyPrecipitation(for bundle: WeatherBundle) -> [(date: Date, probability: Double)] {
        guard let hourly = bundle.main.hourly,
              let currentTime = bundle.main.current?.time else { return [] }
        let startIndex = hourly.time.firstIndex { $0 >= String(currentTime.prefix(13)) } ?? 0
        return (0..<24).compactMap { offset in
            let index = startIndex + offset
            guard let timeKey = hourly.time[safe: index],
                  let date = APIDate.parse(timeKey, timeZone: bundle.timeZone),
                  let probability = hourly.precipitationProbability?[safe: index] ?? nil
            else { return nil }
            return (date, probability)
        }
    }


    /// 未来 12 小时降雨提示（Open-Meteo 逐小时降水）；无明显降雨时界面隐藏卡片。
    func rainOutlook(for bundle: WeatherBundle) -> RainOutlook? {
        guard let hourly = bundle.main.hourly,
              let currentTime = bundle.main.current?.time else { return nil }
        let startIndex = hourly.time.firstIndex { $0 >= String(currentTime.prefix(13)) } ?? 0
        let hours: [RainOutlook.Hour] = (0..<12).compactMap { offset in
            let index = startIndex + offset
            guard let timeKey = hourly.time[safe: index],
                  let date = APIDate.parse(timeKey, timeZone: bundle.timeZone)
            else { return nil }
            return RainOutlook.Hour(
                date: date,
                probability: hourly.precipitationProbability?[safe: index] ?? 0,
                amount: hourly.precipitation?[safe: index] ?? 0
            )
        }
        guard !hours.isEmpty else { return nil }
        let summary: String
        if let first = hours.first(where: { $0.probability >= 30 || $0.amount > 0 }) {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.timeZone = bundle.timeZone
            formatter.dateFormat = "HH时"
            let maxProbability = hours.map(\.probability).max() ?? 0
            summary = "预计 \(formatter.string(from: first.date))前后开始降雨，最高概率 \(Format.percent(maxProbability))。"
        } else {
            summary = "未来 12 小时预计无明显降雨。"
        }
        return RainOutlook(hours: hours, summary: summary)
    }

    /// 当前小时的逐小时字段（UV、露点、能见度等 current 接口没有的量）。
    func currentHourlyValue(_ values: [Double?]?, for bundle: WeatherBundle) -> Double? {
        guard let hourly = bundle.main.hourly,
              let currentTime = bundle.main.current?.time else { return nil }
        let hourKey = String(currentTime.prefix(13))
        guard let index = hourly.time.firstIndex(where: { $0.hasPrefix(hourKey) }) else { return nil }
        return values?[safe: index] ?? nil
    }

    func currentUV(for bundle: WeatherBundle) -> Double? {
        currentHourlyValue(bundle.main.hourly?.uvIndex, for: bundle)
    }
}
