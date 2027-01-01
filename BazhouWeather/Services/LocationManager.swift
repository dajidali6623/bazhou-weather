import CoreLocation
import Foundation
import MapKit

enum LocationError: LocalizedError {
    case denied
    case unavailable(String)

    var errorDescription: String? {
        switch self {
        case .denied:
            return "定位权限未开启。可在系统设置里允许定位，或手动搜索城市。"
        case .unavailable(let message):
            return "定位失败（\(message)）。"
        }
    }
}

/// 一次性定位 + 反向地理编码。只在用户点定位按钮或首次启动时调用，
/// 不持续追踪位置。
@MainActor
final class LocationManager: NSObject, ObservableObject {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation, Error>?
    /// 定位超时兜底：信号差时 requestLocation 可能久等不回调，
    /// 8 秒没结果就失败回退，不让启动/刷新一直挂着。
    private var timeoutWork: DispatchWorkItem?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest // 要街道名，千米级反解不出 thoroughfare
    }

    var authorizationStatus: CLAuthorizationStatus {
        manager.authorizationStatus
    }

    /// 获取当前位置并反解出城市名，组装成 Place。
    func currentPlace() async throws -> Place {
        let location = try await requestLocation()
        let resolved = await reverseGeocode(for: location)
        return Place(
            id: "current-location",
            name: resolved.name ?? "当前位置",
            // detail 存街道名（如秦巴大道），小组件标题照晚霞显街道。
            detail: resolved.street,
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            isCurrentLocation: true
        )
    }

    private func requestLocation() async throws -> CLLocation {
        // 已有定位在飞时不覆盖 continuation，避免前一个永久挂起。
        if continuation != nil {
            throw LocationError.unavailable("正在定位")
        }
        switch manager.authorizationStatus {
        case .denied, .restricted:
            throw LocationError.denied
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
            // 等待用户在系统弹窗里选择，结果在 delegate 回调里继续。
            return try await withCheckedThrowingContinuation { cont in
                continuation = cont
                scheduleTimeout(seconds: 30)
            }
        default:
            return try await withCheckedThrowingContinuation { cont in
                continuation = cont
                manager.requestLocation()
                scheduleTimeout()
            }
        }
    }

    private func reverseGeocode(for location: CLLocation) async -> (name: String?, street: String?) {
        let geocoder = CLGeocoder()
        // 反解城市名最多等 4 秒，超时就用「当前位置」，不拖住天气显示。
        let placemarks = await withTaskGroup(of: [CLPlacemark]?.self) { group in
            group.addTask {
                try? await geocoder.reverseGeocodeLocation(
                    location,
                    preferredLocale: Locale(identifier: "zh_CN")
                )
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                geocoder.cancelGeocode()
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard let mark = placemarks?.first else {
            // 系统反解无结果：用用户自填的高德/腾讯 Key 逆地理兜底（国内街道准）。
            let street = await streetFromMapProvider(for: location)
            return (nil, street)
        }
        // 名称优先区县，其次城市，再其次省；街道单独存 detail。
        // thoroughfare 常为空，依次退到 name/areasOfInterest 里的路名。
        let candidates = [mark.thoroughfare, mark.name] + (mark.areasOfInterest ?? [])
        let street = candidates.compactMap { $0 }.first {
            !$0.isEmpty && $0 != mark.subLocality && $0 != mark.locality
                && ($0.hasSuffix("路") || $0.hasSuffix("大道") || $0.hasSuffix("街")
                    || $0.hasSuffix("巷") || $0.hasSuffix("桥") || $0.contains("大道"))
        } ?? mark.thoroughfare
        var resolvedStreet = (street?.isEmpty == false) ? street : nil
        if resolvedStreet == nil {
            // CLGeocoder 在国内常不给 thoroughfare：高德/腾讯逆地理补街道。
            resolvedStreet = await streetFromMapProvider(for: location)
        }
        return (mark.subLocality ?? mark.locality ?? mark.administrativeArea ?? mark.name,
                resolvedStreet)
    }

    /// 用用户自己填的高德/腾讯 Key 做逆地理取街道名（只取街道，
    /// 坐标只发给用户已在用的地图服务商；Key 不记录不外传）。
    private func streetFromMapProvider(for location: CLLocation) async -> String? {
        let lat = location.coordinate.latitude
        let lng = location.coordinate.longitude
        // 高德：regeocode.addressComponent.streetNumber.street
        if let key = KeychainStore.read(.amap) ?? SharedPlaceStore.loadAmapKey() {
            var components = URLComponents(string: "https://restapi.amap.com/v3/geocode/regeo")
            components?.queryItems = [
                URLQueryItem(name: "key", value: key),
                URLQueryItem(name: "location", value: "\(lng),\(lat)"),
                URLQueryItem(name: "extensions", value: "base")
            ]
            if let url = components?.url,
               let (data, _) = try? await URLSession.shared.data(from: url),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let regeocode = json["regeocode"] as? [String: Any],
               let component = regeocode["addressComponent"] as? [String: Any],
               let streetNumber = component["streetNumber"] as? [String: Any],
               let street = streetNumber["street"] as? String,
               !street.isEmpty {
                return street
            }
        }
        // 腾讯：result.address_component.street
        if let key = KeychainStore.read(.tencent) ?? SharedPlaceStore.loadTencentKey() {
            var components = URLComponents(string: "https://apis.map.qq.com/ws/geocoder/v1/")
            components?.queryItems = [
                URLQueryItem(name: "location", value: "\(lat),\(lng)"),
                URLQueryItem(name: "key", value: key)
            ]
            if let url = components?.url,
               let (data, _) = try? await URLSession.shared.data(from: url),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let result = json["result"] as? [String: Any],
               let component = result["address_component"] as? [String: Any],
               let street = component["street"] as? String,
               !street.isEmpty {
                return street
            }
        }
        return nil
    }

    private func scheduleTimeout(seconds: Double = 8) {
        timeoutWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.resume(with: .failure(
                    LocationError.unavailable("定位超时")))
            }
        }
        timeoutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func resume(with result: Result<CLLocation, Error>) {
        timeoutWork?.cancel()
        timeoutWork = nil
        continuation?.resume(with: result)
        continuation = nil
    }
}

extension LocationManager: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard continuation != nil else { return }
            switch manager.authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways:
                manager.requestLocation()
                scheduleTimeout()
            case .denied, .restricted:
                resume(with: .failure(LocationError.denied))
            default:
                break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            if let location = locations.last,
               abs(location.timestamp.timeIntervalSinceNow) < 600 {
                resume(with: .success(location))
            } else {
                resume(with: .failure(LocationError.unavailable("没有返回坐标")))
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            resume(with: .failure(LocationError.unavailable(error.localizedDescription)))
        }
    }
}

/// 城市搜索：优先 iOS 原生 MapKit（中文地名、区县支持好），
/// 原生无结果时再用 CLGeocoder 补一轮；都无结果返回空，
/// 由调用方回退 Open-Meteo geocoding（拼音/国外地名）。
enum PlaceSearchService {
    static func search(keyword: String) async -> [Place] {
        let fromMapKit = await searchWithMapKit(keyword: keyword)
        if !fromMapKit.isEmpty { return fromMapKit }
        return await searchWithGeocoder(keyword: keyword)
    }

    // MARK: MKLocalSearch

    private static func searchWithMapKit(keyword: String) async -> [Place] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = keyword
        request.resultTypes = [.address]
        let search = MKLocalSearch(request: request)
        let response = try? await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<MKLocalSearch.Response, Error>) in
                search.start { response, error in
                    if let response {
                        cont.resume(returning: response)
                    } else {
                        cont.resume(throwing: error ?? LocationError.unavailable("搜索无结果"))
                    }
                }
            }
        } onCancel: {
            search.cancel()
        }
        guard let response else { return [] }
        let places = response.mapItems.compactMap { item -> Place? in
            let mark = item.placemark
            return place(
                name: mark.name ?? mark.subLocality ?? mark.locality,
                detailParts: [mark.administrativeArea, mark.subAdministrativeArea,
                              mark.locality, mark.country],
                coordinate: mark.coordinate
            )
        }
        return ranked(places, keyword: keyword)
    }

    // MARK: CLGeocoder

    private static func searchWithGeocoder(keyword: String) async -> [Place] {
        let geocoder = CLGeocoder()
        let marks = try? await geocoder.geocodeAddressString(
            keyword,
            in: nil,
            preferredLocale: Locale(identifier: "zh_CN")
        )
        guard let marks else { return [] }
        let places = marks.compactMap { mark -> Place? in
            guard let location = mark.location else { return nil }
            return place(
                name: mark.subLocality ?? mark.locality ?? mark.name,
                detailParts: [mark.administrativeArea, mark.subAdministrativeArea,
                              mark.locality, mark.country],
                coordinate: location.coordinate
            )
        }
        return ranked(places, keyword: keyword)
    }

    // MARK: 组装与排序

    private static func place(name: String?, detailParts: [String?],
                              coordinate: CLLocationCoordinate2D) -> Place? {
        guard let name, !name.isEmpty,
              CLLocationCoordinate2DIsValid(coordinate),
              !(coordinate.latitude == 0 && coordinate.longitude == 0) else { return nil }
        var seen = Set<String>([name])
        let detail = detailParts
            .compactMap { $0 }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
            .joined(separator: " · ")
        return Place(
            id: String(format: "apple-%.3f,%.3f", coordinate.latitude, coordinate.longitude),
            name: name,
            detail: detail.isEmpty ? nil : detail,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude
        )
    }

    /// 名称与关键词越接近越靠前；按坐标去重，最多 20 条。
    private static func ranked(_ places: [Place], keyword: String) -> [Place] {
        func score(_ place: Place) -> Int {
            if place.name == keyword { return 0 }
            if place.name.hasPrefix(keyword) { return 1 }
            if place.name.contains(keyword) { return 2 }
            if place.detail?.contains(keyword) == true { return 3 }
            return 4
        }
        var seen = Set<String>()
        return places
            .sorted { score($0) < score($1) }
            .filter { seen.insert($0.favoriteKey).inserted }
            .prefix(20)
            .map { $0 }
    }
}
