import SwiftUI

/// 主界面：当前天气 → 多模型对比 → 分钟降雨 → 逐小时 → 7 天 → 详情。
struct ContentView: View {
    @StateObject private var viewModel = WeatherViewModel()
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
            .navigationTitle(viewModel.place.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button {
                        Task { await viewModel.locate() }
                    } label: {
                        Image(systemName: viewModel.place.isCurrentLocation
                              ? "location.fill" : "location")
                    }
                    .accessibilityLabel("当前定位天气")
                    Button {
                        viewModel.toggleFavorite(viewModel.place)
                    } label: {
                        Image(systemName: viewModel.isFavorite(viewModel.place)
                              ? "star.fill" : "star")
                    }
                    .accessibilityLabel("收藏当前城市")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showCitySearch = true } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .accessibilityLabel("搜索城市")
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("设置")
                }
            }
            .sheet(isPresented: $showCitySearch) {
                CitySearchView(viewModel: viewModel)
            }
            .sheet(isPresented: $showSettings, onDismiss: {
                // 设置里改了 Key / Host 后自动刷新对比数据
                Task { await viewModel.refresh() }
            }) {
                SettingsView()
            }
            .task { await viewModel.start() }
        }
    }

    private func loadedView(_ bundle: WeatherBundle) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                if let notice = viewModel.notice {
                    noticeBanner(notice)
                }
                currentCard(bundle)
                    .cardEntrance(0, appeared: appeared)
                ModelComparisonView(
                    comparisons: viewModel.dayComparisons(for: bundle),
                    timeZone: bundle.timeZone,
                    onOpenSettings: { showSettings = true }
                )
                .cardEntrance(1, appeared: appeared)
                if let minuteRain = bundle.minuteRain {
                    MinuteRainView(summary: minuteRain, timeZone: bundle.timeZone)
                        .cardEntrance(2, appeared: appeared)
                }
                HourlyChartView(bundle: bundle, viewModel: viewModel)
                    .cardEntrance(3, appeared: appeared)
                DailyForecastView(bundle: bundle)
                    .cardEntrance(4, appeared: appeared)
                AirQualityView(bundle: bundle)
                    .cardEntrance(5, appeared: appeared)
                WindCardView(bundle: bundle)
                    .cardEntrance(6, appeared: appeared)
                SunCardView(bundle: bundle)
                    .cardEntrance(7, appeared: appeared)
                WeatherDetailsView(bundle: bundle, viewModel: viewModel)
                    .cardEntrance(8, appeared: appeared)
                footer(bundle)
            }
            .padding(16)
        }
        .refreshable { await viewModel.refresh() }
        // 渐变背景上统一白色文字（苹果天气风格）；设置/搜索页仍跟随系统深浅色。
        .environment(\.colorScheme, .dark)
        .onAppear { appeared = true }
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

    private func currentCard(_ bundle: WeatherBundle) -> some View {
        let current = bundle.main.current
        let today = bundle.main.daily
        let isDay = (current?.isDay ?? 1) == 1
        return Card {
            VStack(spacing: 6) {
                if !bundle.place.subtitle.isEmpty {
                    Text(bundle.place.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: WeatherCodeInfo.symbol(current?.weatherCode, isDay: isDay))
                        .font(.system(size: 52))
                        .foregroundStyle(.orange)
                        .symbolRenderingMode(.multicolor)
                    Text(Format.temp(current?.temperature))
                        .font(.system(size: 84, weight: .thin))
                        .contentTransition(.numericText())
                        .animation(.spring(response: 0.6, dampingFraction: 0.85),
                                   value: current?.temperature)
                }
                Text(WeatherCodeInfo.text(current?.weatherCode))
                    .font(.title3)
                Text("最高 \(Format.temp(today?.temperatureMax?[safe: 0] ?? nil)) · 最低 \(Format.temp(today?.temperatureMin?[safe: 0] ?? nil)) · 体感 \(Format.temp(current?.apparentTemperature))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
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
