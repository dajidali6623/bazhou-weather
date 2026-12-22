import CoreLocation
import Foundation

enum LocationError: LocalizedError {
    case denied
    case unavailable(String)

    var errorDescription: String? {
        switch self {
        case .denied:
            return "定位权限未开启，已显示默认地点巴州区。可在系统设置里允许定位，或手动搜索城市。"
        case .unavailable(let message):
            return "定位失败（\(message)），已显示默认地点巴州区。"
        }
    }
}

/// 一次性定位 + 反向地理编码。只在用户点定位按钮或首次启动时调用，
/// 不持续追踪位置。
@MainActor
final class LocationManager: NSObject, ObservableObject {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation, Error>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer // 天气够用，也省电
    }

    var authorizationStatus: CLAuthorizationStatus {
        manager.authorizationStatus
    }

    /// 获取当前位置并反解出城市名，组装成 Place。
    func currentPlace() async throws -> Place {
        let location = try await requestLocation()
        let name = await reverseGeocodeName(for: location)
        return Place(
            id: "current-location",
            name: name ?? "当前位置",
            detail: nil,
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            isCurrentLocation: true
        )
    }

    private func requestLocation() async throws -> CLLocation {
        switch manager.authorizationStatus {
        case .denied, .restricted:
            throw LocationError.denied
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
            // 等待用户在系统弹窗里选择，结果在 delegate 回调里继续。
            return try await withCheckedThrowingContinuation { cont in
                continuation = cont
            }
        default:
            return try await withCheckedThrowingContinuation { cont in
                continuation = cont
                manager.requestLocation()
            }
        }
    }

    private func reverseGeocodeName(for location: CLLocation) async -> String? {
        let geocoder = CLGeocoder()
        let placemarks = try? await geocoder.reverseGeocodeLocation(
            location,
            preferredLocale: Locale(identifier: "zh_CN")
        )
        guard let mark = placemarks?.first else { return nil }
        // 优先区县，其次城市，再其次省。
        return mark.subLocality ?? mark.locality ?? mark.administrativeArea ?? mark.name
    }

    private func resume(with result: Result<CLLocation, Error>) {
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
            case .denied, .restricted:
                resume(with: .failure(LocationError.denied))
            default:
                break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            if let location = locations.last {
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
