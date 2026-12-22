import SwiftUI

/// 主界面：当前天气 → 多模型对比 → 分钟降雨 → 逐小时 → 7 天 → 详情。
struct ContentView: View {
    @StateObject private var viewModel = WeatherViewModel()
    @StateObject private var cardStore = HomeCardStore()
    @State private var showCitySearch = false
    @State private var showSettings = false
    @State private var appeared = false

    private var currentWeatherCode: Int? {
        if case .loaded(let bundle) = viewModel.state {
            return bundle.main.current?.weatherCode
        }
        return nil
    }

    private var currentIsDay: Bool {
        if case .loaded(let bundle) = viewModel.state {
            return (bundle.main.current?.isDay ?? 1) == 1
        }
        return true
    }

    var body: some View {
        NavigationStack {
            Group {
                switch viewModel.state {
                case .loading:
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("正在获取天气…").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .failed(let message):
                    ContentUnavailableView {
                        Label("获取天气失败", systemImage: "cloud.slash")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("重试") { Task { await viewModel.refresh() } }
                            .buttonStyle(.borderedProminent)
                    }
                case .loaded(let bundle):
                    loadedView(bundle)
                }
            }
            .background {
                // 动态天气背景：随当前天气代码与昼夜自动切换（雨/雪/雷/晴/夜…）。
                AnimatedWeatherBackground(weatherCode: currentWeatherCode,
                                          isDay: currentIsDay)
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showCitySearch) {
                CitySearchView(viewModel: viewModel)
            }
            .sheet(isPresented: $showSettings, onDismiss: {
                // 设置里改了 Key / Host 后自动刷新对比数据
                Task { await viewModel.refresh() }
            }) {
                SettingsView(cardStore: cardStore)
            }
            .task { await viewModel.start() }
        }
    }

    private func loadedView(_ bundle: WeatherBundle) -> some View {
        ScrollView {
            VStack(spacing: 12) {
                headerBar
                if let notice = viewModel.notice {
                    noticeBanner(notice)
                }
                currentCard(bundle)
                    .cardEntrance(0, appeared: appeared)
                // 首页卡片按用户自定义配置（顺序 + 显示/隐藏）渲染；
                // 长按任意卡片可直接隐藏或打开自定义设置。
                ForEach(Array(cardStore.visibleCards
                    .filter { $0 != .minuteRain || bundle.minuteRain != nil }
                    .enumerated()), id: \.element) { index, card in
                    cardView(card, bundle: bundle)
                        .cardEntrance(index + 1, appeared: appeared)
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
                footer(bundle)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .refreshable { await viewModel.refresh() }
        // 渐变背景上统一白色文字（苹果天气风格）；设置/搜索页仍跟随系统深浅色。
        .environment(\.colorScheme, .dark)
        .onAppear { appeared = true }
    }

    /// 按卡片种类渲染对应卡片。分钟降雨无数据时不占位。
    @ViewBuilder
    private func cardView(_ card: HomeCard, bundle: WeatherBundle) -> some View {
        switch card {
        case .modelComparison:
            ModelComparisonView(
                comparisons: viewModel.dayComparisons(for: bundle),
                timeZone: bundle.timeZone,
                onOpenSettings: { showSettings = true }
            )
        case .minuteRain:
            if let minuteRain = bundle.minuteRain {
                MinuteRainView(summary: minuteRain, timeZone: bundle.timeZone)
            }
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
        case .details:
            WeatherDetailsView(bundle: bundle, viewModel: viewModel)
        }
    }

    private func noticeBanner(_ notice: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle.fill").foregroundStyle(.orange)
            Text(notice).font(.footnote)
            Spacer()
            Button {
                viewModel.notice = nil
            } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .accessibilityLabel("关闭提示")
        }
        .padding(12)
        .background(Color.orange.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 12))
    }

    /// 顶部小按钮行：半透明小圆按钮，不要大胶囊。
    private var headerBar: some View {
        HStack(spacing: 10) {
            headerButton(viewModel.place.isCurrentLocation ? "location.fill" : "location",
                         label: "当前定位天气") {
                Task { await viewModel.locate() }
            }
            headerButton(viewModel.isFavorite(viewModel.place) ? "star.fill" : "star",
                         label: "收藏当前城市") {
                viewModel.toggleFavorite(viewModel.place)
            }
            Spacer()
            headerButton("magnifyingglass", label: "搜索城市") { showCitySearch = true }
            headerButton("gearshape", label: "设置") { showSettings = true }
        }
    }

    private func headerButton(_ systemImage: String, label: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Color.white.opacity(0.16), in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5))
        }
        .accessibilityLabel(label)
    }

    /// 当前天气：无卡片背景，直接浮在动态背景上（苹果天气风格）。
    private func currentCard(_ bundle: WeatherBundle) -> some View {
        let current = bundle.main.current
        let today = bundle.main.daily
        let isDay = (current?.isDay ?? 1) == 1
        return VStack(spacing: 2) {
            Text(bundle.place.name)
                .font(.title2.weight(.medium))
            if !bundle.place.subtitle.isEmpty {
                Text(bundle.place.subtitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
            }
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: WeatherCodeInfo.symbol(current?.weatherCode, isDay: isDay))
                    .font(.system(size: 44))
                    .symbolRenderingMode(.multicolor)
                Text(Format.temp(current?.temperature))
                    .font(.system(size: 96, weight: .thin))
                    .contentTransition(.numericText())
                    .animation(.spring(response: 0.6, dampingFraction: 0.85),
                               value: current?.temperature)
            }
            .padding(.vertical, -6)
            Text(WeatherCodeInfo.text(current?.weatherCode))
                .font(.title3.weight(.medium))
            Text("最高 \(Format.temp(today?.temperatureMax?[safe: 0] ?? nil)) · 最低 \(Format.temp(today?.temperatureMin?[safe: 0] ?? nil)) · 体感 \(Format.temp(current?.apparentTemperature))")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.85))
        }
        .frame(maxWidth: .infinity)
        .foregroundStyle(.white)
        .shadow(color: Color.black.opacity(0.18), radius: 8, y: 2)
        .padding(.vertical, 10)
    }

    private func footer(_ bundle: WeatherBundle) -> some View {
        VStack(spacing: 4) {
            Text("更新于 \(bundle.fetchedAt.formatted(date: .omitted, time: .shortened)) · 数据：Open-Meteo（ECMWF / GFS / ICON / 空气质量模型）")
            if let url = bundle.appleAttributionURL {
                Link("Apple Weather 数据归属", destination: url)
            } else {
                Text("Apple 天气数据由 WeatherKit 提供（如已启用）")
            }
            Text("综合参考为各数据源中位数，不是官方预报；重要出行请以当地气象部门发布为准。")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}
