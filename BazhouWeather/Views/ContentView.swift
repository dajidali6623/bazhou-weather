import SwiftUI

/// 主界面：当前天气 → 智能预报 → 逐小时降水 → 逐小时 → 7 天 → 详情。
struct ContentView: View {
    @StateObject private var viewModel = WeatherViewModel()
    @StateObject private var cardStore = HomeCardStore()
    @State private var showCitySearch = false
    @State private var showSettings = false
    @State private var appeared = false
    /// 首屏入场播完后关掉入场动画，滚动中新出现的卡片直接呈现。
    @State private var entranceFinished = false
    /// 滚动状态（iOS 18+ 检测）：滚动时暂停背景粒子，把帧让给滚动。
    @State private var isScrolling = false
    /// 启动页：先用缓存实时天气呈现，数据回来（且至少展示约 0.6s）后淡出进首页。
    @State private var showSplash = true
    @State private var splashReady = false
    /// 系统深色模式（根视图未强制 colorScheme，这里读到的是 iOS 系统设定）。
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.scenePhase) private var scenePhase
    /// 外观模式：默认跟随系统深色，设置里可改始终浅/深。
    @AppStorage(SettingsKeys.appearanceMode)
    private var appearanceModeRaw = AppearanceMode.system.rawValue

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

    /// 背景场景代码：只跟当前实际状况，未来降水/AQI 高都不提前切
    /// （见 WeatherSceneResolver）。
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

    /// 外观昼夜：夜晚模式（系统深色/始终深色）为 false，
    /// 背景切夜空、头部图标切月亮；与当地实际日出日落无关。
    private var currentIsDay: Bool { !isNight }

    /// 日出/日落时段：按当地实际日出日落 ±45 分钟判定，
    /// 晴/多云时背景切晨昏渐变（苹果天气式）；系统深色夜晚模式下不启用。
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
                        ProgressView().tint(.white)
                        Text("正在获取天气…").foregroundStyle(AppTheme.secondaryInk)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .failed(let message):
                    VStack(spacing: 16) {
                        Image(systemName: "cloud.slash")
                            .font(.system(size: 44))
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
                        .tint(.white)
                    }
                    .foregroundStyle(AppTheme.ink)
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .loaded(let bundle):
                    loadedView(bundle)
                }
            }
            .background {
                // 动态天气背景：随当前状况与系统外观昼夜切换（雨/雪/雷/晴/夜/雾霾…）。
                // 雪/雨不在这里画，改飘在卡片上方的前景层（见 loadedView overlay）。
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
                // 设置里改了 Key / Host 后自动刷新对比数据
                Task { await viewModel.refresh(force: true) }
            }) {
                SettingsView(cardStore: cardStore)
                    // 设置页跟随外观：跟随系统时随系统深/浅，
                    // 手动始终浅/深时随手动选择（da 2026-12-29：
                    // 设置跟随系统没变化，就是这里写死浅色）。
                    .environment(\.colorScheme, isNight ? .dark : .light)
                    .environment(\.isNightAppearance, isNight)
                    .preferredColorScheme(isNight ? .dark : .light)
            }
            .overlay {
                if showSplash {
                    LaunchWeatherView(snapshot: viewModel.cachedSnapshot, isNight: isNight)
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
            .task {
                // 有完整预报缓存：跳过启动页直接进主页显示缓存，后台刷新，
                // 不再等更新。无缓存才显示启动页等首批数据（最短约 0.3s 防闪烁）。
                if viewModel.hasCachedBundle {
                    showSplash = false
                    await viewModel.start()
                    return
                }
                async let minimum: Void = Task.sleep(nanoseconds: 300_000_000)
                await viewModel.start()
                _ = try? await minimum
                splashReady = true
                dismissSplashIfReady()
            }
            .onChange(of: isSettled) { _, _ in dismissSplashIfReady() }
            .onChange(of: scenePhase) { _, phase in
                // 回前台且数据超过 15 分钟自动刷新，不看旧天气。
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

    private func loadedView(_ bundle: WeatherBundle) -> some View {
        ScrollView {
            // Lazy：屏外卡片不提前渲染（图表/详情格子），滚动只画可见部分。
            LazyVStack(spacing: 14) {
                headerBar
                if let notice = viewModel.notice {
                    noticeBanner(notice)
                }
                if !bundle.caiyunConfigured {
                    caiyunTokenBanner
                }
                if bundle.main.current == nil, bundle.main.daily == nil {
                    VStack(spacing: 10) {
                        Text(bundle.place.name)
                            .font(.system(size: 32))
                        Text("填好数据源 Key 后显示天气")
                            .foregroundStyle(AppTheme.secondaryInk)
                        Button("去设置填写") { showSettings = true }
                            .buttonStyle(.borderedProminent)
                            .tint(.white)
                            .foregroundStyle(.black)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
                } else {
                currentCard(bundle)
                    .cardEntrance(0, appeared: appeared, enabled: !entranceFinished)
                // 首页卡片按用户自定义配置（顺序 + 显示/隐藏）渲染；
                // 长按任意卡片可直接隐藏或打开自定义设置。
                // 配对组（日出日落+生活指数、空气质量+风）相邻时并排半宽双卡；其余逐张渲染。
                // 降水预报卡只在有雨/雪时出现；出现时置顶到最上面
                // （智能预报之前），无降水不显示也不置顶。
                // 用户在自定义里隐藏了它则不出现、不置顶。
                let filtered = cardStore.visibleCards
                    .filter { $0 != .minuteRain
                        || bundle.minutePrecipitation?.hasPrecipitation == true
                        || viewModel.rainOutlook(for: bundle)?.expectsRain == true }
                let visible = filtered.contains(.minuteRain)
                    ? [.minuteRain] + filtered.filter { $0 != .minuteRain }
                    : filtered
                ForEach(Array(visible.enumerated()), id: \.element) { index, card in
                    if isPairSecond(card, in: visible, at: index) {
                        EmptyView()
                    } else if let partner = pairPartner(card, in: visible, at: index) {
                        HStack(alignment: .top, spacing: 12) {
                            cardWithMenu(card, bundle: bundle, compact: true)
                            cardWithMenu(partner, bundle: bundle, compact: true)
                        }
                        // 行高取两卡较高者，矮卡靠 fillsHeight 撑满，上下边缘对齐；
                        // fixedSize 防止 maxHeight .infinity 在滚动容器里无限扩张。
                        .fixedSize(horizontal: false, vertical: true)
                        .cardEntrance(index + 1, appeared: appeared,
                                      enabled: !entranceFinished)
                    } else {
                        cardWithMenu(card, bundle: bundle)
                            .cardEntrance(index + 1, appeared: appeared,
                                          enabled: !entranceFinished)
                    }
                }
                }
                footer(bundle)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            // 底部留白给悬浮玻璃按钮栏，最后一张卡不被遮挡。
            .padding(.bottom, 106)
        }
        .refreshable { await viewModel.refresh() }
        .modifier(ScrollPhaseTracker(isScrolling: $isScrolling))
        // 主页边缘左右滑切换城市（定位 + 收藏序列）：只认屏幕边缘起手的
        // 横向滑动，避免和 24 小时曲线滑动选点、纵向滚动打架。
        .simultaneousGesture(citySwipeGesture)
        // 底部悬浮玻璃功能按钮（参考苹果天气）：左城市、中间定位、右设置。
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                cityPageDots
                bottomGlassBar
                    .padding(.horizontal, 26)
            }
            .padding(.bottom, 10)
        }
        // 后台刷新提示：显示缓存/旧数据时顶部小胶囊提示正在更新，不挡内容。
        .overlay(alignment: .top) {
            if viewModel.isRefreshing {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small).tint(.white)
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
        // 前景降水层：雪花/雨丝全屏飘在卡片与按钮上方，不再被卡片挡住；
        // 不挡触摸、透明度克制，滚动时与背景粒子一并暂停保帧率。
        .overlay {
            AnimatedWeatherBackground(weatherCode: backgroundWeatherCode,
                                      isDay: currentIsDay,
                                      sunPhase: backgroundSunPhase,
                                      isHaze: backgroundIsHaze,
                                      paused: isScrolling,
                                      mode: .precipitationOnly)
                .allowsHitTesting(false)
        }
        // 透明玻璃版：全屏场景背景 + 透明卡片，统一白字；
        // 夜晚模式（系统深色）背景切夜空、玻璃加深，colorScheme 跟随解析结果。
        .environment(\.colorScheme, isNight ? .dark : .light)
        .foregroundStyle(AppTheme.ink)
        .onAppear {
            appeared = true
            // 入场动画播完即禁用，之后滚动到哪卡片都直接呈现、不再飘入。
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.4))
                entranceFinished = true
            }
        }
    }

    /// 按卡片种类渲染对应卡片。逐小时降水无明显降雨时不占位。
    @ViewBuilder
    private func cardView(_ card: HomeCard, bundle: WeatherBundle,
                          compact: Bool = false) -> some View {
        switch card {
        case .modelComparison:
            // 静态卡栅格化成纹理：滚动时整卡平移，不逐层重绘阴影/渐变。
            SmartForecastView(bundle: bundle).drawingGroup()
        case .minuteRain:
            // 彩云分钟级有降水，或逐小时预报有雨时显示；
            // 卡内为天迹式降雨/降雪预报，彩云分钟图附在下半部分。
            if bundle.minutePrecipitation?.hasPrecipitation == true
                || viewModel.rainOutlook(for: bundle)?.expectsRain == true {
                MinuteRainView(outlook: viewModel.rainOutlook(for: bundle),
                               minutely: bundle.minutePrecipitation,
                               timeZone: bundle.timeZone)
            }
        case .hourly:
            HourlyChartView(bundle: bundle, viewModel: viewModel)
        case .daily:
            // 不加 drawingGroup：栅格化会挡住每一行的点击（点进日详情）。
            DailyForecastView(bundle: bundle)
        case .airQuality:
            AirQualityView(bundle: bundle, compact: compact)
        case .wind:
            WindCardView(bundle: bundle, compact: compact)
        case .sun:
            SunCardView(bundle: bundle, compact: compact)
        case .lifeIndex:
            LifeIndexView(bundle: bundle, compact: compact)
        case .details:
            WeatherDetailsView(bundle: bundle, viewModel: viewModel).drawingGroup()
        }
    }

    /// 卡片 + 长按菜单（隐藏 / 打开自定义设置）。
    private func cardWithMenu(_ card: HomeCard, bundle: WeatherBundle,
                              compact: Bool = false) -> some View {
        cardView(card, bundle: bundle, compact: compact)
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

    /// 半宽双卡配对组：日出日落+生活指数相邻时并排半宽。
    /// 空气质量是苹果式全宽卡（等级词+渐变条+说明），不再与风配对。
    private static let pairGroups: [Set<HomeCard>] = [
        [.sun, .lifeIndex]
    ]

    private func pairPartner(_ card: HomeCard, in visible: [HomeCard],
                             at index: Int) -> HomeCard? {
        guard index + 1 < visible.count else { return nil }
        let next = visible[index + 1]
        guard next != card else { return nil }
        return Self.pairGroups.contains { $0.contains(card) && $0.contains(next) }
            ? next : nil
    }

    private func isPairSecond(_ card: HomeCard, in visible: [HomeCard],
                              at index: Int) -> Bool {
        guard index > 0 else { return false }
        let previous = visible[index - 1]
        guard previous != card else { return false }
        return Self.pairGroups.contains { $0.contains(card) && $0.contains(previous) }
    }

    /// 未填当前数据源 Key 提示，点按钮去设置填写/切换数据源。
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
        }
        .padding(12)
        .glassCard(cornerRadius: 16)
    }

    private func noticeBanner(_ notice: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle.fill").foregroundStyle(.orange)
            Text(notice).font(.footnote).foregroundStyle(AppTheme.ink)
            Spacer()
            Button {
                viewModel.notice = nil
            } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(AppTheme.tertiaryInk)
            }
            .accessibilityLabel("关闭提示")
        }
        .padding(12)
        .glassCard(cornerRadius: 16)
    }

    /// 边缘左右滑切换城市：左边缘右滑回上一个、右边缘左滑去下一个。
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

    /// 多城市页码圆点：定位城市用箭头点，其余圆点，当前城市高亮。
    @ViewBuilder
    private var cityPageDots: some View {
        let sequence = viewModel.citySequence
        if sequence.count > 1 {
            HStack(spacing: 6) {
                ForEach(sequence) { city in
                    let isCurrent = city.favoriteKey == viewModel.place.favoriteKey
                    if city.isCurrentLocation {
                        Image(systemName: "location.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(isCurrent ? AppTheme.ink
                                             : AppTheme.tertiaryInk)
                    } else {
                        Circle()
                            .fill(isCurrent ? AppTheme.ink : AppTheme.tertiaryInk)
                            .frame(width: 6, height: 6)
                    }
                }
            }
            .shadow(color: Color.black.opacity(0.3), radius: 3, y: 1)
        }
    }

    /// 顶部只留收藏星：定位/城市/设置已移到悬浮玻璃按钮栏，避免重复。
    private var headerBar: some View {
        HStack {
            Spacer()
            headerButton(viewModel.isFavorite(viewModel.place) ? "star.fill" : "star",
                         label: "收藏当前城市") {
                viewModel.toggleFavorite(viewModel.place)
            }
        }
    }

    /// 底部悬浮液态玻璃按钮栏：左圆形城市列表、中间胶囊定位、右圆形设置。
    /// 悬浮在内容之上，滚动时保持；overlay 默认贴合底部安全区。
    private var bottomGlassBar: some View {
        HStack {
            bottomCircleButton("list.bullet", label: "城市列表与搜索") {
                showCitySearch = true
            }
            Spacer()
            // 中间胶囊：定位箭头 + 指示圆点（当前是定位城市时点亮）。
            Button {
                Task { await viewModel.locate() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: viewModel.place.isCurrentLocation
                          ? "location.fill" : "location")
                        .font(.system(size: 17, weight: .semibold))
                    Circle()
                        .fill(viewModel.place.isCurrentLocation
                              ? AppTheme.accent : AppTheme.tertiaryInk.opacity(0.55))
                        .frame(width: 8, height: 8)
                }
                .foregroundStyle(AppTheme.ink)
                .frame(width: 92, height: 52)
                .glassCapsule(interactive: true)
            }
            .buttonStyle(GlassButtonStyle())
            .accessibilityLabel("回到定位天气")
            Spacer()
            bottomCircleButton("slider.horizontal.3", label: "设置与卡片自定义") {
                showSettings = true
            }
        }
    }

    private func bottomCircleButton(_ systemImage: String, label: String,
                                    action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(AppTheme.ink)
                .frame(width: 52, height: 52)
                .glassCircle(interactive: true)
        }
        .buttonStyle(GlassButtonStyle())
        .accessibilityLabel(label)
    }

    private func headerButton(_ systemImage: String, label: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(AppTheme.ink)
                .frame(width: 38, height: 38)
                .glassCircle(interactive: true)
        }
        .buttonStyle(GlassButtonStyle())
        .accessibilityLabel(label)
    }

    /// 当前天气头部（苹果天气式居中）：城市、大温度、状况、最高/最低。
    private func currentCard(_ bundle: WeatherBundle) -> some View {
        let current = bundle.main.current
        let today = bundle.main.daily
        let low = today?.temperatureMin?[safe: 0] ?? nil
        let high = today?.temperatureMax?[safe: 0] ?? nil
        let condition = bundle.conditionText

        return VStack(spacing: 1) {
            HStack(spacing: 4) {
                Text(bundle.place.name)
                    .font(.system(size: 32, weight: .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if bundle.place.isCurrentLocation {
                    Image(systemName: "location.fill")
                        .font(.system(size: 14, weight: .semibold))
                }
            }
            .foregroundStyle(AppTheme.ink)
            Text(Format.temp(current?.temperature))
                .font(.system(size: 96, weight: .thin))
                .monospacedDigit()
                .foregroundStyle(AppTheme.ink)
                .contentTransition(.numericText())
                .animation(.spring(response: 0.6, dampingFraction: 0.85),
                           value: current?.temperature)
                .padding(.vertical, -12)
                .offset(x: 10)  // 抵消 ° 占位，大温度视觉居中
            Text(condition)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(AppTheme.ink)
            Text("最高\(Format.temp(high))  最低\(Format.temp(low))")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(AppTheme.ink)
                .monospacedDigit()
            if let apparent = current?.apparentTemperature {
                Text("体感 \(Format.temp(apparent))")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(AppTheme.secondaryInk)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
        .padding(.top, 18)
        .padding(.bottom, 14)
        .shadow(color: Color.black.opacity(0.22), radius: 6, y: 2)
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
    }
}

// MARK: - 启动页实时天气

/// 启动页：用上次缓存的实时天气立即呈现（城市、温度、状况、天空背景），
/// 居中排版、动画淡入；新数据回来后由 ContentView 平滑淡出进首页。
/// 无缓存时显示天空背景 + 应用名 + 加载状态。
struct LaunchWeatherView: View {
    var snapshot: CachedWeatherSnapshot?
    /// 夜晚模式（系统深色/始终深色）：启动页同样切夜空背景与月亮图标。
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
                    }
                    .foregroundStyle(AppTheme.secondaryInk)

                    Text(Format.temp(snapshot.temperature))
                        .font(.system(size: 104, weight: .thin, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.ink)
                        .padding(.vertical, -14)

                    HStack(spacing: 8) {
                        WeatherIcon(code: snapshot.weatherCode,
                                    isDay: !isNight, size: 24)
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
                    WeatherIcon(code: 2, isDay: !isNight, size: 54)
                    Text("巴州天气")
                        .font(.title.weight(.semibold))
                        .foregroundStyle(AppTheme.ink)
                    Text("正在获取实时天气…")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.secondaryInk)
                }
                Spacer()
                ProgressView().tint(.white)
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


/// 滚动状态检测：iOS 18+ 用 onScrollPhaseChange（只在状态切换时回调，
/// 不像偏移量监听那样每帧触发重渲染）；iOS 17 不检测，背景照常动画。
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
