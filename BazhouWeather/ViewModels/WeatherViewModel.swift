import Foundation
import SwiftUI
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
    /// 上次成功拉取的天气快照，启动页立即呈现；无缓存时为 nil。
    @Published private(set) var cachedSnapshot: CachedWeatherSnapshot?

    private let service = ForecastService()
    let locationManager = LocationManager()

    private static let placeKey = "weather.selectedPlace"
    private static let favoritesKey = "weather.favorites"
    private static let launchedKey = "weather.hasLaunched"
    private static let snapshotKey = "weather.cachedSnapshot"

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
        // 启动页缓存：优先本机 UserDefaults，App Group 共享区兜底。
        let snapshotData = UserDefaults.standard.data(forKey: Self.snapshotKey)
            ?? UserDefaults(suiteName: SharedPlaceStore.appGroupID)?
                .data(forKey: Self.snapshotKey)
        if let snapshotData {
            cachedSnapshot = try? JSONDecoder().decode(CachedWeatherSnapshot.self,
                                                       from: snapshotData)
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
            saveSnapshot(bundle)
        } catch {
            if case .loaded = state {
                notice = "刷新失败：\(error.localizedDescription)"
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }

    /// 每次成功拉取后更新启动页缓存（本机 + App Group 共享区）。
    private func saveSnapshot(_ bundle: WeatherBundle) {
        let snapshot = CachedWeatherSnapshot(bundle: bundle)
        cachedSnapshot = snapshot
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        UserDefaults.standard.set(data, forKey: Self.snapshotKey)
        UserDefaults(suiteName: SharedPlaceStore.appGroupID)?
            .set(data, forKey: Self.snapshotKey)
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

    /// 城市搜索：原生 MapKit/CLGeocoder 优先（中文地名准），
    /// 无结果时回退 Open-Meteo geocoding（拼音、国外地名）。
    func search(keyword: String) async throws -> [Place] {
        let native = await PlaceSearchService.search(keyword: keyword)
        if !native.isEmpty { return native }
        return try await service.searchPlaces(keyword: keyword)
    }

    private func persistPlace() {
        if let data = try? JSONEncoder().encode(place) {
            UserDefaults.standard.set(data, forKey: Self.placeKey)
        }
        // 同步到 App Group 共享区并刷新小组件，让小组件跟随当前城市。
        SharedPlaceStore.save(place)
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: 最终预报数据组装（内部共识合成，界面不列数据源）

    /// 未来 24 小时逐小时温度：只画最终采用的一条智能预报曲线。
    func hourlyPoints(for bundle: WeatherBundle) -> [HourlyPoint] {
        guard let hourly = bundle.main.hourly,
              let currentTime = bundle.main.current?.time else { return [] }
        let startIndex = hourly.time.firstIndex { $0 >= String(currentTime.prefix(13)) } ?? 0
        return (0..<24).compactMap { offset -> HourlyPoint? in
            let index = startIndex + offset
            guard let timeKey = hourly.time[safe: index],
                  let date = APIDate.parse(timeKey, timeZone: bundle.timeZone),
                  let temp = hourly.temperature?[safe: index] ?? nil
            else { return nil }
            return HourlyPoint(series: "智能预报", color: AppTheme.accent,
                               date: date, temperature: temp,
                               weatherCode: hourly.weatherCode?[safe: index] ?? nil,
                               isDay: (hourly.isDay?[safe: index] ?? 1) == 1,
                               precipitationProbability:
                                   hourly.precipitationProbability?[safe: index] ?? nil)
        }
    }

    /// 未来 24 小时降水概率（智能预报合成结果），用于柱状图。
    func hourlyPrecipitation(for bundle: WeatherBundle) -> [(date: Date, probability: Double)] {
        guard let hourly = bundle.main.hourly,
              let currentTime = bundle.main.current?.time else { return [] }
        let startIndex = hourly.time.firstIndex { $0 >= String(currentTime.prefix(13)) } ?? 0
        return (0..<24).compactMap { offset -> (date: Date, probability: Double)? in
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
        let hours: [RainOutlook.Hour] = (0..<12).compactMap { offset -> RainOutlook.Hour? in
            let index = startIndex + offset
            guard let timeKey = hourly.time[safe: index],
                  let date = APIDate.parse(timeKey, timeZone: bundle.timeZone)
            else { return nil }
            return RainOutlook.Hour(
                date: date,
                probability: (hourly.precipitationProbability?[safe: index] ?? nil) ?? 0,
                amount: (hourly.precipitation?[safe: index] ?? nil) ?? 0,
                weatherCode: hourly.weatherCode?[safe: index] ?? nil
            )
        }
        guard !hours.isEmpty else { return nil }
        // 文案区分降雨/降雪：明显降水以雪代码为主时说「开始降雪」。
        let wet = hours.filter { $0.probability >= 30 || $0.amount > 0 }
        let snowCount = wet.filter {
            WeatherSceneResolver.snowCodes.contains($0.weatherCode ?? -1)
        }.count
        let kind = !wet.isEmpty && snowCount * 2 >= wet.count ? "降雪" : "降雨"
        let summary: String
        if let first = wet.first {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.timeZone = bundle.timeZone
            formatter.dateFormat = "HH时"
            let maxProbability = hours.map(\.probability).max() ?? 0
            summary = "预计 \(formatter.string(from: first.date))前后开始\(kind)，最高概率 \(Format.percent(maxProbability))。"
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
