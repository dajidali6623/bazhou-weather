import SwiftUI
import MapKit
import CoreLocation
import AVFoundation
import UIKit

// MARK: - 定位

final class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var coordinate: CLLocationCoordinate2D?
    @Published var heading: Double = -1
    @Published var denied = false
    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
    }

    func request() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            denied = true
        default:
            manager.requestLocation()
        }
    }

    /// 导航时持续定位（后台也报位置，Info.plist 已声明 location 后台模式）。
    func startContinuous() {
        manager.distanceFilter = kCLDistanceFilterNone
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.allowsBackgroundLocationUpdates = true
        manager.pausesLocationUpdatesAutomatically = false
        manager.startUpdatingLocation()
        manager.startUpdatingHeading()
    }

    func stopContinuous() {
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
        manager.allowsBackgroundLocationUpdates = false
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus == .authorizedWhenInUse
            || manager.authorizationStatus == .authorizedAlways {
            manager.requestLocation()
        } else if manager.authorizationStatus == .denied {
            denied = true
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        coordinate = last.coordinate
        if last.course >= 0 { heading = last.course }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        if newHeading.trueHeading >= 0 { heading = newHeading.trueHeading }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

// MARK: - 语音播报（系统优质中文女声）

final class VoiceGuide: ObservableObject {
    @Published var muted = false
    var enabled = true
    var volume: Float = 1.0
    private let synthesizer = AVSpeechSynthesizer()

    /// 挑系统里最好的中文女声：优先 Premium / Enhanced 质量，
    /// 其次婷婷等女声名字，最后普通 zh-CN。
    private var bestVoice: AVSpeechSynthesisVoice? {
        let chinese = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("zh-CN") || $0.language == "zh_Hans_CN" }
        guard !chinese.isEmpty else { return AVSpeechSynthesisVoice(language: "zh-CN") }
        func score(_ voice: AVSpeechSynthesisVoice) -> Int {
            var value = voice.quality.rawValue * 100
            let name = voice.name.lowercased()
            if name.contains("ting") || voice.name.contains("婷婷") { value += 50 }
            if name.contains("meijia") || voice.name.contains("美嘉") { value += 40 }
            if name.contains("premium") { value += 30 }
            if name.contains("enhanced") { value += 20 }
            return value
        }
        return chinese.max { score($0) < score($1) }
    }

    func speak(_ text: String) {
        guard enabled, !muted, !text.isEmpty else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers])
        try? session.setActive(true)
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = bestVoice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.02
        utterance.pitchMultiplier = 1.05
        utterance.volume = max(0, min(volume, 1))
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }
}

// MARK: - 对应数据源底图（腾讯 / 高德瓦片，替换苹果底图）

enum TileKind {
    case base          // 标准底图 / 卫星底图
    case labelOverlay  // 卫星图上的路网注记
    case traffic       // 实时路况
}

final class ProviderTileOverlay: MKTileOverlay {
    let provider: MapProvider
    let style: MapStyleOption
    let kind: TileKind

    private static let cache = NSCache<NSString, NSData>()
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 12
        config.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: config)
    }()

    init(provider: MapProvider, style: MapStyleOption, kind: TileKind) {
        self.provider = provider
        self.style = style
        self.kind = kind
        super.init(urlTemplate: nil)
        canReplaceMapContent = kind == .base
        tileSize = CGSize(width: 256, height: 256)
        minimumZ = 3
        maximumZ = provider == .tencent ? 18 : 19
    }

    /// 同一瓦片的候选地址（不同子域名），一个失败自动换下一个。
    /// 底图严格跟随所选数据源：选腾讯只请求腾讯瓦片，选高德只请求高德瓦片。
    private func candidateURLs(forTilePath path: MKTileOverlayPath) -> [URL] {
        let z = path.z, x = path.x, y = path.y
        let reverseY = (1 << z) - 1 - y // 腾讯瓦片 y 轴是 TMS 方向，要翻转
        if kind == .traffic {
            // 实时路况只有高德有瓦片层；腾讯模式下不叠高德层（见 updateUIView）
            let stamp = Int(Date().timeIntervalSince1970 / 60)
            return [URL(string: "https://tm.amap.com/trafficengine/mapabc/traffictile?v=1.0&t=1&x=\(x)&y=\(y)&z=\(z)&t=\(stamp)")!]
        }
        switch (provider, style, kind) {
        case (.amap, .standard, _):
            return (0..<4).map { offset in
                let host = 1 + (x + y + offset) % 4
                return URL(string: "https://webrd0\(host).is.autonavi.com/appmaptile?lang=zh_cn&size=1&scale=1&style=7&x=\(x)&y=\(y)&z=\(z)")!
            }
        case (.amap, .satellite, .base):
            return (0..<4).map { offset in
                let host = 1 + (x + y + offset) % 4
                return URL(string: "https://webst0\(host).is.autonavi.com/appmaptile?style=6&x=\(x)&y=\(y)&z=\(z)")!
            }
        case (.amap, .satellite, .labelOverlay):
            return (0..<4).map { offset in
                let host = 1 + (x + y + offset) % 4
                return URL(string: "https://webst0\(host).is.autonavi.com/appmaptile?style=8&x=\(x)&y=\(y)&z=\(z)")!
            }
        case (.tencent, .standard, _):
            return (0..<4).map { offset in
                let host = (x + y + offset) % 4
                return URL(string: "https://rt\(host).map.gtimg.com/tile?z=\(z)&x=\(x)&y=\(reverseY)&type=vector&styleid=3")!
            }
        case (.tencent, .satellite, .base):
            return (0..<4).map { offset in
                let host = (x + y + offset) % 4
                return URL(string: "https://p\(host).map.gtimg.com/sateTiles/\(z)/\(x >> 4)/\(reverseY >> 4)/\(x)_\(reverseY).jpg")!
            }
        case (.tencent, .satellite, .labelOverlay):
            return (0..<4).map { offset in
                let host = (x + y + offset) % 4
                return URL(string: "https://rt\(host).map.gtimg.com/tile?z=\(z)&x=\(x)&y=\(reverseY)&styleid=2")!
            }
        case (_, _, .traffic):
            return []
        }
    }

    override func url(forTilePath path: MKTileOverlayPath) -> URL {
        candidateURLs(forTilePath: path).first
            ?? URL(string: "https://webrd01.is.autonavi.com/appmaptile?style=7&x=0&y=0&z=3")!
    }

    /// 自己请求瓦片（带浏览器 UA / Referer、换子域名重试、校验是图片），
    /// 不走 MapKit 默认加载——默认加载在真机上整屏网格空白。
    override func loadTile(at path: MKTileOverlayPath,
                           result: @escaping (Data?, Error?) -> Void) {
        let urls = candidateURLs(forTilePath: path)
        guard let first = urls.first else {
            result(nil, URLError(.badURL))
            return
        }
        let cacheKey = first.absoluteString as NSString
        if kind != .traffic, let cached = Self.cache.object(forKey: cacheKey) {
            result(cached as Data, nil)
            return
        }
        func attempt(_ index: Int) {
            guard index < urls.count else {
                result(nil, URLError(.cannotLoadFromNetwork))
                return
            }
            var request = URLRequest(url: urls[index])
            request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
                             forHTTPHeaderField: "User-Agent")
            request.setValue(provider == .tencent ? "https://map.qq.com/" : "https://www.amap.com/",
                             forHTTPHeaderField: "Referer")
            Self.session.dataTask(with: request) { data, response, _ in
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 200, let data, !data.isEmpty, UIImage(data: data) != nil {
                    if self.kind != .traffic {
                        Self.cache.setObject(data as NSData, forKey: cacheKey)
                    }
                    result(data, nil)
                } else {
                    attempt(index + 1)
                }
            }.resume()
        }
        attempt(0)
    }
}

struct ProviderMapView: UIViewRepresentable {
    let provider: MapProvider
    let mapStyle: MapStyleOption
    let showTraffic: Bool
    let selected: PlaceItem?
    let polyline: [CLLocationCoordinate2D]
    let targetRegion: MKCoordinateRegion
    let regionToken: Int
    let navigating: Bool
    let followCoordinate: CLLocationCoordinate2D?
    let followHeading: Double
    let followDistance: Double

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView()
        mapView.delegate = context.coordinator
        mapView.showsUserLocation = true
        mapView.showsCompass = true
        mapView.showsScale = true
        mapView.isRotateEnabled = true
        mapView.setRegion(targetRegion, animated: false)
        context.coordinator.lastRegionToken = regionToken
        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        let coordinator = context.coordinator

        // 底图跟随数据源 / 地图类型 / 路况切换
        let tileConfig = "\(provider.rawValue)-\(mapStyle.rawValue)-\(showTraffic)"
        if coordinator.tileConfig != tileConfig {
            coordinator.tileConfig = tileConfig
            for old in coordinator.tileOverlays { mapView.removeOverlay(old) }
            coordinator.tileOverlays = []
            var kinds: [TileKind] = [.base]
            if mapStyle == .satellite { kinds.append(.labelOverlay) }
            // 路况瓦片只有高德有；选腾讯时不叠高德层，底图严格跟随数据源
            if showTraffic, provider == .amap { kinds.append(.traffic) }
            for kind in kinds {
                let tile = ProviderTileOverlay(provider: provider, style: mapStyle, kind: kind)
                coordinator.tileOverlays.append(tile)
                mapView.addOverlay(tile, level: kind == .base ? .aboveRoads : .aboveLabels)
            }
            coordinator.polylineKey = "" // 强制路线重画到新底图之上
        }

        // 路线
        let key = polyline.map { "\($0.latitude),\($0.longitude)" }.joined(separator: ";")
        if coordinator.polylineKey != key {
            coordinator.polylineKey = key
            if let old = coordinator.polylineOverlay { mapView.removeOverlay(old) }
            coordinator.polylineOverlay = nil
            if polyline.count > 1 {
                let line = MKPolyline(coordinates: polyline, count: polyline.count)
                coordinator.polylineOverlay = line
                mapView.addOverlay(line, level: .aboveLabels)
            }
        }

        // 目的地标记
        if coordinator.selectedID != selected?.id {
            coordinator.selectedID = selected?.id
            if let old = coordinator.annotation { mapView.removeAnnotation(old) }
            coordinator.annotation = nil
            if let selected {
                let annotation = MKPointAnnotation()
                annotation.coordinate = selected.coordinate
                annotation.title = selected.name
                coordinator.annotation = annotation
                mapView.addAnnotation(annotation)
            }
        }

        // 程序化移动视角
        if coordinator.lastRegionToken != regionToken {
            coordinator.lastRegionToken = regionToken
            if !navigating {
                mapView.setRegion(targetRegion, animated: true)
            }
        }

        // 导航跟随：用系统 followWithHeading，定位箭头跟着人走、地图跟着转。
        // 之前手动 setCamera 在定位更新时经常被 SwiftUI 刷新吞掉，看起来不走。
        if navigating {
            if !coordinator.isTracking {
                coordinator.isTracking = true
                if let followCoordinate {
                    let camera = MKMapCamera(lookingAtCenter: followCoordinate,
                                             fromDistance: followDistance,
                                             pitch: 45,
                                             heading: followHeading >= 0 ? followHeading : 0)
                    mapView.setCamera(camera, animated: false)
                }
                mapView.userTrackingMode = .followWithHeading
            }
        } else if coordinator.isTracking {
            coordinator.isTracking = false
            mapView.userTrackingMode = .none
        }
        coordinator.lastFollow = followCoordinate
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var tileConfig = ""
        var tileOverlays: [ProviderTileOverlay] = []
        var polylineOverlay: MKPolyline?
        var polylineKey = ""
        var annotation: MKPointAnnotation?
        var selectedID: String?
        var lastRegionToken = -1
        var lastFollow: CLLocationCoordinate2D?
        var isTracking = false

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tile = overlay as? MKTileOverlay {
                return MKTileOverlayRenderer(tileOverlay: tile)
            }
            if let line = overlay as? MKPolyline {
                let renderer = MKPolylineRenderer(polyline: line)
                renderer.strokeColor = .systemBlue
                renderer.lineWidth = 6
                renderer.lineCap = .round
                renderer.lineJoin = .round
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if annotation is MKUserLocation { return nil }
            let identifier = "destination"
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier)
                as? MKMarkerAnnotationView
                ?? MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: identifier)
            view.annotation = annotation
            view.markerTintColor = .systemRed
            view.glyphImage = UIImage(systemName: "mappin")
            view.canShowCallout = true
            return view
        }
    }
}

// MARK: - 主界面

struct ContentView: View {
    @StateObject private var location = LocationManager()
    @StateObject private var voice = VoiceGuide()
    @AppStorage("mapProvider") private var providerRaw = MapProvider.tencent.rawValue
    @AppStorage("tencentKey") private var tencentKey = ""
    @AppStorage("amapKey") private var amapKey = ""
    @AppStorage("voiceEnabled") private var voiceEnabled = true
    @AppStorage("voiceVolume") private var voiceVolume = 1.0
    @AppStorage("appearance") private var appearanceRaw = AppearanceOption.system.rawValue
    @AppStorage("mapStyle") private var mapStyleRaw = MapStyleOption.standard.rawValue
    @AppStorage("showTraffic") private var showTraffic = false
    @AppStorage("avoidHighway") private var avoidHighway = false
    @AppStorage("avoidCongestion") private var avoidCongestion = false
    @AppStorage("leastFee") private var leastFee = false

    // 巴州区城区默认中心
    @State private var targetRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 31.84, longitude: 106.78),
        span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05))
    @State private var regionToken = 0
    @State private var keyword = ""
    @State private var suggestions: [PlaceItem] = []
    @State private var suggestionTask: Task<Void, Never>?
    @State private var results: [PlaceItem] = []
    @State private var selected: PlaceItem?
    @State private var route: RouteInfo?
    @State private var mode: TravelMode = .driving
    @State private var busy = false
    @State private var message: String?
    @State private var showSettings = false
    @State private var showSteps = false
    @FocusState private var searchFocused: Bool

    // 导航状态
    @State private var hasCenteredOnce = false
    @State private var navigating = false
    @State private var navStepIndex = 0
    @State private var preAnnounced = false
    @State private var lastHandledCoordinate: CLLocationCoordinate2D?

    private var provider: MapProvider { MapProvider(rawValue: providerRaw) ?? .tencent }
    private var mapStyle: MapStyleOption { MapStyleOption(rawValue: mapStyleRaw) ?? .standard }
    private var preferences: RoutePreferences {
        RoutePreferences(avoidHighway: avoidHighway,
                         avoidCongestion: avoidCongestion,
                         leastFee: leastFee)
    }
    private var colorScheme: ColorScheme? {
        switch AppearanceOption(rawValue: appearanceRaw) ?? .system {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
    private var service: MapService {
        MapService(provider: provider, tencentKey: tencentKey, amapKey: amapKey)
    }
    private var currentKeyEmpty: Bool {
        (provider == .tencent ? tencentKey : amapKey)
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    private var currentStep: RouteStep? {
        guard let route, route.steps.indices.contains(navStepIndex) else { return nil }
        return route.steps[navStepIndex]
    }

    var body: some View {
        ZStack(alignment: .top) {
            ProviderMapView(provider: provider,
                            mapStyle: mapStyle,
                            showTraffic: showTraffic,
                            selected: selected,
                            polyline: route?.polyline ?? [],
                            targetRegion: targetRegion,
                            regionToken: regionToken,
                            navigating: navigating,
                            followCoordinate: location.coordinate,
                            followHeading: location.heading,
                            followDistance: mode == .driving ? 900 : 450)
                .ignoresSafeArea()

            // 来源标识跟随所选数据源（右下角苹果自带的高德字样是系统归属，不代表当前底图）
            VStack {
                Spacer()
                HStack {
                    Text(provider == .tencent ? "腾讯地图" : "高德地图")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(.ultraThinMaterial, in: Capsule())
                    Spacer()
                }
            }
            .padding(.leading, 14)
            .padding(.bottom, 86)

            VStack(spacing: 10) {
                if navigating {
                    navigationBanner
                } else {
                    searchBar
                    if searchFocused, !suggestions.isEmpty {
                        suggestionList
                    } else if selected == nil, route == nil {
                        categoryChips
                    }
                    if currentKeyEmpty {
                        Button { showSettings = true } label: {
                            Label("先填\(provider.rawValue) Key 才能搜地点和规划路线，点这里去设置",
                                  systemImage: "key.fill")
                                .font(.footnote)
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(.orange.opacity(0.92), in: Capsule())
                                .foregroundStyle(.white)
                        }
                    }
                }
                Spacer()
                HStack {
                    Spacer()
                    VStack(spacing: 10) {
                        Menu {
                            Picker("地图类型", selection: $mapStyleRaw) {
                                ForEach(MapStyleOption.allCases) { item in
                                    Text(item.rawValue).tag(item.rawValue)
                                }
                            }
                            Toggle("实时路况", isOn: $showTraffic)
                        } label: {
                            Image(systemName: "square.3.layers.3d")
                                .frame(width: 44, height: 44)
                                .glassCircle()
                        }
                        Button { showTraffic.toggle() } label: {
                            Image(systemName: showTraffic ? "car.2.fill" : "car.2")
                                .frame(width: 44, height: 44)
                                .foregroundStyle(showTraffic ? .green : .primary)
                                .glassCircle()
                        }
                    }
                }
                bottomCard
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 18)
        }
        .preferredColorScheme(colorScheme)
        .onAppear {
            location.request()
            syncVoiceSettings()
        }
        .onChange(of: voiceEnabled) { _, _ in syncVoiceSettings() }
        .onChange(of: voiceVolume) { _, _ in syncVoiceSettings() }
        .onChange(of: keyword) { _, newValue in scheduleSuggestions(newValue) }
        .onChange(of: location.coordinate?.latitude) { _, _ in handleLocationUpdate() }
        .onChange(of: location.coordinate?.longitude) { _, _ in handleLocationUpdate() }
        .onChange(of: providerRaw) { _, _ in
            // 换数据源：底图自动切换，旧路线作废重新规划
            stopNavigation(speak: false)
            route = nil
        }
        .sheet(isPresented: $showSettings) { settingsSheet }
        .sheet(isPresented: $showSteps) { stepsSheet }
        .alert("提示", isPresented: Binding(get: { message != nil },
                                           set: { if !$0 { message = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    // MARK: - 顶部搜索 / 导航横幅

    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜地点，比如：巴中市中心医院", text: $keyword)
                    .submitLabel(.search)
                    .focused($searchFocused)
                    .onSubmit { Task { await search() } }
                if busy { ProgressView() }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .glassCapsule()

            Button {
                location.request()
                if let coordinate = location.coordinate { moveCamera(to: coordinate, span: 0.02) }
                if location.denied { message = "定位被拒绝了，去系统设置里给巴州地图开定位。" }
            } label: {
                Image(systemName: "location.fill")
                    .frame(width: 44, height: 44)
                    .glassCircle()
            }

            Button { showSettings = true } label: {
                Image(systemName: "gearshape.fill")
                    .frame(width: 44, height: 44)
                    .glassCircle()
            }
        }
    }

    private var suggestionList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(suggestions.prefix(8)) { place in
                Button {
                    keyword = place.name
                    suggestions = []
                    select(place)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "mappin.circle.fill")
                            .foregroundStyle(.red)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(place.name).foregroundStyle(.primary).lineLimit(1)
                            if !place.address.isEmpty {
                                Text(place.address)
                                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer()
                    }
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                if place.id != suggestions.prefix(8).last?.id { Divider() }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .glassCard()
    }

    private var categoryChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach([("加油站", "fuelpump.fill"), ("停车场", "parkingsign"),
                         ("充电站", "bolt.car.fill"), ("美食", "fork.knife"),
                         ("酒店", "bed.double.fill"), ("厕所", "figure.stand"),
                         ("医院", "cross.case.fill"), ("超市", "cart.fill")],
                        id: \.0) { name, icon in
                    Button {
                        keyword = name
                        suggestions = []
                        Task { await search() }
                    } label: {
                        Label(name, systemImage: icon)
                            .font(.subheadline)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .glassCapsule()
                    }
                    .foregroundStyle(.primary)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func syncVoiceSettings() {
        voice.enabled = voiceEnabled
        voice.volume = Float(voiceVolume)
        if !voiceEnabled { voice.stop() }
    }

    private func scheduleSuggestions(_ text: String) {
        suggestionTask?.cancel()
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard searchFocused, !navigating, query.count >= 1, !currentKeyEmpty else {
            if query.isEmpty { suggestions = [] }
            return
        }
        suggestionTask = Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            do {
                let found = try await service.suggest(keyword: query)
                guard !Task.isCancelled, keyword.trimmingCharacters(in: .whitespaces) == query else { return }
                suggestions = found
            } catch {
                // 联想接口不可用时退回普通搜索
                if let found = try? await service.search(keyword: query, center: location.coordinate),
                   !Task.isCancelled {
                    suggestions = found
                }
            }
        }
    }

    private var navigationBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: mode == .driving
                      ? "arrow.triangle.turn.up.right.diamond.fill" : "figure.walk")
                    .font(.title2)
                    .foregroundStyle(.green)
                Text(currentStep?.instruction ?? "沿路线前往\(selected?.name ?? "目的地")")
                    .font(.title3.bold())
                    .lineLimit(3)
                Spacer()
            }
            Text(remainingText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button {
                    voiceEnabled.toggle()
                } label: {
                    Label(voiceEnabled ? "语音开" : "已静音",
                          systemImage: voiceEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                }
                .buttonStyle(.bordered)
                Button {
                    if let step = currentStep { voice.speak(step.instruction) }
                } label: {
                    Label("重复播报", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.bordered)
                Spacer()
                Button(role: .destructive) { stopNavigation(speak: true) } label: {
                    Text("结束导航").bold()
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
        }
        .cardStyle()
    }

    private var remainingMeters: Double {
        guard let route else { return 0 }
        var total = route.steps.dropFirst(navStepIndex + 1).reduce(0) { $0 + $1.distanceMeters }
        if let end = currentStep?.endCoordinate, let here = location.coordinate {
            total += CLLocation(latitude: here.latitude, longitude: here.longitude)
                .distance(from: CLLocation(latitude: end.latitude, longitude: end.longitude))
        } else if let step = currentStep {
            total += step.distanceMeters
        }
        return total > 0 ? total : route.distanceMeters
    }

    private var remainingText: String {
        let meters = remainingMeters
        let distance = meters >= 1000
            ? String(format: "剩余 %.1f 公里", meters / 1000)
            : "剩余 \(Int(meters)) 米"
        guard let route, route.distanceMeters > 0 else { return distance }
        let seconds = route.durationSeconds * min(meters / route.distanceMeters, 1)
        let minutes = max(Int((seconds / 60).rounded()), 1)
        return "\(distance) · 约 \(minutes) 分钟到达"
    }

    // MARK: - 底部卡片

    @ViewBuilder
    private var bottomCard: some View {
        if navigating, let selected {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("前往 \(selected.name)").font(.headline).lineLimit(1)
                    Text(remainingText).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                if !routeStepsEmpty {
                    Button { showSteps = true } label: {
                        Label("步骤", systemImage: "list.bullet")
                    }
                    .buttonStyle(.bordered)
                }
            }
            .cardStyle()
        } else if let route, let selected {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(selected.name).font(.headline).lineLimit(1)
                        Text("\(mode.rawValue) · \(route.distanceText) · 约 \(route.durationText)")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("结束") { self.route = nil }
                        .buttonStyle(.bordered)
                }
                modePicker { Task { await planRoute() } }
                Button { startNavigation() } label: {
                    Label("开始导航（语音播报）", systemImage: "location.north.line.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(.green)
                if !route.steps.isEmpty {
                    Button { showSteps = true } label: {
                        Label("看路线步骤（\(route.steps.count) 步）", systemImage: "list.bullet")
                    }
                }
            }
            .cardStyle()
        } else if let selected {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(selected.name).font(.headline)
                        if !selected.address.isEmpty {
                            Text(selected.address).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button { self.selected = nil } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                }
                modePicker { Task { await planRoute() } }
                Button {
                    Task { await planRoute() }
                } label: {
                    if busy {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Label("到这里去", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(busy)
            }
            .cardStyle()
        } else if !results.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("搜索结果").font(.headline)
                    Spacer()
                    Button("清除") { results = [] }.font(.subheadline)
                }
                .padding(.bottom, 6)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(results) { place in
                            Button { select(place) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(place.name).foregroundStyle(.primary)
                                    if !place.address.isEmpty {
                                        Text(place.address)
                                            .font(.footnote).foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                            }
                            Divider()
                        }
                    }
                }
                .frame(maxHeight: 280)
            }
            .cardStyle()
        }
    }

    private var routeStepsEmpty: Bool { route?.steps.isEmpty ?? true }

    private func modePicker(onChange: @escaping () -> Void) -> some View {
        Picker("出行方式", selection: $mode) {
            ForEach(TravelMode.allCases) { item in
                Label(item.rawValue, systemImage: item.icon).tag(item)
            }
        }
        .pickerStyle(.segmented)
        .onChange(of: mode) { _, _ in if route != nil { onChange() } }
    }

    // MARK: - 设置 / 步骤

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                Section("语音导航") {
                    Toggle("语音播报", isOn: $voiceEnabled)
                    HStack {
                        Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                        Slider(value: $voiceVolume, in: 0...1)
                        Text("\(Int(voiceVolume * 100))%")
                            .font(.footnote).foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                    Button("试听语音") {
                        syncVoiceSettings()
                        voice.speak("开始导航，前往巴中市中心医院，全程六点三公里，大约十四分钟。前方三百米，右转。")
                    }
                }
                Section("外观") {
                    Picker("深色模式", selection: $appearanceRaw) {
                        ForEach(AppearanceOption.allCases) { item in
                            Text(item.rawValue).tag(item.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Section("地图") {
                    Picker("地图类型", selection: $mapStyleRaw) {
                        ForEach(MapStyleOption.allCases) { item in
                            Text(item.rawValue).tag(item.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    Toggle("实时路况", isOn: $showTraffic)
                }
                Section("路线偏好（驾车）") {
                    Toggle("避开高速", isOn: $avoidHighway)
                    Toggle("躲避拥堵", isOn: $avoidCongestion)
                    Toggle("少收费", isOn: $leastFee)
                    Text("改完偏好后重新规划路线生效。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("数据源（底图和路线都用这家）") {
                    Picker("用哪家", selection: $providerRaw) {
                        ForEach(MapProvider.allCases) { item in
                            Text(item.rawValue).tag(item.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Section("腾讯位置 Key") {
                    TextField("粘贴腾讯 WebService Key", text: $tencentKey, axis: .vertical)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section("高德 Key") {
                    TextField("粘贴高德 Web 服务 Key", text: $amapKey, axis: .vertical)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section {
                    Text("Key 只存在这台手机上。底图、搜地点和路线规划都用上面选的那家（腾讯/高德），不用苹果底图。语音导航用系统优质中文女声播报。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
            .toolbar {
                Button("完成") { showSettings = false }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var stepsSheet: some View {
        NavigationStack {
            List(Array((route?.steps ?? []).enumerated()), id: \.offset) { index, step in
                HStack(alignment: .top, spacing: 10) {
                    Text("\(index + 1)")
                        .font(.footnote.bold())
                        .frame(width: 24, height: 24)
                        .background(index == navStepIndex && navigating
                                    ? .green.opacity(0.3) : .blue.opacity(0.15),
                                    in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.instruction)
                        if step.distanceMeters > 0 {
                            Text(step.distanceMeters >= 1000
                                 ? String(format: "%.1f 公里", step.distanceMeters / 1000)
                                 : "\(Int(step.distanceMeters)) 米")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("路线步骤")
            .toolbar {
                Button("完成") { showSteps = false }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - 导航

    private func startNavigation() {
        guard let route, let selected else { return }
        navigating = true
        navStepIndex = 0
        preAnnounced = false
        lastHandledCoordinate = nil
        location.startContinuous()
        UIApplication.shared.isIdleTimerDisabled = true
        var opening = "开始导航，前往\(selected.name)，全程\(route.distanceText)，大约\(route.durationText)。"
        if let first = route.steps.first {
            opening += first.instruction
        }
        voice.speak(opening)
    }

    private func stopNavigation(speak: Bool) {
        guard navigating else { return }
        navigating = false
        location.stopContinuous()
        UIApplication.shared.isIdleTimerDisabled = false
        if speak {
            voice.speak("导航已结束。")
        } else {
            voice.stop()
        }
        if let route { fitRoute(route.polyline) }
    }

    private func handleLocationUpdate() {
        guard let coordinate = location.coordinate else { return }
        if !navigating {
            // 只在第一次定位时居中一次；每次定位都 setRegion 会让瓦片反复重载、整屏网格
            if !hasCenteredOnce, selected == nil, route == nil {
                hasCenteredOnce = true
                moveCamera(to: coordinate, span: 0.03)
            }
            return
        }
        // 同一位置 latitude/longitude 两个 onChange 会各触发一次，去重
        if let last = lastHandledCoordinate,
           CLLocation(latitude: last.latitude, longitude: last.longitude)
               .distance(from: CLLocation(latitude: coordinate.latitude,
                                          longitude: coordinate.longitude)) < 2 {
            return
        }
        lastHandledCoordinate = coordinate
        guard let route, let selected else { return }
        let here = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)

        // 到达目的地
        let toDestination = here.distance(
            from: CLLocation(latitude: selected.latitude, longitude: selected.longitude))
        if toDestination < (mode == .driving ? 60 : 35) {
            voice.speak("已到达\(selected.name)附近，导航结束。")
            navigating = false
            location.stopContinuous()
            UIApplication.shared.isIdleTimerDisabled = false
            return
        }

        guard let step = currentStep, let end = step.endCoordinate else { return }
        let toStepEnd = here.distance(
            from: CLLocation(latitude: end.latitude, longitude: end.longitude))
        let advanceThreshold = mode == .driving ? 60.0 : 25.0
        let preAnnounceDistance = mode == .driving ? 300.0 : 120.0

        if toStepEnd < advanceThreshold {
            // 走完这一步，播下一步
            if navStepIndex + 1 < route.steps.count {
                navStepIndex += 1
                preAnnounced = false
                if let next = currentStep {
                    voice.speak(next.instruction)
                }
            } else {
                voice.speak("即将到达\(selected.name)。")
                navStepIndex = route.steps.count // 避免重复播
            }
        } else if !preAnnounced, toStepEnd < preAnnounceDistance,
                  navStepIndex + 1 < route.steps.count {
            preAnnounced = true
            let next = route.steps[navStepIndex + 1]
            voice.speak("前方\(Int(toStepEnd))米，\(next.instruction)")
        }
    }

    // MARK: - 动作

    private func moveCamera(to coordinate: CLLocationCoordinate2D, span: Double) {
        targetRegion = MKCoordinateRegion(
            center: coordinate,
            span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span))
        regionToken += 1
    }

    private func select(_ place: PlaceItem) {
        selected = place
        route = nil
        results = []
        searchFocused = false
        moveCamera(to: place.coordinate, span: 0.02)
    }

    private func search() async {
        let text = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        searchFocused = false
        suggestions = []
        busy = true
        defer { busy = false }
        do {
            results = try await service.search(keyword: text, center: location.coordinate)
            selected = nil
            route = nil
        } catch {
            message = error.localizedDescription
        }
    }

    private func planRoute() async {
        guard let selected else { return }
        guard let origin = location.coordinate else {
            location.request()
            message = "还没拿到你的位置，点右上角定位按钮再试。"
            return
        }
        busy = true
        defer { busy = false }
        do {
            let planned = try await service.route(from: origin, to: selected.coordinate, mode: mode, preferences: preferences)
            route = planned
            fitRoute(planned.polyline)
        } catch {
            message = error.localizedDescription
        }
    }

    private func fitRoute(_ coordinates: [CLLocationCoordinate2D]) {
        guard coordinates.count > 1 else { return }
        var rect = MKMapRect.null
        for coordinate in coordinates {
            let point = MKMapPoint(coordinate)
            rect = rect.union(MKMapRect(x: point.x, y: point.y, width: 0, height: 0))
        }
        let padded = rect.insetBy(dx: -rect.size.width * 0.25 - 500,
                                  dy: -rect.size.height * 0.25 - 500)
        targetRegion = MKCoordinateRegion(padded)
        regionToken += 1
    }
}

private extension View {
    /// Liquid Glass 玻璃卡片（iOS 26+ 用系统 glassEffect，旧系统退回毛玻璃材质）
    @ViewBuilder
    func glassCard() -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        } else {
            self.background(.regularMaterial,
                            in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
        }
    }

    @ViewBuilder
    func glassCapsule() -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: Capsule())
        } else {
            self.background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
        }
    }

    @ViewBuilder
    func glassCircle() -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: Circle())
        } else {
            self.background(.regularMaterial, in: Circle())
                .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
        }
    }

    func cardStyle() -> some View {
        self
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard()
    }
}
