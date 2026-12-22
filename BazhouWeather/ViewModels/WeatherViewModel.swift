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
    /// 防重复刷新：同一地点已有请求在飞时，后续刷新直接忽略；
    /// 切到新地点则放行，并用代次号丢弃旧地点的迟到结果。
    private var refreshGeneration = 0
    private var inFlightPlaceKey: String?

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

    /// 请求被取消不是失败：下拉刷新被打断、切城市、视图消失都会取消请求，
    /// 这类情况静默处理，绝不弹「刷新失败：已取消」。
    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let urlError = error as? URLError, urlError.code == .cancelled { return true }
        return Task.isCancelled
    }

    func refresh() async {
        let targetPlace = place
        // 同一地点重复触发（连点、下拉+按钮并发）直接忽略，避免互相取消。
        if inFlightPlaceKey == targetPlace.favoriteKey { return }
        refreshGeneration += 1
        let generation = refreshGeneration
        inFlightPlaceKey = targetPlace.favoriteKey
        if case .loaded = state { isRefreshing = true } else { state = .loading }
        defer {
            if generation == refreshGeneration {
                inFlightPlaceKey = nil
                isRefreshing = false
            }
        }
        do {
            let bundle = try await service.fetchBundle(for: targetPlace)
            // 期间已切到新地点：旧结果丢弃，不覆盖新地点的界面。
            guard generation == refreshGeneration else { return }
            state = .loaded(bundle)
            saveSnapshot(bundle)
        } catch {
            guard generation == refreshGeneration else { return }
            if Self.isCancellation(error) { return }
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
            if Self.isCancellation(error) { return }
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

    /// 派生数据缓存：hourlyPoints 等被多个视图的 body 反复调用
    /// （背景场景、总结句、图表、卡片过滤），每次都重解析 24 个日期。
    /// 按 bundle 的抓取时刻+地点缓存，刷新后自动失效。
    private var derivedKey: String?
    private var cachedHourlyPoints: [HourlyPoint] = []
    private var cachedHourlyPrecipitation: [(date: Date, probability: Double, amount: Double)] = []
    private var cachedRainOutlook: RainOutlook?
    private var rainOutlookComputed = false

    private func derivedCacheValid(for bundle: WeatherBundle) -> Bool {
        let key = "\(bundle.fetchedAt.timeIntervalSinceReferenceDate)|\(bundle.place.favoriteKey)"
        if derivedKey == key { return true }
        derivedKey = key
        cachedHourlyPoints = computeHourlyPoints(for: bundle)
        cachedHourlyPrecipitation = computeHourlyPrecipitation(for: bundle)
        cachedRainOutlook = computeRainOutlook(for: bundle)
        rainOutlookComputed = true
        return true
    }

    /// 未来 24 小时逐小时温度：只画最终采用的一条智能预报曲线。
    func hourlyPoints(for bundle: WeatherBundle) -> [HourlyPoint] {
        _ = derivedCacheValid(for: bundle)
        return cachedHourlyPoints
    }

    private func computeHourlyPoints(for bundle: WeatherBundle) -> [HourlyPoint] {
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

    /// 未来 24 小时降水（概率 % + 降水量 mm，智能预报合成结果），柱状图用降水量。
    func hourlyPrecipitation(for bundle: WeatherBundle) -> [(date: Date, probability: Double, amount: Double)] {
        _ = derivedCacheValid(for: bundle)
        return cachedHourlyPrecipitation
    }

    private func computeHourlyPrecipitation(for bundle: WeatherBundle) -> [(date: Date, probability: Double, amount: Double)] {
        guard let hourly = bundle.main.hourly,
              let currentTime = bundle.main.current?.time else { return [] }
        let startIndex = hourly.time.firstIndex { $0 >= String(currentTime.prefix(13)) } ?? 0
        return (0..<24).compactMap { offset -> (date: Date, probability: Double, amount: Double)? in
            let index = startIndex + offset
            guard let timeKey = hourly.time[safe: index],
                  let date = APIDate.parse(timeKey, timeZone: bundle.timeZone)
            else { return nil }
            return (date,
                    (hourly.precipitationProbability?[safe: index] ?? nil) ?? 0,
                    (hourly.precipitation?[safe: index] ?? nil) ?? 0)
        }
    }


    /// 未来 24 小时降雨/降雪预报（Open-Meteo 逐小时降水）；无明显降雨时界面隐藏卡片。
    func rainOutlook(for bundle: WeatherBundle) -> RainOutlook? {
        _ = derivedCacheValid(for: bundle)
        return rainOutlookComputed ? cachedRainOutlook : nil
    }

    private func computeRainOutlook(for bundle: WeatherBundle) -> RainOutlook? {
        guard let hourly = bundle.main.hourly,
              let currentTime = bundle.main.current?.time else { return nil }
        let startIndex = hourly.time.firstIndex { $0 >= String(currentTime.prefix(13)) } ?? 0
        let hours: [RainOutlook.Hour] = (0..<24).compactMap { offset -> RainOutlook.Hour? in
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
        // 降水代码也算有降水：毛毛雨量可能不足 0.1mm，不能当没下。
        let wet = hours.filter {
            $0.probability >= 30 || $0.amount > 0
                || WeatherSceneResolver.isPrecipitation($0.weatherCode)
        }
        let currentCode = bundle.main.current?.weatherCode
        let currentAmount = bundle.main.current?.precipitation ?? 0
        let currentlyWet = WeatherSceneResolver.isPrecipitation(currentCode)
            || currentAmount > 0
        let snowCount = wet.filter {
            WeatherSceneResolver.snowCodes.contains($0.weatherCode ?? -1)
        }.count
        let kind: String
        if !wet.isEmpty {
            kind = snowCount * 2 >= wet.count ? "降雪" : "降雨"
        } else {
            kind = WeatherSceneResolver.snowCodes.contains(currentCode ?? -1)
                ? "降雪" : "降雨"
        }
        let summary: String
        if currentlyWet {
            let maxProbability = hours.map(\.probability).max() ?? 0
            summary = "当前有\(kind)，未来 24 小时最高概率 \(Format.percent(maxProbability))。"
        } else if let first = wet.first {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.timeZone = bundle.timeZone
            formatter.dateFormat = "HH时"
            let maxProbability = hours.map(\.probability).max() ?? 0
            summary = "预计 \(formatter.string(from: first.date))前后开始\(kind)，最高概率 \(Format.percent(maxProbability))。"
        } else {
            summary = "未来 24 小时预计无明显降雨。"
        }
        return RainOutlook(hours: hours, summary: summary,
                           currentWeatherCode: currentCode,
                           currentAmount: currentAmount)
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
