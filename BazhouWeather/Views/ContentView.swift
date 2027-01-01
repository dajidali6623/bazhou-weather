import SwiftUI
import UIKit

/// 启动图缓存界面：退出/切后台时截一张当前界面存盘，
/// 下次启动先全屏显示这张图（与上次界面一模一样），数据就绪后淡出。
enum LaunchSnapshotStore {
    private static var url: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("launch-snapshot.png")
    }
    static func load() -> UIImage? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }
    @MainActor static func capture() {
        guard let scene = UIApplication.shared.connectedScenes
                .first(where: { $0.activationState == .foregroundActive })
                as? UIWindowScene,
              let window = scene.windows.first(where: \.isKeyWindow),
              let url else { return }
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
        let image = renderer.image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        if let data = image.pngData() {
            try? data.write(to: url, options: .atomic)
        }
    }
}

/// 主界面（晚霞天气极简模式）：顶部菜单/城市/设置 → 状况词+大温度+
/// 弧形温度条+页码点 → 速览小卡（体感/空气/降水）→ 降水卡（有雨时）→
/// 24 小时预报 → 7 日预报 → 详情双列 → 日出与光影 → 生活指数。
/// 每张卡整卡可点进详情。数据源切换/Key/雾霾判定等逻辑不变，只换界面。
struct ContentView: View {
    @StateObject private var viewModel = WeatherViewModel()
    @StateObject private var cardStore = HomeCardStore()
    @State private var showCitySearch = false
    @State private var showSettings = false
    @State private var appeared = false
    @State private var entranceFinished = false
    @State private var isScrolling = false
    @State private var showSplash = true
    @State private var splashReady = false
    @State private var quickSheet: MetricSheetData?
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(SettingsKeys.appearanceMode)
    private var appearanceModeRaw = AppearanceMode.system.rawValue
    @AppStorage(WanxiaSettingsKeys.topQuickCardEnabled)
    private var topQuickCardEnabled = true
    @AppStorage(WanxiaSettingsKeys.topQuickCardItems)
    private var topQuickCardItemsRaw = "feels,air,precip"

    private var appearanceMode: AppearanceMode {
        AppearanceMode(rawValue: appearanceModeRaw) ?? .system
    }

    /// 是否夜晚模式：跟随 iOS 系统深色（或手动始终深色），不按日出日落。
    private var isNight: Bool {
        appearanceMode.isNight(systemScheme: systemScheme)
    }

    private var isSettled: Bool {
        switch viewModel.state {
        case .loaded, .failed: return true
        case .loading: return false
        }
    }

    private var currentWeatherCode: Int? {
        if case .loaded(let bundle) = viewModel.state {
            return bundle.main.current?.weatherCode
        }
        return viewModel.cachedSnapshot?.weatherCode
    }

    /// 背景场景代码：只跟当前实际状况，未来降水/AQI 高都不提前切。
    private var backgroundWeatherCode: Int? {
        guard case .loaded(let bundle) = viewModel.state else {
            return currentWeatherCode
        }
        let upcoming = Array(viewModel.hourlyPoints(for: bundle).dropFirst())
        let probabilities = Array(viewModel.hourlyPrecipitation(for: bundle).dropFirst())
        return WeatherSceneResolver.effectiveCode(
            currentCode: bundle.main.current?.weatherCode,
            upcomingCodes: upcoming.map(\.weatherCode),
            upcomingProbabilities: probabilities.map { Optional($0.probability) },
            upcomingTemperatures: upcoming.map { Optional($0.temperature) },
            usAQI: bundle.airQuality?.usAQI)
    }

    private var currentIsDay: Bool { !isNight }

    /// 日出/日落时段：当地实际日出日落 ±45 分钟，晴/多云时背景微暖。
    private var backgroundSunPhase: AnimatedWeatherBackground.SunPhase {
        guard !isNight, case .loaded(let bundle) = viewModel.state else { return .day }
        let daily = bundle.main.daily
        let sunrise = (daily?.sunrise?[safe: 0] ?? nil)
            .flatMap { APIDate.parse($0, timeZone: bundle.timeZone) }
        let sunset = (daily?.sunset?[safe: 0] ?? nil)
            .flatMap { APIDate.parse($0, timeZone: bundle.timeZone) }
        let now = Date()
        let window: TimeInterval = 45 * 60
        if let sunrise, abs(now.timeIntervalSince(sunrise)) <= window { return .dawn }
        if let sunset, abs(now.timeIntervalSince(sunset)) <= window { return .dusk }
        return .day
    }

    /// 雾霾背景：只有数据源真报霾（代码 49，bundle.isHaze），AQI 高不切。
    private var backgroundIsHaze: Bool {
        guard case .loaded(let bundle) = viewModel.state else { return false }
        return bundle.isHaze
    }

    var body: some View {
        NavigationStack {
            Group {
                switch viewModel.state {
                case .loading:
                    VStack(spacing: 14) {
                        ProgressView().tint(AppTheme.ink)
                        Text("正在获取天气…")
                            .foregroundStyle(AppTheme.secondaryInk)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .failed(let message):
                    VStack(spacing: 16) {
                        Image(systemName: "cloud.slash")
                            .font(.system(size: 44))
                            .foregroundStyle(AppTheme.secondaryInk)
                        Text("获取天气失败").font(.title3.weight(.semibold))
                        Text(message)
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.secondaryInk)
                            .multilineTextAlignment(.center)
                        HStack(spacing: 12) {
                            Button("重试") {
                                Task { await viewModel.refresh(force: true) }
                            }
                            .buttonStyle(.borderedProminent)
                            Button("城市") { showCitySearch = true }
                                .buttonStyle(.bordered)
                            Button("设置") { showSettings = true }
                                .buttonStyle(.bordered)
                        }
                        .tint(AppTheme.accent)
                    }
                    .foregroundStyle(AppTheme.ink)
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .loaded(let bundle):
                    loadedView(bundle)
                }
            }
            .background {
                AnimatedWeatherBackground(weatherCode: backgroundWeatherCode,
                                          isDay: currentIsDay,
                                          sunPhase: backgroundSunPhase,
                                          isHaze: backgroundIsHaze,
                                          paused: isScrolling,
                                          mode: .backgroundOnly)
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showCitySearch) {
                CityListView(viewModel: viewModel)
                    .environment(\.colorScheme, isNight ? .dark : .light)
                    .environment(\.isNightAppearance, isNight)
                    .preferredColorScheme(isNight ? .dark : .light)
            }
            .sheet(isPresented: $showSettings, onDismiss: {
                Task { await viewModel.refresh(force: true) }
            }) {
                SettingsView(cardStore: cardStore)
                    .environment(\.colorScheme, isNight ? .dark : .light)
                    .environment(\.isNightAppearance, isNight)
                    .preferredColorScheme(isNight ? .dark : .light)
            }
            .overlay {
                if showSplash {
                    if let launchImage = LaunchSnapshotStore.load() {
                        Image(uiImage: launchImage)
                            .resizable()
                            .scaledToFill()
                            .ignoresSafeArea()
                            .transition(.opacity)
                            .zIndex(1)
                    } else {
                        LaunchWeatherView(snapshot: viewModel.cachedSnapshot,
                                          isNight: isNight)
                            .transition(.opacity)
                            .zIndex(1)
                    }
                }
            }
            .task {
                async let minimum: Void = Task.sleep(nanoseconds: 300_000_000)
                await viewModel.start()
                _ = try? await minimum
                splashReady = true
                dismissSplashIfReady()
                // 界面稳定后截一张存盘，下次启动图就是这张缓存界面。
                try? await Task.sleep(nanoseconds: 600_000_000)
                if isSettled { LaunchSnapshotStore.capture() }
            }
            .onChange(of: isSettled) { _, _ in dismissSplashIfReady() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .inactive, isSettled, !showSplash {
                    LaunchSnapshotStore.capture()
                }
                guard phase == .active,
                      case .loaded(let bundle) = viewModel.state,
                      Date().timeIntervalSince(bundle.fetchedAt) > 900
                else { return }
                Task { await viewModel.refresh() }
            }
        }
        .environment(\.colorScheme, isNight ? .dark : .light)
        .environment(\.isNightAppearance, isNight)
        .animation(.easeInOut(duration: 0.4), value: isNight)
    }

    private func dismissSplashIfReady() {
        guard showSplash, splashReady, isSettled else { return }
        withAnimation(.easeOut(duration: 0.45)) { showSplash = false }
    }

    // MARK: 首页顺序（晚霞默认序，保留卡片自定义/长按隐藏）

    /// 晚霞顺序：降水（有雨时，速览下/24h 上）→ 24h → 7 日 →
    /// 详情双列（内含日出光影+生活指数）→ 其余用户开启的卡。
    /// 空气/风/日出/生活独立卡在详情开启时已并入详情区，不重复出现；
    /// 详情关闭时它们按用户顺序照常显示。隐藏的卡不出现。
    /// 降水卡是否显示：只在未来 2 小时真有降雨/降雪时显示。
    /// 无降雨时不摆一张空的 2 小时图，首页直接接速览与逐小时预报；
    /// 2 小时后才下的雨仍在逐小时卡里看得到。
    private func showsRainCard(_ bundle: WeatherBundle) -> Bool {
        guard cardStore.visibleCards.contains(.minuteRain) else { return false }
        let outlook = viewModel.rainOutlook(for: bundle)
        if outlook?.isCurrentlyPrecipitating == true { return true }
        if let minutely = bundle.minutePrecipitation {
            return minutely.hasBucketPrecipitation
        }
        return outlook?.expectsRainWithinTwoHours == true
    }

    private func orderedCards(bundle: WeatherBundle) -> [HomeCard] {
        let visible = cardStore.visibleCards
        var sequence: [HomeCard] = []
        // 降水卡已在速览上方单独渲染，不进此序列。
        if visible.contains(.hourly) { sequence.append(.hourly) }
        if visible.contains(.daily) { sequence.append(.daily) }
        if visible.contains(.details) { sequence.append(.details) }
        let merged: Set<HomeCard> = [.airQuality, .wind, .sun, .lifeIndex]
        for card in visible where !sequence.contains(card) {
            if card == .minuteRain { continue }
            if visible.contains(.details), merged.contains(card) { continue }
            sequence.append(card)
        }
        return sequence
    }

    private func loadedView(_ bundle: WeatherBundle) -> some View {
        VStack(spacing: 0) {
            // 顶栏固定：不随内容滚动（da 定版）。
            headerBar(bundle)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 6)
            ScrollView {
            LazyVStack(spacing: 14) {
                if let notice = viewModel.notice {
                    noticeBanner(notice)
                }
                if !bundle.caiyunConfigured {
                    caiyunTokenBanner
                }
                if bundle.main.current == nil, bundle.main.daily == nil {
                    VStack(spacing: 10) {
                        Text(bundle.place.isCurrentLocation
                             ? (bundle.place.detail ?? bundle.place.name)
                             : bundle.place.name)
                            .font(.system(size: 32))
                            .lineLimit(1)
                        Text("填好数据源 Key 后显示天气")
                            .foregroundStyle(AppTheme.secondaryInk)
                        Button("去设置填写") { showSettings = true }
                            .buttonStyle(.borderedProminent)
                            .tint(AppTheme.accent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
                } else {
                    currentCard(bundle)
                        .cardEntrance(0, appeared: appeared,
                                      enabled: !entranceFinished)
                    // 照晚霞：2 小时降水卡在速览小卡上方。
                    if showsRainCard(bundle) {
                        cardWithMenu(.minuteRain, bundle: bundle)
                            .cardEntrance(1, appeared: appeared,
                                          enabled: !entranceFinished)
                    }
                    Group { if topQuickCardEnabled { quickCards(bundle) } }
                        .cardEntrance(1, appeared: appeared,
                                      enabled: !entranceFinished)
                    ForEach(Array(orderedCards(bundle: bundle).enumerated()),
                            id: \.element) { index, card in
                        cardWithMenu(card, bundle: bundle)
                            .cardEntrance(index + 2, appeared: appeared,
                                          enabled: !entranceFinished)
                    }
                }
                footer(bundle)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 30)
            }
            .refreshable { await viewModel.refresh() }
        }
        .modifier(ScrollPhaseTracker(isScrolling: $isScrolling))
        .simultaneousGesture(citySwipeGesture)
        .overlay(alignment: .top) {
            if viewModel.isRefreshing {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small).tint(AppTheme.ink)
                    Text(viewModel.isShowingCache ? "正在更新…" : "刷新中…")
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(AppTheme.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .glassCapsule()
                .padding(.top, 6)
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: viewModel.isRefreshing)
        // 前景降水层：雪花/雨丝飘在卡片上方，不挡触摸，滚动时暂停。
        .overlay {
            AnimatedWeatherBackground(weatherCode: backgroundWeatherCode,
                                      isDay: currentIsDay,
                                      sunPhase: backgroundSunPhase,
                                      isHaze: backgroundIsHaze,
                                      paused: isScrolling,
                                      mode: .precipitationOnly)
                .allowsHitTesting(false)
        }
        .environment(\.colorScheme, isNight ? .dark : .light)
        .foregroundStyle(AppTheme.ink)
        .metricSheet(item: $quickSheet, isNight: isNight)
        .onAppear {
            appeared = true
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.4))
                entranceFinished = true
            }
        }
    }

    @ViewBuilder
    private func cardView(_ card: HomeCard, bundle: WeatherBundle) -> some View {
        switch card {
        case .modelComparison:
            SmartForecastView(bundle: bundle)
        case .minuteRain:
            MinuteRainView(outlook: viewModel.rainOutlook(for: bundle),
                           minutely: bundle.minutePrecipitation,
                           timeZone: bundle.timeZone)
        case .hourly:
            HourlyChartView(bundle: bundle, viewModel: viewModel)
        case .daily:
            DailyForecastView(bundle: bundle)
        case .airQuality:
            AirQualityView(bundle: bundle)
        case .wind:
            WindCardView(bundle: bundle)
        case .sun:
            SunCardView(bundle: bundle)
        case .lifeIndex:
            LifeIndexView(bundle: bundle)
        case .details:
            // 详情双列 → 日出与光影 → 生活指数（晚霞顺序，一组渲染）
            VStack(spacing: 14) {
                WeatherDetailsView(bundle: bundle, viewModel: viewModel)
                SunCardView(bundle: bundle)
                LifeIndexView(bundle: bundle)
            }
        }
    }

    /// 卡片 + 长按菜单（隐藏 / 打开自定义设置）。
    private func cardWithMenu(_ card: HomeCard,
                              bundle: WeatherBundle) -> some View {
        cardView(card, bundle: bundle)
            .frame(maxWidth: .infinity)
            .contextMenu {
                Button {
                    withAnimation { cardStore.setVisible(false, for: card) }
                } label: {
                    Label("隐藏「\(card.title)」", systemImage: "eye.slash")
                }
                Button {
                    showSettings = true
                } label: {
                    Label("自定义首页卡片", systemImage: "slider.horizontal.3")
                }
            }
    }

    private var caiyunTokenBanner: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "key.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("还没填数据源 Key")
                    .font(.footnote.weight(.semibold))
                Text("当前数据源是\(ForecastService.selectedSource.title)。在设置里填上对应 Key 后才能显示天气，也可以切换彩云/腾讯/高德。")
                    .font(.footnote)
                    .foregroundStyle(AppTheme.secondaryInk)
            }
            Spacer(minLength: 0)
            Button("去填写") { showSettings = true }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(AppTheme.accent)
        }
        .padding(14)
        .glassCard(cornerRadius: 20)
    }

    private func noticeBanner(_ notice: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle.fill").foregroundStyle(.orange)
            Text(notice).font(.footnote).foregroundStyle(AppTheme.ink)
            Spacer()
            Button {
                viewModel.notice = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(AppTheme.tertiaryInk)
            }
            .accessibilityLabel("关闭提示")
        }
        .padding(14)
        .glassCard(cornerRadius: 20)
    }

    /// 边缘左右滑切换城市。
    private var citySwipeGesture: some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { value in
                let width = UIScreen.main.bounds.width
                let startX = value.startLocation.x
                let dx = value.translation.width
                let dy = value.translation.height
                guard abs(dx) > 60, abs(dx) > abs(dy) * 1.8 else { return }
                if startX < 28, dx > 0 {
                    Task { await viewModel.switchCity(offset: -1) }
                } else if startX > width - 28, dx < 0 {
                    Task { await viewModel.switchCity(offset: 1) }
                }
            }
    }

    // MARK: 顶部栏（晚霞式：左菜单圆钮 / 中城市 / 右设置圆钮，无底部栏）

    private func headerBar(_ bundle: WeatherBundle) -> some View {
        ZStack {
            HStack {
                circleButton("list.bullet", label: "城市列表与搜索") {
                    showCitySearch = true
                }
                Spacer()
                circleButton("gearshape", label: "设置") {
                    showSettings = true
                }
            }
            // 中间城市：定位箭头（定位城市时）+ 城市名 + 下拉箭头，
            // 收藏星小钮在城市名旁；点城市名开城市列表，长按回定位。
            HStack(spacing: 5) {
                Button {
                    showCitySearch = true
                } label: {
                    HStack(spacing: 5) {
                        if bundle.place.isCurrentLocation {
                            Image(systemName: "location.fill")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        Text(bundle.place.isCurrentLocation
                             ? (bundle.place.detail ?? bundle.place.name)
                             : bundle.place.name)
                            .font(.system(size: 21, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .minimumScaleFactor(0.75)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(AppTheme.secondaryInk)
                    }
                    .foregroundStyle(AppTheme.ink)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("当前城市 \(bundle.place.name)，点开城市列表")
                .contextMenu {
                    Button {
                        Task { await viewModel.locate() }
                    } label: {
                        Label("回到定位天气", systemImage: "location.fill")
                    }
                }
                Button {
                    viewModel.toggleFavorite(viewModel.place)
                } label: {
                    Image(systemName: viewModel.isFavorite(viewModel.place)
                          ? "star.fill" : "star")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(viewModel.isFavorite(viewModel.place)
                                         ? Color.orange
                                         : AppTheme.tertiaryInk)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("收藏当前城市")
            }
            .frame(maxWidth: 220)
        }
        .frame(height: 52)
    }

    private func circleButton(_ systemImage: String, label: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(AppTheme.ink)
                .frame(width: 50, height: 50)
                .glassCircle(interactive: true)
        }
        .buttonStyle(GlassButtonStyle())
        .accessibilityLabel(label)
    }

    // MARK: 头部（状况词 / 大温度 / 弧形温度条 / 页码点）

    /// 头部状况词（晚霞式短词）：晴→晴朗/晴夜、阴→阴天，其余用原词。
    private func conditionWord(_ bundle: WeatherBundle) -> String {
        if bundle.isHaze { return "雾霾" }
        switch bundle.main.current?.weatherCode {
        case 0, 1: return isNight ? "晴夜" : "晴朗"
        case 3: return "阴天"
        default: return bundle.conditionText
        }
    }

    private func currentCard(_ bundle: WeatherBundle) -> some View {
        let current = bundle.main.current
        let today = bundle.main.daily
        let low = today?.temperatureMin?[safe: 0] ?? nil
        let high = today?.temperatureMax?[safe: 0] ?? nil
        let temp = current?.temperature

        return VStack(spacing: 0) {
            Text(conditionWord(bundle))
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(AppTheme.ink)
                .lineLimit(1)
                .padding(.top, 26)
            // 大温度：数字 + 小号度数上标，-17° 不截断（自动缩字）。
            HStack(alignment: .top, spacing: 1) {
                Text(temp.map { "\(Int($0.rounded()))" } ?? "—")
                    .font(.system(size: 108, weight: .medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("°")
                    .font(.system(size: 44, weight: .medium))
                    .padding(.top, 16)
            }
            .foregroundStyle(AppTheme.ink)
            .contentTransition(.numericText())
            .animation(.spring(response: 0.6, dampingFraction: 0.85),
                       value: temp)
            .padding(.vertical, -8)
            // 弧形温度条横贯全宽（抵消页面横向边距）。
            ArcTempGauge(low: low, high: high, current: temp,
                         feels: current?.apparentTemperature, isNight: isNight)
                .padding(.horizontal, -16)
                .padding(.top, 6)
            cityPageDots
                .padding(.top, 14)
                .padding(.bottom, 4)
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
    }

    /// 多城市页码点（弧下）：定位城市用箭头，其余圆点，当前高亮。
    @ViewBuilder
    private var cityPageDots: some View {
        let sequence = viewModel.citySequence
        if sequence.count > 1 {
            HStack(spacing: 7) {
                ForEach(sequence) { city in
                    let isCurrent = city.favoriteKey
                        == viewModel.place.favoriteKey
                    if city.isCurrentLocation {
                        Image(systemName: "location.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(isCurrent ? AppTheme.ink
                                             : AppTheme.tertiaryInk)
                    } else {
                        Circle()
                            .fill(isCurrent ? AppTheme.ink
                                  : AppTheme.tertiaryInk.opacity(0.6))
                            .frame(width: 7, height: 7)
                    }
                }
            }
        } else {
            Color.clear.frame(height: 7)
        }
    }

    // MARK: 顶部速览小卡（体感 / 空气 US AQI / 降水，整卡可点）

    private func quickCards(_ bundle: WeatherBundle) -> some View {
        let current = bundle.main.current
        let aqi = bundle.airQuality?.usAQI
        let outlook = viewModel.rainOutlook(for: bundle)
        let precipAmount = outlook?.hours.first?.amount
            ?? current?.precipitation ?? 0
        let items = topQuickCardItemsRaw.split(separator: ",")
            .compactMap { QuickCardItem(rawValue: String($0)) }
        let shown = items.isEmpty
            ? [QuickCardItem.feels, .air, .precip] : Array(items.prefix(4))
        return HStack(spacing: 10) {
            ForEach(shown) { item in
                switch item {
                case .feels:
                    quickCard(icon: item.systemImage, label: item.title,
                              value: Format.temp(current?.apparentTemperature),
                              word: WeatherWords.feels(current?.apparentTemperature)) {
                        quickSheet = MetricSheetBuilder.feels(bundle: bundle,
                                                              viewModel: viewModel)
                    }
                case .air:
                    quickCard(icon: item.systemImage, label: item.title,
                              value: aqi.map { "\(Int($0.rounded()))" } ?? "—",
                              word: aqi.map { Format.aqiLevelShort($0) } ?? "暂无") {
                        quickSheet = MetricSheetBuilder.air(bundle: bundle)
                    }
                case .precip:
                    quickCard(icon: item.systemImage, label: item.title,
                              value: String(format: "%.1fmm", precipAmount),
                              word: MetricSheetBuilder.precipWord(bundle: bundle,
                                                                  outlook: outlook)) {
                        quickSheet = MetricSheetBuilder.precip(bundle: bundle,
                                                               viewModel: viewModel)
                    }
                case .wind:
                    quickCard(icon: item.systemImage, label: item.title,
                              value: current?.windSpeed.map {
                                  "\(Int($0.rounded()))km/h" } ?? "—",
                              word: WeatherWords.compassPoint(current?.windDirection) + "风") {
                        quickSheet = MetricSheetBuilder.wind(bundle: bundle)
                    }
                case .humidity:
                    quickCard(icon: item.systemImage, label: item.title,
                              value: current?.humidity.map {
                                  "\(Int($0.rounded()))%" } ?? "—",
                              word: (current?.humidity ?? 0) >= 70 ? "潮湿" : "舒适") {
                        quickSheet = MetricSheetBuilder.humidity(bundle: bundle, viewModel: viewModel)
                    }
                case .uv:
                    quickCard(icon: item.systemImage, label: item.title,
                              value: bundle.main.daily?.uvIndexMax?.first
                                  .flatMap { $0 }.map {
                                      "\(Int($0.rounded()))" } ?? "—",
                              word: "紫外线") {
                        quickSheet = MetricSheetBuilder.uv(bundle: bundle, viewModel: viewModel)
                    }
                case .sun:
                    quickCard(icon: item.systemImage, label: item.title,
                              value: sunTimeText(bundle),
                              word: "日落") {
                        quickSheet = MetricSheetBuilder.sun(bundle: bundle)
                    }
                }
            }
        }
    }

    private func sunTimeText(_ bundle: WeatherBundle) -> String {
        guard let raw = bundle.main.daily?.sunset?.first ?? nil,
              let date = APIDate.parse(raw, timeZone: bundle.timeZone)
        else { return "—" }
        return APIDate.timeLabel(date, timeZone: bundle.timeZone)
    }

    private func quickCard(icon: String, label: String, value: String,
                           word: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                HStack(spacing: 4) {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                    Text(label)
                        .font(.system(size: 14, weight: .medium))
                }
                .foregroundStyle(AppTheme.secondaryInk)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(AppTheme.ink)
                    Text(word)
                        .font(.system(size: 13))
                        .foregroundStyle(AppTheme.secondaryInk)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .monospacedDigit()
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .padding(.horizontal, 6)
            .glassCard(cornerRadius: 20)
            .contentShape(RoundedRectangle(cornerRadius: 20,
                                           style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label) \(value) \(word)，查看详情")
    }

    private func updatedText(_ bundle: WeatherBundle) -> String {
        Calendar.current.isDateInToday(bundle.fetchedAt)
            ? bundle.fetchedAt.formatted(date: .omitted, time: .shortened)
            : bundle.fetchedAt.formatted(date: .abbreviated, time: .shortened)
    }

    private func footer(_ bundle: WeatherBundle) -> some View {
        VStack(spacing: 4) {
            Text("更新于 \(updatedText(bundle)) · 数据来源：\(bundle.dataSourceName)")
            Text("预报仅供参考，重要出行请以当地气象部门发布为准。")
        }
        .font(.caption)
        .foregroundStyle(AppTheme.tertiaryInk)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
    }
}

// MARK: - 弧形温度条（晚霞式）

/// 横贯全宽的浅弧刻度尺：低~高区间蓝灰填充、当前温度圆环标记、
/// 两端低/高温度、弧下居中「体感 X°」、弧上点线。
struct ArcTempGauge: View {
    var low: Double?
    var high: Double?
    var current: Double?
    var feels: Double?
    var isNight: Bool

    var body: some View {
        VStack(spacing: 0) {
            Canvas { context, size in
                draw(context: &context, size: size)
            }
            .frame(height: 86)
            ZStack {
                HStack {
                    Text(Format.temp(low))
                    Spacer()
                    Text(Format.temp(high))
                }
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(AppTheme.secondaryInk)
                .monospacedDigit()
                .padding(.horizontal, 18)
                if let feels {
                    Text("体感 \(Format.temp(feels))")
                        .font(.system(size: 16))
                        .foregroundStyle(AppTheme.secondaryInk)
                        .monospacedDigit()
                        .offset(y: -16)
                }
            }
            .frame(height: 24)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("今日最低 \(Format.temp(low))，最高 \(Format.temp(high))，当前 \(Format.temp(current))，体感 \(Format.temp(feels))")
    }

    /// 刻度域：与小组件同一口径，两侧各外扩半个温差，
    /// 低/高点落在弧约 25%/75%，当前=最高时指针到 75% 处，
    /// 不被保底外扩压回中段。
    private var domain: (min: Double, max: Double) {
        let values = [low, high, current].compactMap { $0 }
        let lo = values.min() ?? 0
        let hi = values.max() ?? lo + 1
        let span = max(hi - lo, 1)
        let pad = span * 0.5
        return (lo - pad, hi + pad)
    }

    private func fraction(_ value: Double) -> Double {
        let d = domain
        return min(max((value - d.min) / (d.max - d.min), 0), 1)
    }

    private func draw(context: inout GraphicsContext, size: CGSize) {
        let width = size.width
        let start = CGPoint(x: -14, y: 78)
        let end = CGPoint(x: width + 14, y: 78)
        let control = CGPoint(x: width / 2, y: -36)
        func point(_ t: Double, lift: CGFloat = 0) -> CGPoint {
            let mt = 1 - t
            return CGPoint(
                x: mt * mt * start.x + 2 * mt * t * control.x + t * t * end.x,
                y: mt * mt * start.y + 2 * mt * t * control.y + t * t * end.y
                    - lift)
        }
        func arcPath(from: Double, to: Double, lift: CGFloat = 0) -> Path {
            var path = Path()
            let steps = 48
            for step in 0...steps {
                let t = from + (to - from) * Double(step) / Double(steps)
                let p = point(t, lift: lift)
                if step == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            return path
        }
        let track = isNight ? Color.white.opacity(0.13)
                            : Color(red: 0.62, green: 0.72, blue: 0.84)
                                .opacity(0.35)
        let fill = isNight ? Color(red: 0.45, green: 0.65, blue: 0.85)
                           : Color(red: 0.45, green: 0.62, blue: 0.78)
        // 弧上点线
        for index in 0...56 {
            let p = point(Double(index) / 56, lift: 17)
            let rect = CGRect(x: p.x - 1.1, y: p.y - 1.1, width: 2.2, height: 2.2)
            context.fill(Path(ellipseIn: rect),
                         with: .color(AppTheme.tertiaryInk.opacity(0.55)))
        }
        // 轨道带
        context.stroke(arcPath(from: 0, to: 1),
                       with: .color(track),
                       style: StrokeStyle(lineWidth: 21, lineCap: .round))
        // 刻度线（带内小竖线，沿弧法线方向近似）
        for index in 0...72 {
            let t = Double(index) / 72
            let p = point(t)
            let ahead = point(min(t + 0.01, 1))
            let dx = ahead.x - p.x
            let dy = ahead.y - p.y
            let length = max(sqrt(dx * dx + dy * dy), 0.001)
            let nx = -dy / length
            let ny = dx / length
            let half: CGFloat = index % 6 == 0 ? 7.5 : 5
            var tick = Path()
            tick.move(to: CGPoint(x: p.x - nx * half, y: p.y - ny * half))
            tick.addLine(to: CGPoint(x: p.x + nx * half, y: p.y + ny * half))
            context.stroke(tick,
                           with: .color(AppTheme.tertiaryInk.opacity(0.45)),
                           lineWidth: 1)
        }
        // 低~当前填充段（当前不高于低时低点左移留一小段，同小组件）
        if let low, let current {
            let to = fraction(current)
            let from = to <= fraction(low)
                ? max(to - 0.11, 0.02) : fraction(low)
            if to > from {
                context.stroke(arcPath(from: from, to: to),
                               with: .color(fill.opacity(0.85)),
                               style: StrokeStyle(lineWidth: 21,
                                                  lineCap: .round))
            }
            // 低温小白点
            let lowPoint = point(from)
            context.fill(
                Path(ellipseIn: CGRect(x: lowPoint.x - 4.5,
                                       y: lowPoint.y - 4.5,
                                       width: 9, height: 9)),
                with: .color(Color.white))
            // 当前温度圆环标记
            let currentPoint = point(to)
            context.fill(
                Path(ellipseIn: CGRect(x: currentPoint.x - 11,
                                       y: currentPoint.y - 11,
                                       width: 22, height: 22)),
                with: .color(Color.white))
            context.fill(
                Path(ellipseIn: CGRect(x: currentPoint.x - 7,
                                       y: currentPoint.y - 7,
                                       width: 14, height: 14)),
                with: .color(fill))
        }
        // 弧下沿细线
        context.stroke(arcPath(from: 0, to: 1, lift: -12),
                       with: .color(AppTheme.hairline), lineWidth: 1)
    }
}

// MARK: - 启动页实时天气

/// 启动页：缓存实时天气居中呈现（极简浅/深底、黑/白字），
/// 新数据回来后淡出进首页。无缓存显示应用名 + 加载状态。
struct LaunchWeatherView: View {
    var snapshot: CachedWeatherSnapshot?
    var isNight: Bool = false
    @State private var appeared = false

    var body: some View {
        ZStack {
            AnimatedWeatherBackground(weatherCode: snapshot?.weatherCode,
                                      isDay: !isNight)
            VStack(spacing: 10) {
                Spacer()
                if let snapshot {
                    HStack(spacing: 5) {
                        Image(systemName: "location.fill")
                            .font(.subheadline.weight(.semibold))
                        Text(snapshot.placeDetail.map { "\(snapshot.placeName) · \($0)" }
                             ?? snapshot.placeName)
                            .font(.body.weight(.medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(AppTheme.secondaryInk)

                    Text(Format.temp(snapshot.temperature))
                        .font(.system(size: 100, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.ink)
                        .padding(.vertical, -12)

                    HStack(spacing: 8) {
                        WeatherIcon(code: snapshot.weatherCode,
                                    isDay: !isNight, size: 24,
                                    onLightBackground: !isNight)
                        Text(WeatherCodeInfo.text(snapshot.weatherCode))
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(AppTheme.ink)
                    }

                    Text("体感 \(Format.temp(snapshot.apparentTemperature))，最高 \(Format.temp(snapshot.high))，最低 \(Format.temp(snapshot.low))")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppTheme.secondaryInk)

                    Text("上次更新 \(snapshot.fetchedAt.formatted(date: .omitted, time: .shortened)) · 正在更新…")
                        .font(.caption)
                        .foregroundStyle(AppTheme.tertiaryInk)
                        .padding(.top, 6)
                } else {
                    WeatherIcon(code: 2, isDay: !isNight, size: 54,
                                onLightBackground: !isNight)
                    Text("知时天气")
                        .font(.title.weight(.semibold))
                        .foregroundStyle(AppTheme.ink)
                    Text("正在获取实时天气…")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.secondaryInk)
                }
                Spacer()
                ProgressView().tint(AppTheme.ink)
                    .padding(.bottom, 36)
            }
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 16)
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, isNight ? .dark : .light)
        .environment(\.isNightAppearance, isNight)
        .onAppear {
            withAnimation(.easeOut(duration: 0.5)) { appeared = true }
        }
    }
}

/// 滚动状态检测：iOS 18+ onScrollPhaseChange；iOS 17 不检测。
private struct ScrollPhaseTracker: ViewModifier {
    @Binding var isScrolling: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollPhaseChange { _, phase in
                isScrolling = phase.isScrolling
            }
        } else {
            content
        }
    }
}
