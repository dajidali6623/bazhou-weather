import Foundation

/// 主 App 与小组件共享当前城市：通过 App Group 的 UserDefaults 传递。
/// 本文件同时编进主 App 和 Widget Extension 两个 target。
///
/// ⚠️ 上架/自签前把 `appGroupID` 改成你自己的 App Group ID，
/// 并确保主 App 与小组件两个 target 的 entitlements 里写的是同一个 ID，
/// 且该 App Group 已在开发者后台注册、包含在描述文件里（见 README）。
/// 数据源切换（da 2026-12-29 定版：设置里切换彩云/腾讯/高德，心知已去掉）。
/// 主 App 与小组件共用，选中的源同步到共享区，小组件跟随。
enum WeatherDataSource: String, CaseIterable, Identifiable {
    case caiyun
    case tencent
    case amap
    var id: String { rawValue }
    var title: String {
        switch self {
        case .caiyun: return "彩云天气"
        case .tencent: return "腾讯位置"
        case .amap: return "高德地图"
        }
    }
    var shortTitle: String {
        switch self {
        case .caiyun: return "彩云"
        case .tencent: return "腾讯"
        case .amap: return "高德"
        }
    }
}

enum SharedPlaceStore {
    /// App Group ID 占位值，需改成自己的（格式通常为 group.你的域名.应用名）。
    static let appGroupID = "group.com.example.bazhouweather"

    private static let placeKey = "weather.sharedPlace"
    private static let caiyunTokenKey = "weather.caiyunToken"
    private static let tencentKeyKey = "weather.tencentKey"
    private static let amapKeyKey = "weather.amapKey"
    private static let dataSourceKey = "weather.dataSource"
    private static let snapshotKey = "weather.sharedSnapshot"
    private static let interfaceModeKey = "weather.interfaceMode"

    /// 候选共享区：占位 App Group + 按 Bundle ID 推导的 group。
    /// 有些签名工具会自动给 App 注册 `group.<BundleID>` 的 App Group
    /// 并写进描述文件，但不会认工程里写死的占位 ID；两个都写/都读，
    /// 哪条通走哪条。都没通时（entitlements 被剥离）写入各自沙盒、
    /// 互不可见，小组件改走「编辑小组件」里填的 Token（见小组件配置）。
    private static var suites: [UserDefaults] {
        var names = [appGroupID, "\(appGroupID).widget"]
        if let bundleID = Bundle.main.bundleIdentifier {
            let mainID = bundleID.hasSuffix(".widget")
                ? String(bundleID.dropLast(".widget".count)) : bundleID
            names.append("group.\(mainID)")
            names.append("group.\(bundleID)")
        }
        var seen = Set<String>()
        return names
            .filter { seen.insert($0).inserted }
            .compactMap { UserDefaults(suiteName: $0) }
    }

    /// 彩云 Token 同步到 App Group 共享区供小组件读（只存本机，
    /// 绝不进仓库）。主 App 保存 Token 时调用；传 nil/空则删除。
    static func saveCaiyunToken(_ token: String?) {
        let trimmed = token?.trimmingCharacters(in: .whitespacesAndNewlines)
        for defaults in suites {
            if let trimmed, !trimmed.isEmpty {
                defaults.set(trimmed, forKey: caiyunTokenKey)
            } else {
                defaults.removeObject(forKey: caiyunTokenKey)
            }
        }
    }

    /// 小组件读取彩云 Token；未填或 App Group 未配置时为 nil。
    static func loadCaiyunToken() -> String? {
        for defaults in suites {
            if let token = defaults.string(forKey: caiyunTokenKey),
               !token.isEmpty {
                return token
            }
        }
        return nil
    }

    /// 腾讯 Key 同步到共享区供小组件读（只存本机，绝不进仓库）。
    static func saveTencentKey(_ key: String?) {
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        for defaults in suites {
            if let trimmed, !trimmed.isEmpty {
                defaults.set(trimmed, forKey: tencentKeyKey)
            } else {
                defaults.removeObject(forKey: tencentKeyKey)
            }
        }
    }

    static func loadTencentKey() -> String? {
        for defaults in suites {
            if let key = defaults.string(forKey: tencentKeyKey), !key.isEmpty {
                return key
            }
        }
        return nil
    }

    /// 高德 Key 同步到共享区供小组件读（只存本机，绝不进仓库）。
    static func saveAmapKey(_ key: String?) {
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        for defaults in suites {
            if let trimmed, !trimmed.isEmpty {
                defaults.set(trimmed, forKey: amapKeyKey)
            } else {
                defaults.removeObject(forKey: amapKeyKey)
            }
        }
    }

    static func loadAmapKey() -> String? {
        for defaults in suites {
            if let key = defaults.string(forKey: amapKeyKey), !key.isEmpty {
                return key
            }
        }
        return nil
    }

    /// 当前数据源选择同步共享区，小组件跟随主 App 设置切换。
    static func saveDataSource(_ source: WeatherDataSource) {
        for defaults in suites {
            defaults.set(source.rawValue, forKey: dataSourceKey)
        }
    }

    static func loadDataSource() -> WeatherDataSource {
        loadDataSourceIfPresent() ?? .caiyun
    }

    /// 共享区里有没有主 App 写过的数据源；没有说明共享区不通，
    /// 小组件不能默认当彩云（会和主 App 选的源不一致）。
    static func loadDataSourceIfPresent() -> WeatherDataSource? {
        for defaults in suites {
            if let raw = defaults.string(forKey: dataSourceKey),
               let source = WeatherDataSource(rawValue: raw) {
                return source
            }
        }
        return nil
    }

    static func saveInterfaceMode(_ mode: String) {
        for defaults in suites { defaults.set(mode, forKey: interfaceModeKey) }
        UserDefaults.standard.set(mode, forKey: interfaceModeKey)
    }
    static func loadInterfaceMode() -> String {
        for defaults in suites + [UserDefaults.standard] {
            if let mode = defaults.string(forKey: interfaceModeKey) { return mode }
        }
        return "minimal"
    }

    /// 某数据源在共享区里的 Key（按源分槽存放，绝不拿一个源的 Key 打另一个源）。
    static func loadKey(for source: WeatherDataSource) -> String? {
        switch source {
        case .caiyun: return loadCaiyunToken()
        case .tencent: return loadTencentKey()
        case .amap: return loadAmapKey()
        }
    }

    /// 共享区里所有已填的 Key（按源分槽）。小组件跟随 App 时据此
    /// 兜底：共享区记录的数据源过期/缺失时，哪个槽有 Key 就试哪个源。
    static func loadAllKeys() -> [WeatherDataSource: String] {
        var keys: [WeatherDataSource: String] = [:]
        for source in WeatherDataSource.allCases {
            if let key = loadKey(for: source) { keys[source] = key }
        }
        return keys
    }

    // MARK: 编辑 Key 识别结果（小组件本机记忆，不存 Key 本身）

    private static let inferredFingerprintKey = "weather.widgetInferredKeyFingerprint"
    private static let inferredSourceKey = "weather.widgetInferredSource"

    /// 记住「这个指纹的编辑 Key 属于哪个源」，下次跟随模式直达该源，
    /// 不用逐个源试。只存 SHA-256 指纹，不存 Key。
    static func saveInferredSource(_ source: WeatherDataSource,
                                   forKeyFingerprint fingerprint: String) {
        UserDefaults.standard.set(fingerprint, forKey: inferredFingerprintKey)
        UserDefaults.standard.set(source.rawValue, forKey: inferredSourceKey)
    }

    static func loadInferredSource(
        forKeyFingerprint fingerprint: String) -> WeatherDataSource? {
        guard UserDefaults.standard.string(forKey: inferredFingerprintKey)
                == fingerprint,
              let raw = UserDefaults.standard.string(forKey: inferredSourceKey)
        else { return nil }
        return WeatherDataSource(rawValue: raw)
    }

    static func saveSnapshot(_ snapshot: SharedWeatherSnapshot) {
        // 温度为空的快照不落盘：否则会堵住小组件自查、只显示横线。
        guard snapshot.temperature != nil,
              let data = try? JSONEncoder().encode(snapshot) else { return }
        for defaults in suites { defaults.set(data, forKey: snapshotKey) }
        // 本机标准区也存一份：共享区不通（自签剥离 App Group）时，
        // 小组件自己抓成功的数据下次失败还能回退，不横线。
        UserDefaults.standard.set(data, forKey: snapshotKey)
    }

    /// 最新一份温度非空快照（共享区各候选 + 本机标准区里取 fetchedAt
    /// 最新者，避免某个过期 suite 的旧快照抢先被读到）。
    static func loadSnapshot() -> SharedWeatherSnapshot? {
        var newest: SharedWeatherSnapshot?
        for defaults in suites + [UserDefaults.standard] {
            guard let data = defaults.data(forKey: snapshotKey),
                  let snapshot = try? JSONDecoder().decode(
                      SharedWeatherSnapshot.self, from: data),
                  snapshot.temperature != nil else { continue }
            if newest == nil || snapshot.fetchedAt > newest!.fetchedAt {
                newest = snapshot
            }
        }
        return newest
    }

    /// 主 App 切换城市/定位成功后调用，写入共享区供小组件读取。
    static func save(_ place: Place) {
        guard let data = try? JSONEncoder().encode(place) else { return }
        for defaults in suites {
            defaults.set(data, forKey: placeKey)
        }
    }

    /// 共享区里主 App 写过的当前城市；没写过/共享区不通为 nil，
    /// 调用方据此区分「真当前城市」与默认回退，不拿旧快照城市冒充。
    static func loadIfPresent() -> Place? {
        for defaults in suites {
            if let data = defaults.data(forKey: placeKey),
               let place = try? JSONDecoder().decode(Place.self, from: data) {
                return place
            }
        }
        return nil
    }

    /// 小组件读取当前城市；App Group 未配置或主 App 还没写过时回退默认巴州区。
    static func load() -> Place {
        for defaults in suites {
            if let data = defaults.data(forKey: placeKey),
               let place = try? JSONDecoder().decode(Place.self, from: data) {
                return place
            }
        }
        return .bazhou
    }
}

/// 主 App 最近一次成功数据快照：小组件优先用这份，保证与主 App
/// 同一数据源、同一城市、同一时刻（da 实测主 App 6°多云、
/// 小组件 8°雾霾，就是各查各的/共享区不通时小组件默认回彩云）。
struct SharedWeatherSnapshot: Codable {
    struct Hour: Codable {
        var label: String
        var temperature: Double?
        var weatherCode: Int?
        var isDay: Bool
        var precipitationProbability: Double?
        var isSunset: Bool = false
        var isSunrise: Bool = false
    }
    struct Day: Codable {
        var label: String
        var weekday: String
        var isToday: Bool
        /// 白天值，与主 App 逐日行一致。
        var weatherCode: Int?
        /// 夜间值：仅夜间版中号今天行用（旧快照无此字段为 nil）。
        var nightWeatherCode: Int? = nil
        var low: Double?
        var high: Double?
        var precipitationProbability: Double?
    }
    var place: Place
    var sourceRaw: String
    var fetchedAt: Date
    var temperature: Double?
    var apparentTemperature: Double? = nil
    var humidity: Double? = nil
    var weatherCode: Int?
    var isDay: Bool
    var high: Double?
    var low: Double?
    var precipitationProbability: Double?
    var hourly: [Hour]
    var daily: [Day]
    var usAQI: Double?
    var windSpeed: Double?
    var sunrise: String?
    var sunset: String?
}

/// 腾讯请求串行限速闸（da 2026-12-29 实测：腾讯提示每秒请求量上限）。
/// 同一进程内所有腾讯请求排队单路通过，相邻两次请求开始间隔至少
/// 550ms（约每秒不超过 2 次），不再并发打腾讯。主 App 与小组件是
/// 两个进程，各自串行；偶发撞上时靠调用方的限流重试兜底。
/// 本文件同时编进主 App 和 Widget Extension 两个 target。
actor TencentRequestGate {
    static let shared = TencentRequestGate()
    private var locked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var lastStart: Date?

    /// 排队等轮到自己，并等够与上一次请求的最小间隔。
    func acquire() async {
        if locked {
            await withCheckedContinuation { waiters.append($0) }
            // 锁由 release() 直接转交，醒来时仍持有锁。
        } else {
            locked = true
        }
        if let lastStart {
            let wait = 0.55 - Date().timeIntervalSince(lastStart)
            if wait > 0 {
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            }
        }
        lastStart = Date()
    }

    /// 请求结束放行下一个排队的（锁直接转交，不空转）。
    func release() {
        if waiters.isEmpty {
            locked = false
        } else {
            waiters.removeFirst().resume()
        }
    }
}
