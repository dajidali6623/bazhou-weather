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
    /// 最近一次成功定位的城市：城市列表置顶显示「我的位置」，
    /// 即使当前在看别的城市也不丢；从未定位成功则为 nil（列表不显示该卡）。
    @Published private(set) var locatedPlace: Place?
    /// 城市列表卡片摘要缓存（key 为 favoriteKey）：打开先显示缓存，
    /// 再批量刷新；持久化到 UserDefaults，重启不白屏。
    @Published private(set) var citySummaries: [String: CitySummary] = [:]
    @Published private(set) var isRefreshingSummaries = false
    private var summariesFetchedAt: Date?
    @Published private(set) var isRefreshing = false
    /// 定位失败等一次性提示，界面以横幅显示，可关闭。
    @Published var notice: String?
    /// 上次成功拉取的天气快照，启动页立即呈现；无缓存时为 nil。
    @Published private(set) var cachedSnapshot: CachedWeatherSnapshot?
    /// 当前界面显示的是落盘缓存（启动先行显示、后台刷新中）时为 true，
    /// 界面据此显示「正在更新」小提示；新数据到达后置 false。
    @Published private(set) var isShowingCache = false
    /// 启动时是否命中了完整预报缓存（命中则跳过启动页直接进主页）。
    private(set) var hasCachedBundle = false

    private let service = ForecastService()
    let locationManager = LocationManager()
    /// 防重复刷新：同一地点已有请求在飞时，后续刷新直接忽略；
    /// 切到新地点则放行，并用代次号丢弃旧地点的迟到结果。
    private var refreshGeneration = 0
    private var inFlightPlaceKey: String?
    private var fetchTask: Task<WeatherBundle, Error>?

    private static let placeKey = "weather.selectedPlace"
    private static let favoritesKey = "weather.favorites"
    private static let locatedKey = "weather.locatedPlace"
    private static let summariesKey = "weather.citySummaries"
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
        if let data = UserDefaults.standard.data(forKey: Self.locatedKey),
           let saved = try? JSONDecoder().decode(Place.self, from: data) {
            locatedPlace = saved
        } else if place.isCurrentLocation {
            locatedPlace = place
        }
        if let data = UserDefaults.standard.data(forKey: Self.summariesKey),
           let saved = try? JSONDecoder().decode([String: CitySummary].self, from: data) {
            citySummaries = saved
        }
        // 启动页缓存：优先本机 UserDefaults，App Group 共享区兜底。
        let snapshotData = UserDefaults.standard.data(forKey: Self.snapshotKey)
            ?? UserDefaults(suiteName: SharedPlaceStore.appGroupID)?
                .data(forKey: Self.snapshotKey)
        if let snapshotData,
           let snapshot = try? JSONDecoder().decode(CachedWeatherSnapshot.self,
                                                    from: snapshotData),
           // 启动页快照只认同城市、同数据源、6 小时内且未跨天、温度非空的；
           // 旧版无源/城市字段的快照不冒充当前数据，直接走刷新。
           snapshot.temperature != nil,
           snapshot.placeKey == place.favoriteKey,
           snapshot.sourceRaw == ForecastService.selectedSource.rawValue,
           Date().timeIntervalSince(snapshot.fetchedAt) <= 6 * 3600,
           Calendar.current.isDateInToday(snapshot.fetchedAt) {
            cachedSnapshot = snapshot
        }
        // 完整预报缓存：同城市才进主页，后台再刷新。源不符/过期/跨天时
        // 仍可作离线旧数据展示，但必须标明旧数据与来源（见 notice），
        // 且逐日里过去的日期先剔掉，「今天」不得是昨天。
        if let cached = Self.loadCachedBundle(),
           cached.place.favoriteKey == place.favoriteKey,
           cached.bundle.main.current?.temperature != nil {
            let bundle = Self.trimmingPastDays(cached.bundle)
            state = .loaded(bundle)
            hasCachedBundle = true
            isShowingCache = true
            let sourceMatches = cached.sourceRaw
                == ForecastService.selectedSource.rawValue
            let fresh = Date().timeIntervalSince(cached.fetchedAt) <= 6 * 3600
                && Calendar.current.isDateInToday(cached.fetchedAt)
            if !sourceMatches || !fresh {
                let sourceName = cached.sourceRaw
                    .flatMap { WeatherDataSource(rawValue: $0)?.title }
                    ?? cached.dataSourceName ?? "旧数据源"
                notice = "显示的是\(sourceName)的旧数据（更新于\(cached.fetchedAt.formatted(date: .abbreviated, time: .shortened))），正在按当前数据源刷新。"
            }
        }
    }

    // MARK: 完整预报落盘缓存

    nonisolated private static var bundleCacheURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory,
                                 in: .userDomainMask).first?
            .appendingPathComponent("weather-bundle-cache-caiyun.json")
    }

    nonisolated private static func loadCachedBundle() -> CachedWeatherBundle? {
        guard let url = bundleCacheURL,
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(CachedWeatherBundle.self, from: data)
    }

    /// 剔掉逐日里已经过去的日期（各字段数组同步截断），
    /// 保证逐日第一行「今天」不是昨天；全是过去日期则逐日置空。
    nonisolated private static func trimmingPastDays(
        _ bundle: WeatherBundle) -> WeatherBundle {
        guard var daily = bundle.main.daily, !daily.time.isEmpty else {
            return bundle
        }
        var calendar = Calendar.current
        calendar.timeZone = bundle.timeZone
        let todayStart = calendar.startOfDay(for: Date())
        let dropCount = daily.time.prefix { raw in
            guard let date = APIDate.parse(String(raw.prefix(10)),
                                           timeZone: bundle.timeZone)
            else { return false }
            return date < todayStart
        }.count
        guard dropCount > 0 else { return bundle }
        if dropCount >= daily.time.count {
            var copy = bundle
            copy.main.daily = nil
            return copy
        }
        func trimmed<T>(_ array: [T?]?) -> [T?]? {
            array.map { Array($0.dropFirst(dropCount)) }
        }
        daily.time = Array(daily.time.dropFirst(dropCount))
        daily.weatherCode = trimmed(daily.weatherCode)
        daily.nightWeatherCode = trimmed(daily.nightWeatherCode)
        daily.temperatureMax = trimmed(daily.temperatureMax)
        daily.temperatureMin = trimmed(daily.temperatureMin)
        daily.sunrise = trimmed(daily.sunrise)
        daily.sunset = trimmed(daily.sunset)
        daily.uvIndexMax = trimmed(daily.uvIndexMax)
        daily.precipitationProbabilityMax = trimmed(daily.precipitationProbabilityMax)
        daily.windSpeedMax = trimmed(daily.windSpeedMax)
        daily.windDirectionDominant = trimmed(daily.windDirectionDominant)
        daily.usAQI = trimmed(daily.usAQI)
        var copy = bundle
        copy.main.daily = daily
        return copy
    }

    /// 后台落盘，不阻塞主线程刷新完成后的界面更新。
    private func saveCachedBundle(_ bundle: WeatherBundle) {
        let cached = CachedWeatherBundle(bundle: bundle,
                                         sourceRaw: ForecastService.selectedSource.rawValue)
        Task.detached(priority: .utility) {
            guard let url = Self.bundleCacheURL,
                  let data = try? JSONEncoder().encode(cached) else { return }
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    // MARK: 启动与刷新

    /// 首次启动尝试定位；之后用上次选的地点。定位失败回退默认巴州区并提示。
    /// 定位不阻塞启动：先按已选/默认地点（或缓存）刷新，定位成功再切换过去；
    /// 定位弹窗/等待期间界面已经有天气可看。
    func start() async {
        let firstLaunch = !UserDefaults.standard.bool(forKey: Self.launchedKey)
        UserDefaults.standard.set(true, forKey: Self.launchedKey)
        // 首次启动、当前是定位地点、或还是默认巴州区（回退值非用户选的）
        // 时都定位一次：小组件要定位箭头+街道名，旧定位地点也要刷新街道。
        // 每次启动都定位刷新街道名（小组件/标题显街道）；当前在看
        // 收藏城市时只更新定位地点、不切走。未授权时不弹框打扰。
        let shouldSelect = firstLaunch || place.isCurrentLocation
            || place.id == Place.bazhou.id
        if shouldSelect || locationManager.authorizationStatus == .authorizedWhenInUse
            || locationManager.authorizationStatus == .authorizedAlways {
            Task { await locate(fallbackNotice: firstLaunch,
                                refreshOnFailure: false,
                                selectResult: shouldSelect) }
        }
        await refresh()
    }

    /// 请求被取消不是失败：下拉刷新被打断、切城市、视图消失都会取消请求，
    /// 这类情况静默处理，绝不弹「刷新失败：已取消」。
    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let urlError = error as? URLError, urlError.code == .cancelled { return true }
        return Task.isCancelled
    }

    func refresh(force: Bool = false) async {
        let targetPlace = place
        // 同一地点重复触发直接忽略；force 用于改数据源/Key 后必须重拉。
        if !force, inFlightPlaceKey == targetPlace.favoriteKey { return }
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
        fetchTask?.cancel()
        let task = Task { try await service.fetchBundle(for: targetPlace) }
        fetchTask = task
        do {
            let bundle = try await task.value
            // 期间已切到新地点：旧结果丢弃，不覆盖新地点的界面。
            guard generation == refreshGeneration else { return }
            // 空包/实况温度为空（切到没填 Key 的源等）：同城市已有好数据
            // 就保留旧数据 + 横幅说明，不把主页清空；没有好数据才进
            // 明确的空状态。空包也不覆盖好缓存/快照/摘要。
            guard bundle.main.current?.temperature != nil else {
                if case .loaded(let existing) = state,
                   existing.place.favoriteKey == targetPlace.favoriteKey,
                   existing.main.current?.temperature != nil {
                    notice = "当前数据源\(ForecastService.selectedSource.title)还没填 Key 或暂无数据，仍显示\(existing.dataSourceName)的上一份数据。去设置填好 Key 后下拉刷新。"
                    isShowingCache = true
                } else {
                    state = .loaded(bundle)
                    isShowingCache = false
                    notice = nil
                }
                return
            }
            // 逐日第一行不得是过去日期（源偶发回昨天起算时剔掉）。
            let trimmed = Self.trimmingPastDays(bundle)
            state = .loaded(trimmed)
            isShowingCache = false
            notice = nil
            saveSnapshot(trimmed)
            saveCachedBundle(trimmed)
            // 当前城市摘要顺手更新，城市列表里这张卡不用再等批量刷新。
            citySummaries[trimmed.place.favoriteKey] = CitySummary(bundle: trimmed)
            persistSummaries()
            // 小组件与主 App 同一份数据：写共享快照并立刻刷新小组件。
            SharedPlaceStore.save(trimmed.place)
            SharedPlaceStore.saveDataSource(ForecastService.selectedSource)
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            guard generation == refreshGeneration else { return }
            if Self.isCancellation(error) { return }
            if case .loaded(let existing) = state {
                // 保留旧数据并标清来源/更新时间，不冒充刚刷新的。
                notice = "刷新失败：\(error.localizedDescription) 仍显示\(existing.dataSourceName) \(existing.fetchedAt.formatted(date: .omitted, time: .shortened)) 的数据。"
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }

    /// 每次成功拉取后更新启动页缓存（本机 + App Group 共享区）。
    private func saveSnapshot(_ bundle: WeatherBundle) {
        // 温度为空不写任何快照，避免堵住小组件自查/启动页显示横线。
        guard bundle.main.current?.temperature != nil else { return }
        let snapshot = CachedWeatherSnapshot(
            bundle: bundle,
            sourceRaw: ForecastService.selectedSource.rawValue)
        cachedSnapshot = snapshot
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        UserDefaults.standard.set(data, forKey: Self.snapshotKey)
        UserDefaults(suiteName: SharedPlaceStore.appGroupID)?
            .set(data, forKey: Self.snapshotKey)
        SharedPlaceStore.saveSnapshot(sharedSnapshot(bundle))
    }

    /// 给小组件的完整快照：与首页同一 bundle 组装，温度/状况/高低温/
    /// 逐小时/逐日全部同源同值，小组件不再自己另查一遍对不上。
    private func sharedSnapshot(_ bundle: WeatherBundle) -> SharedWeatherSnapshot {
        let points = hourlyPoints(for: bundle)
        var hours: [(date: Date, hour: SharedWeatherSnapshot.Hour)] = []
        // 第一格「现在」照晚霞：用实况温度/状况，后面接未来整点。
        for (index, point) in points.prefix(5).enumerated() {
            hours.append((point.date, .init(
                label: index == 0 ? "现在"
                    : APIDate.hourLabel(point.date, timeZone: bundle.timeZone),
                temperature: index == 0
                    ? (bundle.main.current?.temperature ?? point.temperature)
                    : point.temperature,
                weatherCode: index == 0
                    ? (bundle.main.current?.weatherCode ?? point.weatherCode)
                    : point.weatherCode,
                isDay: point.isDay,
                precipitationProbability: index == 0
                    ? nil : point.precipitationProbability)))
        }
        // 日落/日出格：未来 6 小时内插入，与小组件原版式一致。
        let daily = bundle.main.daily
        let sunCandidates: [(index: Int, isSunset: Bool)] = [(0, true), (1, false)]
        for candidate in sunCandidates {
            let raw = candidate.isSunset
                ? (daily?.sunset?[safe: candidate.index] ?? nil)
                : (daily?.sunrise?[safe: candidate.index] ?? nil)
            guard let raw,
                  let sunDate = APIDate.parse(raw, timeZone: bundle.timeZone),
                  sunDate > Date(),
                  sunDate.timeIntervalSinceNow <= 6 * 3600 else { continue }
            let nearest = points.min {
                abs($0.date.timeIntervalSince(sunDate))
                    < abs($1.date.timeIntervalSince(sunDate))
            }
            hours.append((sunDate, .init(
                label: APIDate.timeLabel(sunDate, timeZone: bundle.timeZone),
                temperature: nearest?.temperature, weatherCode: nil,
                isDay: candidate.isSunset,
                precipitationProbability: nil,
                isSunset: candidate.isSunset,
                isSunrise: !candidate.isSunset)))
            break
        }
        let dayCount = min(daily?.time.count ?? 0, 7)
        var days: [SharedWeatherSnapshot.Day] = []
        for index in 0..<dayCount {
            guard let raw = daily?.time[safe: index],
                  let date = APIDate.parse(raw, timeZone: bundle.timeZone)
            else { continue }
            let day = SharedWeatherSnapshot.Day(
                    label: APIDate.weekdayLabel(date, timeZone: bundle.timeZone,
                                                 isToday: index == 0),
                    weekday: APIDate.weekdayLabel(date, timeZone: bundle.timeZone,
                                                   isToday: false),
                    isToday: index == 0,
                    weatherCode: daily?.weatherCode?[safe: index] ?? nil,
                    nightWeatherCode: daily?.nightWeatherCode?[safe: index] ?? nil,
                    low: daily?.temperatureMin?[safe: index] ?? nil,
                    high: daily?.temperatureMax?[safe: index] ?? nil,
                    precipitationProbability:
                        daily?.precipitationProbabilityMax?[safe: index] ?? nil)
            days.append(day)
        }
        func sunTime(_ raw: String?) -> String? {
            guard let raw, let date = APIDate.parse(raw, timeZone: bundle.timeZone)
            else { return nil }
            return APIDate.timeLabel(date, timeZone: bundle.timeZone)
        }
        return SharedWeatherSnapshot(
            place: bundle.place,
            sourceRaw: ForecastService.selectedSource.rawValue,
            fetchedAt: bundle.fetchedAt,
            temperature: bundle.main.current?.temperature,
            apparentTemperature: bundle.main.current?.apparentTemperature
                ?? bundle.main.hourly?.apparentTemperature?.first.flatMap { $0 }
                ?? ApparentTemperature.estimate(
                    temperature: bundle.main.current?.temperature,
                    humidityPercent: bundle.main.current?.humidity,
                    windKmh: bundle.main.current?.windSpeed),
            humidity: bundle.main.current?.humidity,
            weatherCode: bundle.main.current?.weatherCode,
            isDay: (bundle.main.current?.isDay ?? 1) == 1,
            high: daily?.temperatureMax?[safe: 0] ?? nil,
            low: daily?.temperatureMin?[safe: 0] ?? nil,
            precipitationProbability:
                daily?.precipitationProbabilityMax?[safe: 0] ?? nil,
            hourly: hours.sorted { $0.date < $1.date }.prefix(6).map(\.hour),
            daily: days,
            usAQI: bundle.airQuality?.usAQI,
            windSpeed: bundle.main.current?.windSpeed,
            sunrise: sunTime(daily?.sunrise?[safe: 0] ?? nil),
            sunset: sunTime(daily?.sunset?[safe: 0] ?? nil))
    }

    func select(_ newPlace: Place) async {
        place = newPlace
        persistPlace()
        await refresh()
    }

    /// 点定位按钮：成功切到当前位置，失败保持/回退默认地点并提示。
    func locate(fallbackNotice: Bool = true, refreshOnFailure: Bool = true,
                selectResult: Bool = true) async {
        do {
            let located = try await locationManager.currentPlace()
            locatedPlace = located
            if let data = try? JSONEncoder().encode(located) {
                UserDefaults.standard.set(data, forKey: Self.locatedKey)
            }
            if selectResult {
                await select(located)
            } else if place.isCurrentLocation {
                // 定位地点街道刷新了但坐标没变：同步标题/快照地点。
                place = located
                persistPlace()
                SharedPlaceStore.save(located)
                WidgetCenter.shared.reloadAllTimelines()
            }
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
            // 启动时定位失败不用再刷：start() 已按默认地点在刷新。
            if refreshOnFailure {
                await refresh()
            }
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
        persistFavorites()
    }

    /// 城市页「+」添加：已收藏不重复加。
    func addFavorite(_ candidate: Place) {
        guard !isFavorite(candidate) else { return }
        var saved = candidate
        saved.isCurrentLocation = false
        favorites.append(saved)
        persistFavorites()
    }

    func removeFavorites(at offsets: IndexSet) {
        favorites.remove(atOffsets: offsets)
        persistFavorites()
    }

    /// 城市页拖动排序，顺序即主页左右滑动切换的顺序。
    func moveFavorites(from source: IndexSet, to destination: Int) {
        favorites.move(fromOffsets: source, toOffset: destination)
        persistFavorites()
    }

    private func persistFavorites() {
        let keys = Set(citySequence.map(\.favoriteKey) + [place.favoriteKey])
        citySummaries = citySummaries.filter { keys.contains($0.key) }
        persistSummaries()
        if let data = try? JSONEncoder().encode(favorites) {
            UserDefaults.standard.set(data, forKey: Self.favoritesKey)
        }
    }

    // MARK: 多城市

    /// 城市切换序列：定位城市置顶 + 收藏城市（与城市列表顺序一致，去重）。
    var citySequence: [Place] {
        var sequence: [Place] = []
        if let locatedPlace { sequence.append(locatedPlace) }
        for favorite in favorites
        where !sequence.contains(where: { $0.favoriteKey == favorite.favoriteKey }) {
            sequence.append(favorite)
        }
        return sequence
    }

    /// 主页左右滑动切换城市：offset +1 下一个、-1 上一个，到头停住不循环。
    /// 当前城市不在序列里时，滑向序列首/尾。
    func switchCity(offset: Int) async {
        let sequence = citySequence
        guard sequence.count > 1 else { return }
        let currentIndex = sequence.firstIndex { $0.favoriteKey == place.favoriteKey }
        let targetIndex: Int
        if let currentIndex {
            targetIndex = min(max(currentIndex + offset, 0), sequence.count - 1)
            guard targetIndex != currentIndex else { return }
        } else {
            targetIndex = offset > 0 ? 0 : sequence.count - 1
        }
        await select(sequence[targetIndex])
    }

    /// 打开城市页时批量刷新全部卡片摘要（一次请求），失败保留缓存。
    func refreshCitySummaries() async {
        guard !isRefreshingSummaries else { return }
        if let summariesFetchedAt,
           Date().timeIntervalSince(summariesFetchedAt) < 600,
           !citySummaries.isEmpty { return }
        var places = citySequence
        if !places.contains(where: { $0.favoriteKey == place.favoriteKey }) {
            places.append(place)
        }
        guard !places.isEmpty else { return }
        isRefreshingSummaries = true
        defer { isRefreshingSummaries = false }
        let fresh = await service.fetchSummaries(for: places)
        guard !fresh.isEmpty else { return }
        summariesFetchedAt = Date()
        for (key, summary) in fresh { citySummaries[key] = summary }
        persistSummaries()
    }

    private func persistSummaries() {
        if let data = try? JSONEncoder().encode(citySummaries) {
            UserDefaults.standard.set(data, forKey: Self.summariesKey)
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
        return (0..<72).compactMap { offset -> HourlyPoint? in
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
        return (0..<72).compactMap { offset -> (date: Date, probability: Double, amount: Double)? in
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
