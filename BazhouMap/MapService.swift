import Foundation
import CoreLocation

/// 腾讯位置服务 / 高德 Web 服务。Key 由使用者在设置里自己填，不内置、不上传仓库。
/// 两家坐标均为 GCJ-02，与 iOS 地图在中国大陆的显示坐标一致，直接使用。
struct MapService {
    let provider: MapProvider
    let tencentKey: String
    let amapKey: String

    private var key: String {
        (provider == .tencent ? tencentKey : amapKey)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func requireKey() throws -> String {
        let value = key
        guard !value.isEmpty else { throw MapServiceError.missingKey(provider.rawValue) }
        return value
    }

    private func getJSON(_ urlString: String) async throws -> [String: Any] {
        guard let url = URL(string: urlString) else {
            throw MapServiceError.api("请求地址不对。")
        }
        let (data, _) = try await URLSession.shared.data(from: url)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw MapServiceError.api("返回数据看不懂。")
        }
        return object
    }

    private func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
    }

    // MARK: - 搜地点

    func search(keyword: String, center: CLLocationCoordinate2D?) async throws -> [PlaceItem] {
        switch provider {
        case .tencent: return try await searchTencent(keyword: keyword, center: center)
        case .amap: return try await searchAmap(keyword: keyword, center: center)
        }
    }

    private func searchTencent(keyword: String, center: CLLocationCoordinate2D?) async throws -> [PlaceItem] {
        let key = try requireKey()
        let boundary: String
        if let center {
            boundary = "nearby(\(center.latitude),\(center.longitude),20000,1)"
        } else {
            boundary = "region(巴中市,1)"
        }
        let url = "https://apis.map.qq.com/ws/place/v1/search?keyword=\(encode(keyword))&boundary=\(encode(boundary))&page_size=20&key=\(key)"
        let json = try await getJSON(url)
        guard (json["status"] as? Int) == 0 else {
            throw MapServiceError.api("腾讯搜索失败：\(json["message"] as? String ?? "未知错误")")
        }
        let rows = json["data"] as? [[String: Any]] ?? []
        let places: [PlaceItem] = rows.compactMap { row in
            guard let location = row["location"] as? [String: Any],
                  let lat = (location["lat"] as? NSNumber)?.doubleValue,
                  let lng = (location["lng"] as? NSNumber)?.doubleValue,
                  let title = row["title"] as? String else { return nil }
            return PlaceItem(id: row["id"] as? String ?? title + "\(lat),\(lng)",
                             name: title,
                             address: row["address"] as? String ?? "",
                             latitude: lat, longitude: lng)
        }
        if places.isEmpty { throw MapServiceError.empty }
        return places
    }

    private func searchAmap(keyword: String, center: CLLocationCoordinate2D?) async throws -> [PlaceItem] {
        let key = try requireKey()
        let url: String
        if let center {
            url = "https://restapi.amap.com/v3/place/around?key=\(key)&location=\(center.longitude),\(center.latitude)&keywords=\(encode(keyword))&radius=20000&offset=20&page=1&extensions=base"
        } else {
            url = "https://restapi.amap.com/v3/place/text?key=\(key)&keywords=\(encode(keyword))&city=巴中市&offset=20&page=1&extensions=base"
        }
        let json = try await getJSON(url)
        guard (json["status"] as? String) == "1" else {
            throw MapServiceError.api("高德搜索失败：\(json["info"] as? String ?? "未知错误")")
        }
        let rows = json["pois"] as? [[String: Any]] ?? []
        let places: [PlaceItem] = rows.compactMap { row in
            guard let location = row["location"] as? String,
                  let name = row["name"] as? String else { return nil }
            let parts = location.split(separator: ",")
            guard parts.count == 2, let lng = Double(parts[0]), let lat = Double(parts[1]) else { return nil }
            let address = row["address"] as? String ?? ""
            let district = row["adname"] as? String ?? ""
            return PlaceItem(id: row["id"] as? String ?? name + location,
                             name: name,
                             address: district + address,
                             latitude: lat, longitude: lng)
        }
        if places.isEmpty { throw MapServiceError.empty }
        return places
    }

    // MARK: - 输入联想

    func suggest(keyword: String) async throws -> [PlaceItem] {
        switch provider {
        case .tencent: return try await suggestTencent(keyword: keyword)
        case .amap: return try await suggestAmap(keyword: keyword)
        }
    }

    private func suggestTencent(keyword: String) async throws -> [PlaceItem] {
        let key = try requireKey()
        let url = "https://apis.map.qq.com/ws/place/v1/suggestion/?keyword=\(encode(keyword))&region=\(encode("巴中市"))&region_fix=1&key=\(key)"
        let json = try await getJSON(url)
        guard (json["status"] as? Int) == 0 else {
            throw MapServiceError.api("腾讯联想失败：\(json["message"] as? String ?? "未知错误")")
        }
        let rows = json["data"] as? [[String: Any]] ?? []
        return rows.compactMap { row in
            guard let location = row["location"] as? [String: Any],
                  let lat = (location["lat"] as? NSNumber)?.doubleValue,
                  let lng = (location["lng"] as? NSNumber)?.doubleValue,
                  let title = row["title"] as? String else { return nil }
            return PlaceItem(id: row["id"] as? String ?? title + "\(lat),\(lng)",
                             name: title,
                             address: row["address"] as? String ?? "",
                             latitude: lat, longitude: lng)
        }
    }

    private func suggestAmap(keyword: String) async throws -> [PlaceItem] {
        let key = try requireKey()
        let url = "https://restapi.amap.com/v3/assistant/inputtips?key=\(key)&keywords=\(encode(keyword))&city=\(encode("巴中市"))&citylimit=true"
        let json = try await getJSON(url)
        guard (json["status"] as? String) == "1" else {
            throw MapServiceError.api("高德联想失败：\(json["info"] as? String ?? "未知错误")")
        }
        let rows = json["tips"] as? [[String: Any]] ?? []
        return rows.compactMap { row in
            guard let location = row["location"] as? String,
                  let name = row["name"] as? String else { return nil }
            let parts = location.split(separator: ",")
            guard parts.count == 2, let lng = Double(parts[0]), let lat = Double(parts[1]) else { return nil }
            let district = row["district"] as? String ?? ""
            let address = row["address"] as? String ?? ""
            return PlaceItem(id: row["id"] as? String ?? name + location,
                             name: name,
                             address: district + address,
                             latitude: lat, longitude: lng)
        }
    }

    // MARK: - 路线规划

    func route(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D,
               mode: TravelMode, preferences: RoutePreferences) async throws -> RouteInfo {
        switch provider {
        case .tencent: return try await routeTencent(from: from, to: to, mode: mode, preferences: preferences)
        case .amap: return try await routeAmap(from: from, to: to, mode: mode, preferences: preferences)
        }
    }

    private func routeTencent(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D,
                              mode: TravelMode, preferences: RoutePreferences) async throws -> RouteInfo {
        let key = try requireKey()
        let path = mode == .driving ? "driving" : "walking"
        var policy = ""
        if mode == .driving {
            var parts = ["LEAST_TIME"]
            if preferences.avoidCongestion { parts.append("REAL_TRAFFIC") }
            if preferences.leastFee { parts.append("LEAST_FEE") }
            if preferences.avoidHighway { parts.append("AVOID_HIGHWAY") }
            policy = "&policy=\(parts.joined(separator: ","))"
        }
        let url = "https://apis.map.qq.com/ws/direction/v1/\(path)/?from=\(from.latitude),\(from.longitude)&to=\(to.latitude),\(to.longitude)\(policy)&key=\(key)"
        let json = try await getJSON(url)
        guard (json["status"] as? Int) == 0,
              let result = json["result"] as? [String: Any],
              let routes = result["routes"] as? [[String: Any]],
              let first = routes.first else {
            throw MapServiceError.api("腾讯路线失败：\(json["message"] as? String ?? "未知错误")")
        }
        let distance = (first["distance"] as? NSNumber)?.doubleValue ?? 0
        let duration = (first["duration"] as? NSNumber)?.doubleValue ?? 0 // 分钟
        let stepsRows = first["steps"] as? [[String: Any]] ?? []
        let polyline = Self.decodeTencentPolyline(first["polyline"] as? [NSNumber] ?? [])
        let steps: [RouteStep] = stepsRows.compactMap { row in
            guard let instruction = row["instruction"] as? String else { return nil }
            var end: CLLocationCoordinate2D?
            // polyline_idx 是点串里的下标区间，如第4~6个坐标为 [6, 11]，
            // 末下标除以2即这一步终点坐标的序号。
            if let idx = row["polyline_idx"] as? [NSNumber], let last = idx.last {
                let coordIndex = min(max(last.intValue / 2, 0), polyline.count - 1)
                if polyline.indices.contains(coordIndex) { end = polyline[coordIndex] }
            }
            return RouteStep(instruction: instruction,
                             distanceMeters: (row["distance"] as? NSNumber)?.doubleValue ?? 0,
                             endCoordinate: end)
        }
        return RouteInfo(distanceMeters: distance,
                         durationSeconds: duration * 60,
                         polyline: polyline.isEmpty ? [from, to] : polyline,
                         steps: steps)
    }

    /// 腾讯路线 polyline 是压缩格式：前两个数是起点纬度、经度的原始度数
    /// （如 31.84、106.78，未乘 1e6），之后是差分×1e6。
    /// 官方解压：coors[i] = coors[i-2] + coors[i] / 1000000。
    /// 之前把前两个也除以 1e6，坐标变成 (0.00003, 0.0001)，路线画到了赤道大西洋。
    static func decodeTencentPolyline(_ raw: [NSNumber]) -> [CLLocationCoordinate2D] {
        guard raw.count >= 2 else { return [] }
        var values = raw.map { $0.doubleValue }
        for index in 2..<values.count {
            values[index] = values[index - 2] + values[index] / 1_000_000
        }
        var coordinates: [CLLocationCoordinate2D] = []
        var index = 0
        while index + 1 < values.count {
            let coordinate = CLLocationCoordinate2D(latitude: values[index],
                                                    longitude: values[index + 1])
            if CLLocationCoordinate2DIsValid(coordinate) {
                coordinates.append(coordinate)
            }
            index += 2
        }
        return coordinates
    }

    private func routeAmap(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D,
                           mode: TravelMode, preferences: RoutePreferences) async throws -> RouteInfo {
        let key = try requireKey()
        let path = mode == .driving ? "driving" : "walking"
        var strategy = ""
        if mode == .driving {
            // 高德 strategy：0速度 1费用 3不走高速 4躲避拥堵 6不走高速+少收费
            // 7躲避拥堵+不走高速 8躲避拥堵+不走高速+少收费 9躲避拥堵+少收费
            let code: Int
            switch (preferences.avoidCongestion, preferences.avoidHighway, preferences.leastFee) {
            case (true, true, true): code = 8
            case (true, true, false): code = 7
            case (true, false, true): code = 9
            case (true, false, false): code = 4
            case (false, true, true): code = 6
            case (false, true, false): code = 3
            case (false, false, true): code = 1
            case (false, false, false): code = 0
            }
            strategy = "&strategy=\(code)"
        }
        let url = "https://restapi.amap.com/v3/direction/\(path)?key=\(key)&origin=\(from.longitude),\(from.latitude)&destination=\(to.longitude),\(to.latitude)\(strategy)"
        let json = try await getJSON(url)
        guard (json["status"] as? String) == "1",
              let route = json["route"] as? [String: Any],
              let paths = route["paths"] as? [[String: Any]],
              let first = paths.first else {
            throw MapServiceError.api("高德路线失败：\(json["info"] as? String ?? "未知错误")")
        }
        let distance = Double(first["distance"] as? String ?? "") ?? 0
        let duration = Double(first["duration"] as? String ?? "") ?? 0 // 秒
        let stepsRows = first["steps"] as? [[String: Any]] ?? []
        var polyline: [CLLocationCoordinate2D] = []
        var steps: [RouteStep] = []
        for step in stepsRows {
            var stepPoints: [CLLocationCoordinate2D] = []
            if let line = step["polyline"] as? String {
                // 高德点串格式：经度,纬度;经度,纬度（经度在前，和腾讯相反）
                for pair in line.split(separator: ";") {
                    let parts = pair.split(separator: ",")
                    if parts.count == 2, let lng = Double(parts[0]), let lat = Double(parts[1]) {
                        let coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lng)
                        if CLLocationCoordinate2DIsValid(coordinate) {
                            stepPoints.append(coordinate)
                        }
                    }
                }
            }
            polyline.append(contentsOf: stepPoints)
            if let instruction = step["instruction"] as? String {
                steps.append(RouteStep(instruction: instruction,
                                       distanceMeters: Double(step["distance"] as? String ?? "") ?? 0,
                                       endCoordinate: stepPoints.last))
            }
        }
        return RouteInfo(distanceMeters: distance,
                         durationSeconds: duration,
                         polyline: polyline.isEmpty ? [from, to] : polyline,
                         steps: steps)
    }
}
