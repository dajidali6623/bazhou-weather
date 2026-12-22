import Foundation

/// 主 App 与小组件共享当前城市：通过 App Group 的 UserDefaults 传递。
/// 本文件同时编进主 App 和 Widget Extension 两个 target。
///
/// ⚠️ 上架/自签前把 `appGroupID` 改成你自己的 App Group ID，
/// 并确保主 App 与小组件两个 target 的 entitlements 里写的是同一个 ID，
/// 且该 App Group 已在开发者后台注册、包含在描述文件里（见 README）。
enum SharedPlaceStore {
    /// App Group ID 占位值，需改成自己的（格式通常为 group.你的域名.应用名）。
    static let appGroupID = "group.com.example.bazhouweather"

    private static let placeKey = "weather.sharedPlace"

    /// 主 App 切换城市/定位成功后调用，写入共享区供小组件读取。
    static func save(_ place: Place) {
        guard let defaults = UserDefaults(suiteName: appGroupID),
              let data = try? JSONEncoder().encode(place) else { return }
        defaults.set(data, forKey: placeKey)
    }

    /// 小组件读取当前城市；App Group 未配置或主 App 还没写过时回退默认巴州区。
    static func load() -> Place {
        guard let defaults = UserDefaults(suiteName: appGroupID),
              let data = defaults.data(forKey: placeKey),
              let place = try? JSONDecoder().decode(Place.self, from: data) else {
            return .bazhou
        }
        return place
    }
}
