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
        manager.distanceFilter = 5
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
        guard !muted, !text.isEmpty else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers])
        try? session.setActive(true)
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = bestVoice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.02
        utterance.pitchMultiplier = 1.05
        utterance.volume = 1.0
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }
}

// MARK: - 对应数据源底图（腾讯 / 高德瓦片，替换苹果底图）

final class ProviderTileOverlay: MKTileOverlay {
    let provider: MapProvider

    init(provider: MapProvider) {
        self.provider = provider
        super.init(urlTemplate: nil)
        canReplaceMapContent = true
        tileSize = CGSize(width: 256, height: 256)
        minimumZ = 3
        maximumZ = provider == .tencent ? 18 : 19
    }

    override func url(forTilePath path: MKTileOverlayPath) -> URL {
        let z = path.z, x = path.x, y = path.y
        switch provider {
        case .amap:
            // 高德标准 XYZ 瓦片
            let host = 1 + (x + y) % 4
            return URL(string: "https://webrd0\(host).is.autonavi.com/appmaptile?lang=zh_cn&size=1&scale=1&style=8&x=\(x)&y=\(y)&z=\(z)")!
        case .tencent:
            // 腾讯瓦片 y 轴是 TMS 方向，要翻转
            let host = (x + y) % 4
            let reverseY = (1 << z) - 1 - y
            return URL(string: "https://rt\(host).map.gtimg.com/tile?z=\(z)&x=\(x)&y=\(reverseY)&type=vector&styleid=3")!
        }
    }
}

struct ProviderMapView: UIViewRepresentable {
    let provider: MapProvider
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

        // 底图跟随数据源切换
        if coordinator.provider != provider {
            coordinator.provider = provider
            if let old = coordinator.tileOverlay { mapView.removeOverlay(old) }
            let tile = ProviderTileOverlay(provider: provider)
            coordinator.tileOverlay = tile
            mapView.addOverlay(tile, level: .aboveLabels)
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

        // 导航跟随
        if navigating, let followCoordinate {
            let moved = coordinator.lastFollow.map {
                CLLocation(latitude: $0.latitude, longitude: $0.longitude)
                    .distance(from: CLLocation(latitude: followCoordinate.latitude,
                                               longitude: followCoordinate.longitude))
            } ?? .greatestFiniteMagnitude
            if moved > 5 {
                coordinator.lastFollow = followCoordinate
                let camera = MKMapCamera(lookingAtCenter: followCoordinate,
                                         fromDistance: followDistance,
                                         pitch: 45,
                                         heading: followHeading >= 0 ? followHeading : mapView.camera.heading)
                mapView.setCamera(camera, animated: true)
            }
        } else {
            coordinator.lastFollow = nil
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var provider: MapProvider?
        var tileOverlay: ProviderTileOverlay?
        var polylineOverlay: MKPolyline?
        var polylineKey = ""
        var annotation: MKPointAnnotation?
        var selectedID: String?
        var lastRegionToken = -1
        var lastFollow: CLLocationCoordinate2D?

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

    // 巴州区城区默认中心
    @State private var targetRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 31.84, longitude: 106.78),
        span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05))
    @State private var regionToken = 0
    @State private var keyword = ""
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
    @State private var navigating = false
    @State private var navStepIndex = 0
    @State private var preAnnounced = false
    @State private var lastHandledCoordinate: CLLocationCoordinate2D?

    private var provider: MapProvider { MapProvider(rawValue: providerRaw) ?? .tencent }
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
                            selected: selected,
                            polyline: route?.polyline ?? [],
                            targetRegion: targetRegion,
                            regionToken: regionToken,
                            navigating: navigating,
                            followCoordinate: location.coordinate,
                            followHeading: location.heading,
                            followDistance: mode == .driving ? 900 : 450)
                .ignoresSafeArea()

            VStack(spacing: 10) {
                if navigating {
                    navigationBanner
                } else {
                    searchBar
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
                bottomCard
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 18)
        }
        .onAppear { location.request() }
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
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.12), radius: 8, y: 2)

            Button {
                location.request()
                if let coordinate = location.coordinate { moveCamera(to: coordinate, span: 0.02) }
                if location.denied { message = "定位被拒绝了，去系统设置里给巴州地图开定位。" }
            } label: {
                Image(systemName: "location.fill")
                    .frame(width: 44, height: 44)
                    .background(.regularMaterial, in: Circle())
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
            }

            Button { showSettings = true } label: {
                Image(systemName: "gearshape.fill")
                    .frame(width: 44, height: 44)
                    .background(.regularMaterial, in: Circle())
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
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
                    voice.muted.toggle()
                    if voice.muted { voice.stop() }
                } label: {
                    Label(voice.muted ? "已静音" : "语音开",
                          systemImage: voice.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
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
            if selected == nil, route == nil {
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
            let planned = try await service.route(from: origin, to: selected.coordinate, mode: mode)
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
    func cardStyle() -> some View {
        self
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
    }
}
