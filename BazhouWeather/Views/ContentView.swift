import SwiftUI

/// 主界面：当前天气 → 智能预报 → 逐小时降水 → 逐小时 → 7 天 → 详情。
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
                    VStack(spacing: 14) {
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
            VStack(spacing: 14) {
                headerBar
                if let notice = viewModel.notice {
                    noticeBanner(notice)
                }
                currentCard(bundle)
                    .cardEntrance(0, appeared: appeared)
                // 首页卡片按用户自定义配置（顺序 + 显示/隐藏）渲染；
                // 长按任意卡片可直接隐藏或打开自定义设置。
                ForEach(Array(cardStore.visibleCards
                    .filter { $0 != .minuteRain || viewModel.rainOutlook(for: bundle)?.expectsRain == true }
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
            .padding(.horizontal, 18)
            .padding(.top, 10)
            // 底部留白给悬浮玻璃按钮栏，最后一张卡不被遮挡。
            .padding(.bottom, 112)
        }
        .refreshable { await viewModel.refresh() }
        // 底部悬浮玻璃功能按钮（参考苹果天气）：左城市、中间定位、右设置。
        .overlay(alignment: .bottom) {
            bottomGlassBar
                .padding(.horizontal, 26)
                .padding(.bottom, 14)
        }
        // 浅色清爽版：写实天空向下淡出到浅蓝白底，统一深色文字与白卡。
        .environment(\.colorScheme, .light)
        .foregroundStyle(AppTheme.ink)
        .onAppear { appeared = true }
    }

    /// 按卡片种类渲染对应卡片。逐小时降水无明显降雨时不占位。
    @ViewBuilder
    private func cardView(_ card: HomeCard, bundle: WeatherBundle) -> some View {
        switch card {
        case .modelComparison:
            SmartForecastView(bundle: bundle)
        case .minuteRain:
            if let outlook = viewModel.rainOutlook(for: bundle), outlook.expectsRain {
                MinuteRainView(outlook: outlook, timeZone: bundle.timeZone)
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
            Text(notice).font(.footnote).foregroundStyle(AppTheme.ink)
            Spacer()
            Button {
                viewModel.notice = nil
            } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .accessibilityLabel("关闭提示")
        }
        .padding(12)
        .glassCard(cornerRadius: 16)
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
                HStack(spacing: 9) {
                    Image(systemName: viewModel.place.isCurrentLocation
                          ? "location.fill" : "location")
                        .font(.system(size: 19, weight: .semibold))
                    Circle()
                        .fill(viewModel.place.isCurrentLocation
                              ? AppTheme.accent : AppTheme.tertiaryInk.opacity(0.55))
                        .frame(width: 9, height: 9)
                }
                .foregroundStyle(AppTheme.ink)
                .frame(width: 104, height: 56)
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
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(AppTheme.ink)
                .frame(width: 56, height: 56)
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

    /// 当前天气头部：城市·状况小字、一位小数大温度、体感与一句话描述，
    /// 下方一条弧形刻度显示当前温度在今日区间中的位置。
    private func currentCard(_ bundle: WeatherBundle) -> some View {
        let current = bundle.main.current
        let today = bundle.main.daily
        let isDay = (current?.isDay ?? 1) == 1
        let low = today?.temperatureMin?[safe: 0] ?? nil
        let high = today?.temperatureMax?[safe: 0] ?? nil
        let condition = WeatherCodeInfo.text(current?.weatherCode)

        return VStack(spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: WeatherCodeInfo.symbol(current?.weatherCode, isDay: isDay))
                    .font(.subheadline)
                    .symbolRenderingMode(.multicolor)
                Text("\(bundle.place.name) · \(condition)")
                    .font(.headline.weight(.medium))
                    .foregroundStyle(AppTheme.secondaryInk)
            }
            if !bundle.place.subtitle.isEmpty {
                Text(bundle.place.subtitle)
                    .font(.caption)
                    .foregroundStyle(AppTheme.tertiaryInk)
            }

            Text(Format.tempDecimal(current?.temperature))
                .font(.system(size: 92, weight: .light, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AppTheme.ink)
                .contentTransition(.numericText())
                .animation(.spring(response: 0.6, dampingFraction: 0.85),
                           value: current?.temperature)
                .padding(.vertical, -8)

            Text("体感 \(Format.tempDecimal(current?.apparentTemperature)) · \(feelDescriptor(bundle))")
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.accent)

            Text(summarySentence(bundle))
                .font(.subheadline)
                .foregroundStyle(AppTheme.secondaryInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)

            temperatureArc(current: current?.temperature, low: low, high: high)
                .padding(.top, 2)

            Text("最高 \(Format.temp(high)) · 最低 \(Format.temp(low))")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppTheme.secondaryInk)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 18)
        .padding(.bottom, 8)
    }

    /// 体感短描述：结合天气状况与体感温度生成，如「多云微凉」「阴雨湿冷」。
    private func feelDescriptor(_ bundle: WeatherBundle) -> String {
        let code = bundle.main.current?.weatherCode
        let feels = bundle.main.current?.apparentTemperature ?? bundle.main.current?.temperature ?? 15
        let temperatureWord: String
        switch feels {
        case ..<0: temperatureWord = "严寒"
        case ..<6: temperatureWord = "寒冷"
        case ..<12: temperatureWord = "微凉"
        case ..<18: temperatureWord = "凉爽"
        case ..<24: temperatureWord = "舒适"
        case ..<30: temperatureWord = "温暖"
        default: temperatureWord = "炎热"
        }
        switch code {
        case 51...57, 61...67, 80...82, 95...99:
            return feels < 12 ? "阴雨湿冷" : "降雨清凉"
        case 71...77, 85, 86:
            return "降雪寒冷"
        case 45, 48:
            return "雾气朦胧"
        case 3:
            return "阴天\(temperatureWord)"
        case 2:
            return "多云\(temperatureWord)"
        case 0, 1:
            return "晴朗\(temperatureWord)"
        default:
            return temperatureWord
        }
    }

    /// 一句话总结：状况、体感、空气质量与降水提示，全部基于现有数据。
    private func summarySentence(_ bundle: WeatherBundle) -> String {
        let current = bundle.main.current
        let condition = WeatherCodeInfo.text(current?.weatherCode)
        var parts = ["当前\(condition)，体感 \(Format.tempDecimal(current?.apparentTemperature))"]
        if let aqi = bundle.airQuality?.usAQI {
            parts.append("空气\(Format.aqiLevel(aqi))")
        }
        if let rain = viewModel.rainOutlook(for: bundle), rain.expectsRain {
            parts.append("未来 12 小时留意降雨")
        } else if let probability = bundle.main.daily?.precipitationProbabilityMax?[safe: 0] ?? nil,
                  probability < 20 {
            parts.append("今天基本不下雨")
        }
        return parts.joined(separator: "，") + "。"
    }

    /// 弧形刻度仪表：浅灰弧线 + 刻度点，圆点标当前温度在今日低~高中的位置。
    private func temperatureArc(current: Double?, low: Double?, high: Double?) -> some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            let radius = width * 0.78
            let center = CGPoint(x: width / 2, y: radius + 6)
            let fraction: Double = {
                guard let current, let low, let high, high > low else { return 0.5 }
                return min(max((current - low) / (high - low), 0), 1)
            }()
            // 弧线只取顶部约 70°，像参考图的浅弧仪表。
            let startAngle = 235.0
            let sweep = 70.0
            let angle = (startAngle + sweep * fraction) * Double.pi / 180
            let dot = CGPoint(x: center.x + radius * CGFloat(cos(angle)),
                              y: center.y + radius * CGFloat(sin(angle)))
            ZStack {
                Path { path in
                    path.addArc(center: center, radius: radius,
                                startAngle: .degrees(startAngle),
                                endAngle: .degrees(startAngle + sweep),
                                clockwise: false)
                }
                .stroke(Color(red: 0.62, green: 0.72, blue: 0.82).opacity(0.45),
                        style: StrokeStyle(lineWidth: 5, lineCap: .round))
                ForEach(0..<25, id: \.self) { tick in
                    let tickAngle = (startAngle + sweep * Double(tick) / 24) * Double.pi / 180
                    let inner = radius - 9
                    let outer = radius - (tick % 6 == 0 ? 16 : 13)
                    Path { path in
                        path.move(to: CGPoint(x: center.x + inner * CGFloat(cos(tickAngle)),
                                              y: center.y + inner * CGFloat(sin(tickAngle))))
                        path.addLine(to: CGPoint(x: center.x + outer * CGFloat(cos(tickAngle)),
                                                 y: center.y + outer * CGFloat(sin(tickAngle))))
                    }
                    .stroke(AppTheme.tertiaryInk.opacity(0.55), lineWidth: 1)
                }
                Circle()
                    .fill(AppTheme.accent)
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 3))
                    .frame(width: 17, height: 17)
                    .shadow(color: AppTheme.accent.opacity(0.35), radius: 6, y: 2)
                    .position(dot)
                Text(Format.tempDecimal(current))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.accent)
                    .position(x: min(max(dot.x, 28), width - 28), y: max(dot.y - 17, 9))
            }
        }
        .frame(height: 58)
        .accessibilityLabel("当前温度在今日温度区间中的位置")
    }

    private func footer(_ bundle: WeatherBundle) -> some View {
        VStack(spacing: 4) {
            Text("更新于 \(bundle.fetchedAt.formatted(date: .omitted, time: .shortened)) · 已自动选择最接近共识的数据源")
            Text("智能预报由多数据源共识合成，不是官方预报；重要出行请以当地气象部门发布为准。")
        }
        .font(.caption)
        .foregroundStyle(AppTheme.tertiaryInk)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}
