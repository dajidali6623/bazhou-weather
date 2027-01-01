import SwiftUI

/// 城市页配色（晚霞式）：浅色淡蓝灰底 + 白卡黑字，深色海军蓝底 + 深灰卡白字，
/// 跟随外观深浅（colorScheme 由 ContentView 按外观模式注入），不依赖旧白字主题。
struct CityPalette {
    var isDark: Bool
    var pageBackground: Color {
        isDark ? Color(red: 0.07, green: 0.09, blue: 0.14)
               : Color(red: 0.90, green: 0.93, blue: 0.96)
    }
    /// 页面底色渐变：浅色上亮下略灰蓝，深色海军蓝微渐变（照晚霞截图）。
    var pageGradient: [Color] {
        isDark
            ? [Color(red: 0.09, green: 0.11, blue: 0.17),
               Color(red: 0.06, green: 0.08, blue: 0.13)]
            : [Color(red: 0.93, green: 0.95, blue: 0.97),
               Color(red: 0.89, green: 0.92, blue: 0.95)]
    }
    var card: Color {
        isDark ? Color(red: 0.15, green: 0.18, blue: 0.23) : .white
    }
    var ink: Color {
        isDark ? .white : Color(red: 0.07, green: 0.09, blue: 0.12)
    }
    var secondary: Color {
        isDark ? Color.white.opacity(0.64)
               : Color(red: 0.42, green: 0.47, blue: 0.53)
    }
    var tertiary: Color {
        isDark ? Color.white.opacity(0.45)
               : Color(red: 0.58, green: 0.62, blue: 0.67)
    }
    var hairline: Color {
        isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.07)
    }
    var accent: Color { Color(red: 0.10, green: 0.66, blue: 0.57) }

    /// 城市卡淡渐变：天气色微染（晴蓝绿、阴灰蓝、雨蓝、雪青、霾暖灰、夜靛蓝），
    /// 浅色近白、深色深染，保证黑/白字都可读。
    func cardGradient(code: Int?, isDay: Bool) -> [Color] {
        if isDark {
            switch code {
            case 0, 1:
                return isDay
                    ? [Color(red: 0.13, green: 0.19, blue: 0.27),
                       Color(red: 0.10, green: 0.17, blue: 0.20)]
                    : [Color(red: 0.11, green: 0.13, blue: 0.24),
                       Color(red: 0.09, green: 0.11, blue: 0.18)]
            case 51, 53, 55, 61, 63, 65, 66, 67, 80, 81, 82, 95, 96, 99:
                return [Color(red: 0.11, green: 0.17, blue: 0.26),
                        Color(red: 0.10, green: 0.14, blue: 0.20)]
            case 71, 73, 75, 77, 85, 86:
                return [Color(red: 0.13, green: 0.20, blue: 0.25),
                        Color(red: 0.11, green: 0.16, blue: 0.20)]
            case 45, 48, 49, 50, 101, 102, 103, 104, 105:
                return [Color(red: 0.20, green: 0.18, blue: 0.15),
                        Color(red: 0.15, green: 0.14, blue: 0.13)]
            default:
                return [Color(red: 0.15, green: 0.18, blue: 0.23),
                        Color(red: 0.12, green: 0.15, blue: 0.19)]
            }
        }
        switch code {
        case 0, 1:
            return isDay
                ? [Color(red: 0.87, green: 0.93, blue: 0.98),
                   Color(red: 0.93, green: 0.97, blue: 0.93)]
                : [Color(red: 0.84, green: 0.88, blue: 0.95),
                   Color(red: 0.92, green: 0.93, blue: 0.96)]
        case 2:
            return [Color(red: 0.89, green: 0.93, blue: 0.97),
                    Color(red: 0.94, green: 0.97, blue: 0.94)]
        case 51, 53, 55, 61, 63, 65, 66, 67, 80, 81, 82, 95, 96, 99:
            return [Color(red: 0.84, green: 0.90, blue: 0.96),
                    Color(red: 0.91, green: 0.95, blue: 0.97)]
        case 71, 73, 75, 77, 85, 86:
            return [Color(red: 0.88, green: 0.94, blue: 0.97),
                    Color(red: 0.95, green: 0.97, blue: 0.98)]
        case 45, 48, 49, 50, 101, 102, 103, 104, 105:
            return [Color(red: 0.92, green: 0.91, blue: 0.89),
                    Color(red: 0.96, green: 0.95, blue: 0.93)]
        default:
            // 阴（3）与未知：灰蓝微染到近白，照截图巴中卡。
            return [Color(red: 0.89, green: 0.93, blue: 0.95),
                    Color(red: 0.95, green: 0.97, blue: 0.96)]
        }
    }
}

/// 城市管理（晚霞式一模一样）：sheet 顶部左「编辑」胶囊、居中「城市管理」、
/// 右圆形 ✕；搜索框 + 白色方圆定位按钮；「我的城市 / 共 X 城」；
/// 城市卡大圆角淡渐变，定位城市青绿描边 + 定位箭头 + 绿点；
/// 点卡切换城市并关闭，编辑模式删除 / 拖动排序（原有逻辑）。
/// 搜索态同 sheet 内切换：青绿描边搜索框 + 清除 ✕ + 右「取消」，
/// 结果白卡列表，点选添加并切换过去。打开先显示缓存摘要再批量刷新。
struct CityListView: View {
    @ObservedObject var viewModel: WeatherViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var editMode: EditMode = .inactive
    @State private var keyword = ""
    @State private var results: [Place] = []
    @State private var isSearching = false
    @State private var searchError: String?
    @State private var searchTask: Task<Void, Never>?
    @State private var now = Date()
    @FocusState private var searchFocused: Bool

    private var palette: CityPalette { CityPalette(isDark: colorScheme == .dark) }
    private var isSearchActive: Bool { searchFocused || !keyword.isEmpty }
    private var visibleCityCount: Int {
        (viewModel.locatedPlace == nil ? 0 : 1) + viewModel.favorites.count
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            searchRow
                .padding(.top, 16)
            if isSearchActive {
                searchResults
                    .padding(.top, 16)
            } else {
                myCitiesRow
                cityList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(
            LinearGradient(colors: palette.pageGradient,
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
        .foregroundStyle(palette.ink)
        .tint(palette.accent)
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(32)
        .animation(.easeInOut(duration: 0.2), value: isSearchActive)
        .task { await viewModel.refreshCitySummaries() }
        .task {
            // 卡片 / 搜索行时间每分钟走字。
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                now = Date()
            }
        }
        .onChange(of: keyword) { _, newValue in
            scheduleSearch(newValue)
        }
        .onChange(of: searchFocused) { _, focused in
            if focused, editMode == .active {
                withAnimation { editMode = .inactive }
            }
        }
    }

    // MARK: 顶部栏

    /// 左「编辑」胶囊（搜索态隐藏）、居中标题、右圆形 ✕（照截图）。
    private var header: some View {
        ZStack {
            Text("城市管理")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(palette.ink)
            HStack {
                if !isSearchActive {
                    Button {
                        withAnimation {
                            editMode = editMode == .active ? .inactive : .active
                        }
                    } label: {
                        Text(editMode == .active ? "完成" : "编辑")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(palette.ink)
                            .padding(.horizontal, 22)
                            .frame(height: 46)
                            .background(palette.card, in: Capsule())
                            .overlay(Capsule().strokeBorder(palette.hairline))
                            .shadow(color: Color.black.opacity(palette.isDark ? 0 : 0.05),
                                    radius: 6, y: 1)
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .frame(width: 46, height: 46)
                        .background(palette.card, in: Circle())
                        .overlay(Circle().strokeBorder(palette.hairline))
                        .shadow(color: Color.black.opacity(palette.isDark ? 0 : 0.05),
                                radius: 6, y: 1)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
    }

    // MARK: 搜索行

    /// 白圆角搜索框；非搜索态右侧白色方圆定位按钮，搜索态右侧「取消」。
    private var searchRow: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(isSearchActive ? palette.accent
                                                    : palette.tertiary)
                TextField("",
                          text: $keyword,
                          prompt: Text("搜索城市")
                              .foregroundStyle(palette.tertiary))
                    .font(.system(size: 18))
                    .foregroundStyle(palette.ink)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if !keyword.isEmpty {
                    Button {
                        keyword = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(palette.tertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除")
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 54)
            .background(palette.card,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isSearchActive
                                  ? palette.accent.opacity(0.75)
                                  : palette.hairline,
                                  lineWidth: isSearchActive ? 1.2 : 1)
            }
            .shadow(color: Color.black.opacity(palette.isDark ? 0 : 0.04),
                    radius: 6, y: 1)

            if isSearchActive {
                Button("取消") {
                    keyword = ""
                    results = []
                    searchError = nil
                    searchTask?.cancel()
                    searchFocused = false
                }
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(palette.accent)
                .buttonStyle(.plain)
            } else {
                Button {
                    dismiss()
                    Task { await viewModel.locate() }
                } label: {
                    Image(systemName: "location.north.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(palette.accent)
                        .rotationEffect(.degrees(45))
                        .frame(width: 54, height: 54)
                        .background(palette.card,
                                    in: RoundedRectangle(cornerRadius: 16,
                                                         style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(palette.hairline)
                        }
                        .shadow(color: Color.black.opacity(palette.isDark ? 0 : 0.04),
                                radius: 6, y: 1)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("定位到当前位置")
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: 我的城市

    private var myCitiesRow: some View {
        HStack {
            Text("我的城市")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(palette.secondary)
            Spacer()
            Text("共 \(visibleCityCount) 城")
                .font(.system(size: 15))
                .foregroundStyle(palette.tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.top, 24)
        .padding(.bottom, 10)
    }

    private var cityList: some View {
        List {
            if let located = viewModel.locatedPlace {
                cityCard(located, isLocated: true)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16,
                                              bottom: 6, trailing: 16))
                    .deleteDisabled(true)
                    .moveDisabled(true)
            } else {
                locateCard
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16,
                                              bottom: 6, trailing: 16))
                    .deleteDisabled(true)
                    .moveDisabled(true)
            }

            ForEach(viewModel.favorites) { place in
                cityCard(place, isLocated: false)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16,
                                              bottom: 6, trailing: 16))
            }
            .onDelete { viewModel.removeFavorites(at: $0) }
            .onMove { viewModel.moveFavorites(from: $0, to: $1) }

            if viewModel.favorites.isEmpty {
                Text("还没有收藏城市，点上方搜索框添加。")
                    .font(.subheadline)
                    .foregroundStyle(palette.tertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.editMode, $editMode)
        .refreshable { await viewModel.refreshCitySummaries() }
    }

    /// 城市卡（照截图）：左城市名粗大 / 地点·时间 / 图标+状况·空气，
    /// 右大温度粗、右下最高/最低。定位城市青绿描边 + 箭头 + 绿点。
    private func cityCard(_ place: Place, isLocated: Bool) -> some View {
        let summary = viewModel.citySummaries[place.favoriteKey]
        return Button {
            guard editMode != .active else { return }
            dismiss()
            Task { await viewModel.select(place) }
        } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Text(place.name)
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(palette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        if isLocated {
                            Image(systemName: "location.north.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(palette.accent)
                                .rotationEffect(.degrees(45))
                            Circle()
                                .fill(palette.accent)
                                .frame(width: 8, height: 8)
                        }
                    }
                    Text(subtitleLine(place, isLocated: isLocated))
                        .font(.system(size: 16))
                        .foregroundStyle(palette.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    conditionRow(place, summary: summary)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(Format.temp(summary?.temperature))
                        .font(.system(size: 50, weight: .semibold)
                            .monospacedDigit())
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text("最高 \(Format.temp(summary?.high))  最低 \(Format.temp(summary?.low))")
                        .font(.system(size: 15, weight: .medium).monospacedDigit())
                        .foregroundStyle(palette.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(
                    colors: palette.cardGradient(code: summary?.weatherCode,
                                                 isDay: summary?.isDay ?? true),
                    startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 24, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(isLocated ? palette.accent : palette.hairline,
                                  lineWidth: isLocated ? 1.6 : 1)
            }
            .shadow(color: Color.black.opacity(palette.isDark ? 0 : 0.04),
                    radius: 8, y: 2)
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    /// 副行：定位城市「地点 · 时间」（有 detail 才带地点），收藏城市只显示时间，
    /// 与截图一致。Place 无时区字段，时间取当前时间。
    private func subtitleLine(_ place: Place, isLocated: Bool) -> String {
        let time = Self.timeFormatter.string(from: now)
        if isLocated, let detail = place.detail, !detail.isEmpty {
            return "\(detail) · \(time)"
        }
        return time
    }

    /// 图标 + 状况 · 空气 US 等级词 + 数值（US AQI 口径，等级词良好/中等…，
    /// 不用中国标准「优/良」）。CitySummary 目前不带 AQI，只有当前城市的
    /// bundle 有 US AQI，故仅该卡显示空气段，其余不编造、直接省略。
    private func conditionRow(_ place: Place, summary: CitySummary?) -> some View {
        HStack(spacing: 6) {
            WeatherIcon(code: summary?.weatherCode,
                        isDay: summary?.isDay ?? true, size: 18,
                        onLightBackground: !palette.isDark)
            Text(conditionText(summary))
                .font(.system(size: 16))
                .foregroundStyle(palette.ink.opacity(0.85))
            if let aqi = usAQI(for: place) {
                Text("· 空气\(Format.aqiLevel(aqi)) \(Int(aqi.rounded())) US AQI")
                    .font(.system(size: 16).monospacedDigit())
                    .foregroundStyle(palette.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    private func conditionText(_ summary: CitySummary?) -> String {
        guard let summary else { return "正在获取…" }
        switch summary.weatherCode {
        case 0, 1: return summary.isDay ? "晴朗" : "晴"
        case 2: return "多云"
        case 3: return "阴天"
        default: return WeatherCodeInfo.text(summary.weatherCode)
        }
    }

    private func usAQI(for place: Place) -> Double? {
        guard case .loaded(let bundle) = viewModel.state,
              bundle.place.favoriteKey == place.favoriteKey else { return nil }
        return bundle.airQuality?.usAQI
    }

    /// 从未定位成功时的占位卡：点击定位并切过去（样式同城市卡）。
    private var locateCard: some View {
        Button {
            guard editMode != .active else { return }
            dismiss()
            Task { await viewModel.locate() }
        } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 7) {
                        Text("我的位置")
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(palette.ink)
                        Image(systemName: "location.north.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(palette.accent)
                            .rotationEffect(.degrees(45))
                    }
                    Text(Self.timeFormatter.string(from: now))
                        .font(.system(size: 16))
                        .foregroundStyle(palette.secondary)
                    Text("尚未定位，点击获取当前位置天气")
                        .font(.system(size: 16))
                        .foregroundStyle(palette.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "location.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(palette.accent)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(colors: palette.cardGradient(code: nil, isDay: true),
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 24, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(palette.hairline)
            }
            .shadow(color: Color.black.opacity(palette.isDark ? 0 : 0.04),
                    radius: 8, y: 2)
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: 搜索结果

    /// 结果白卡列表（照截图）：地名粗、副行省·中国灰、右时间灰，行间细分隔线。
    private var searchResults: some View {
        ScrollView {
            VStack(spacing: 0) {
                if isSearching {
                    HStack(spacing: 10) {
                        ProgressView().tint(palette.accent)
                        Text("搜索中…").foregroundStyle(palette.secondary)
                        Spacer()
                    }
                    .padding(18)
                } else if let searchError {
                    Text(searchError)
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18)
                } else if !results.isEmpty {
                    ForEach(Array(results.enumerated()), id: \.offset) { index, place in
                        if index > 0 {
                            Divider()
                                .overlay(palette.hairline)
                                .padding(.leading, 18)
                        }
                        searchRow(place)
                    }
                } else if keyword.trimmingCharacters(in: .whitespaces).count >= 2 {
                    Text("没有找到这个城市，换个写法试试（如「巴中」「成都」）。")
                        .foregroundStyle(palette.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18)
                } else {
                    Text("输入城市名搜索，如：巴中、成都、北京、东京。")
                        .foregroundStyle(palette.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18)
                }
            }
            .background(palette.card,
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(palette.hairline)
            }
            .shadow(color: Color.black.opacity(palette.isDark ? 0 : 0.04),
                    radius: 8, y: 2)
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func searchRow(_ place: Place) -> some View {
        Button {
            // 点选添加（已收藏不重复加）并切换过去、关闭城市管理。
            if viewModel.locatedPlace?.favoriteKey == place.favoriteKey,
               let located = viewModel.locatedPlace {
                dismiss()
                Task { await viewModel.select(located) }
            } else {
                viewModel.addFavorite(place)
                dismiss()
                Task {
                    await viewModel.select(place)
                    await viewModel.refreshCitySummaries()
                }
            }
        } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(place.name)
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(palette.ink)
                            .lineLimit(1)
                        if viewModel.isFavorite(place) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(palette.accent)
                        }
                    }
                    if let detail = place.detail, !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 15))
                            .foregroundStyle(palette.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                // Place 无时区字段，先显示当前时间（截图同为当地时间列）。
                Text(Self.timeFormatter.string(from: now))
                    .font(.system(size: 16).monospacedDigit())
                    .foregroundStyle(palette.tertiary)
                    .frame(width: 64, alignment: .leading)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 输入防抖 400ms 再发搜索请求（原有逻辑）。
    private func scheduleSearch(_ text: String) {
        searchTask?.cancel()
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 else {
            results = []
            searchError = nil
            isSearching = false
            return
        }
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            isSearching = true
            searchError = nil
            do {
                results = try await viewModel.search(keyword: trimmed)
            } catch {
                if !Task.isCancelled {
                    searchError = "搜索失败：\(error.localizedDescription)"
                }
            }
            isSearching = false
        }
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()
}

/// 兼容旧入口：城市搜索已并入城市管理同 sheet，单独打开时直接呈现城市管理。
struct CitySearchView: View {
    @ObservedObject var viewModel: WeatherViewModel

    var body: some View {
        CityListView(viewModel: viewModel)
    }
}
