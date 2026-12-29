import Foundation
import CoreLocation

enum MapProvider: String, CaseIterable, Identifiable {
    case tencent = "腾讯"
    case amap = "高德"
    var id: String { rawValue }
}

enum MapStyleOption: String, CaseIterable, Identifiable {
    case standard = "标准"
    case satellite = "卫星"
    var id: String { rawValue }
}

enum AppearanceOption: String, CaseIterable, Identifiable {
    case system = "跟随系统"
    case light = "浅色"
    case dark = "深色"
    var id: String { rawValue }
}

struct RoutePreferences {
    var avoidHighway = false
    var avoidCongestion = false
    var leastFee = false
}

enum TravelMode: String, CaseIterable, Identifiable {
    case driving = "驾车"
    case walking = "步行"
    var id: String { rawValue }
    var icon: String { self == .driving ? "car.fill" : "figure.walk" }
}

struct PlaceItem: Identifiable, Equatable {
    let id: String
    let name: String
    let address: String
    let latitude: Double
    let longitude: Double
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
    static func == (lhs: PlaceItem, rhs: PlaceItem) -> Bool { lhs.id == rhs.id }
}

struct RouteStep {
    let instruction: String
    let distanceMeters: Double
    /// 这一步走完时所在位置（转弯点），语音导航靠它判断何时播下一步。
    let endCoordinate: CLLocationCoordinate2D?
}

struct RouteInfo {
    let distanceMeters: Double
    let durationSeconds: Double
    let polyline: [CLLocationCoordinate2D]
    let steps: [RouteStep]

    var distanceText: String {
        distanceMeters >= 1000
            ? String(format: "%.1f 公里", distanceMeters / 1000)
            : "\(Int(distanceMeters)) 米"
    }
    var durationText: String {
        let minutes = Int((durationSeconds / 60).rounded())
        if minutes >= 60 { return "\(minutes / 60) 小时 \(minutes % 60) 分钟" }
        return "\(max(minutes, 1)) 分钟"
    }
}

enum MapServiceError: LocalizedError {
    case missingKey(String)
    case api(String)
    case empty

    var errorDescription: String? {
        switch self {
        case .missingKey(let name): return "还没填\(name) Key，点右上角齿轮在设置里填。"
        case .api(let message): return message
        case .empty: return "没有找到结果，换个关键词试试。"
        }
    }
}
