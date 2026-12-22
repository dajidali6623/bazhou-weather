import Foundation

/// 一个可查看天气的地点：默认地点、搜索城市、收藏城市或当前定位。
struct Place: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    /// 省 / 市 / 区等上级行政区说明，可为空。
    var detail: String?
    var latitude: Double
    var longitude: Double
    /// 是否来自当前定位（界面上显示定位标记）。
    var isCurrentLocation: Bool = false

    /// 默认地点：巴中市巴州区塔子山附近。定位失败或未授权时回退到这里。
    static let bazhou = Place(
        id: "default-bazhou",
        name: "巴州区",
        detail: "四川省 · 巴中市",
        latitude: 31.84,
        longitude: 106.78
    )

    var subtitle: String {
        if isCurrentLocation { return "当前定位" }
        return detail ?? ""
    }

    /// 收藏去重键：坐标四舍五入到小数点后 3 位，避免同城重复收藏。
    var favoriteKey: String {
        String(format: "%.3f,%.3f", latitude, longitude)
    }
}
