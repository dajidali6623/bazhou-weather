import SwiftUI

/// 多城市页（参考天迹城市列表）：定位城市置顶 + 收藏城市透明玻璃卡片，
/// 每张显示当前温度/天气/今日高低温/更新时间；点卡片切换城市，
/// 「+」搜索添加，左滑删除，「排序」拖动调整顺序（即主页左右滑切换顺序）。
/// 打开时先显示缓存摘要，再一次请求批量刷新全部城市。
struct CityListView: View {
    @ObservedObject var viewModel: WeatherViewModel
    @Environment(\.dismiss) private var dismiss
    /// 夜晚模式（系统深色/始终深色）：背景切夜空、玻璃加深。
    @Environment(\.isNightAppearance) private var isNight
    @State private var showSearch = false
    @State private var editMode: EditMode = .inactive

    /// 背景跟随当前城市天气场景，卡片透明透出背景。
    private var backgroundCode: Int? {
        if case .loaded(let bundle) = viewModel.state {
            return bundle.main.current?.weatherCode
        }
        return viewModel.cachedSnapshot?.weatherCode
    }

    /// 外观昼夜跟随系统深色模式，不按当地日出日落。
    private var backgroundIsDay: Bool { !isNight }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let located = viewModel.locatedPlace {
                        cityCard(located, isLocated: true)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 6, leading: 18,
                                                      bottom: 6, trailing: 18))
                    } else {
                        locateCard
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 6, leading: 18,
                                                      bottom: 6, trailing: 18))
                    }
                }

                Section {
                    ForEach(viewModel.favorites) { place in
                        cityCard(place, isLocated: false)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 6, leading: 18,
                                                      bottom: 6, trailing: 18))
                    }
                    .onDelete { viewModel.removeFavorites(at: $0) }
                    .onMove { viewModel.moveFavorites(from: $0, to: $1) }
                }

                if viewModel.favorites.isEmpty {
                    Text("还没有收藏城市，点右上角「+」搜索添加。")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.secondaryInk)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }

                Text("左滑可删除 · 点「排序」拖动调整顺序 · 主页边缘左右滑切换城市")
                    .font(.caption)
                    .foregroundStyle(AppTheme.tertiaryInk)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background {
                AnimatedWeatherBackground(weatherCode: backgroundCode,
                                          isDay: backgroundIsDay,
                                          mode: .backgroundOnly)
            }
            .environment(\.editMode, $editMode)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top) { header }
            .sheet(isPresented: $showSearch, onDismiss: {
                Task { await viewModel.refreshCitySummaries() }
            }) {
                CitySearchView(viewModel: viewModel)
                    // 添加城市页跟随外观，与设置页一致。
                    .environment(\.colorScheme, isNight ? .dark : .light)
                    .environment(\.isNightAppearance, isNight)
                    .preferredColorScheme(isNight ? .dark : .light)
            }
            .task { await viewModel.refreshCitySummaries() }
            .refreshable { await viewModel.refreshCitySummaries() }
        }
        .foregroundStyle(AppTheme.ink)
    }

    /// 顶部栏：返回、标题、排序、添加（参考截图布局）。
    private var header: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppTheme.ink)
                    .frame(width: 48, height: 48)
                    .glassCircle(interactive: true)
            }
            .buttonStyle(GlassButtonStyle())
            .accessibilityLabel("返回")

            Spacer()
            Text("城市")
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.ink)
            Spacer()

            if viewModel.favorites.count > 1 {
                Button {
                    withAnimation {
                        editMode = editMode == .active ? .inactive : .active
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 13, weight: .semibold))
                        Text(editMode == .active ? "完成" : "排序")
                            .font(.subheadline.weight(.medium))
                    }
                    .foregroundStyle(AppTheme.ink)
                    .padding(.horizontal, 14)
                    .frame(height: 40)
                    .glassCapsule(interactive: true)
                }
                .buttonStyle(GlassButtonStyle())
            }

            Button { showSearch = true } label: {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(AppTheme.ink)
                    .frame(width: 48, height: 48)
                    .glassCircle(interactive: true)
            }
            .buttonStyle(GlassButtonStyle())
            .accessibilityLabel("添加城市")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .background {
            LinearGradient(colors: [Color.black.opacity(0.28),
                                    Color.black.opacity(0)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .top)
        }
    }

    /// 城市卡片：左城市名/天气/更新时间，右图标 + 大温度。
    /// 当前正在看的城市橙边 + 对勾标记（参考截图）。
    private func cityCard(_ place: Place, isLocated: Bool) -> some View {
        let summary = viewModel.citySummaries[place.favoriteKey]
        let isCurrent = viewModel.place.favoriteKey == place.favoriteKey
        return Button {
            dismiss()
            Task { await viewModel.select(place) }
        } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(isLocated ? "我的位置" : place.name)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(AppTheme.ink)
                            .lineLimit(1)
                        if isLocated {
                            Circle().fill(Color.orange)
                                .frame(width: 7, height: 7)
                            Text("定位")
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.secondaryInk)
                        }
                        if isCurrent {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(Color.orange)
                        }
                    }
                    Text(conditionLine(place, summary: summary, isLocated: isLocated))
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.secondaryInk)
                        .lineLimit(1)
                    Text(updateLine(summary))
                        .font(.caption)
                        .foregroundStyle(AppTheme.tertiaryInk)
                }
                Spacer(minLength: 8)
                WeatherIcon(code: summary?.weatherCode,
                            isDay: summary?.isDay ?? true, size: 30)
                Text(Format.temp(summary?.temperature))
                    .font(.system(size: 44, weight: .thin, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.ink)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(cornerRadius: 26)
            .overlay {
                if isCurrent {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(Color.orange.opacity(0.85), lineWidth: 1.6)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    /// 从未定位成功时的占位卡：点击定位并切过去。
    private var locateCard: some View {
        Button {
            dismiss()
            Task { await viewModel.locate() }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("我的位置")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(AppTheme.ink)
                        Circle().fill(Color.orange).frame(width: 7, height: 7)
                        Text("定位")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.secondaryInk)
                    }
                    Text("尚未定位，点击获取当前位置天气")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.secondaryInk)
                }
                Spacer()
                Image(systemName: "location.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(AppTheme.accent)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(cornerRadius: 26)
            .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func conditionLine(_ place: Place, summary: CitySummary?,
                               isLocated: Bool) -> String {
        var parts: [String] = []
        if isLocated { parts.append(place.name) }
        if let summary {
            var condition = WeatherCodeInfo.text(summary.weatherCode)
            if !summary.isDay, summary.weatherCode == 0 || summary.weatherCode == 1 {
                condition += "（夜间）"
            }
            parts.append(condition)
            if summary.high != nil || summary.low != nil {
                parts.append("\(Format.temp(summary.low)) ~ \(Format.temp(summary.high))")
            }
        } else if !isLocated, let detail = place.detail, !detail.isEmpty {
            parts.append(detail)
        }
        return parts.isEmpty ? "正在获取…" : parts.joined(separator: " · ")
    }

    private func updateLine(_ summary: CitySummary?) -> String {
        guard let summary else { return "暂无数据" }
        let time = summary.fetchedAt.formatted(date: .omitted, time: .shortened)
        return "\(time) 更新"
    }
}

/// 城市搜索添加（支持中文名）：点结果加入收藏列表并回到城市页。
struct CitySearchView: View {
    @ObservedObject var viewModel: WeatherViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var keyword = ""
    @State private var results: [Place] = []
    @State private var isSearching = false
    @State private var searchError: String?
    @State private var searchTask: Task<Void, Never>?

    /// 跟随外观：深色时深底白字、浅色时浅底黑字，
    /// 颜色按 isNightAppearance 解析，不写死浅色。
    @Environment(\.isNightAppearance) private var isNight
    private var ink: Color { isNight ? .white : .black }
    private var subInk: Color {
        isNight ? Color(white: 0.68) : Color(white: 0.38)
    }
    private var pageBG: Color {
        isNight ? Color(red: 0.11, green: 0.11, blue: 0.12)
                : Color(red: 0.96, green: 0.96, blue: 0.97)
    }
    private var rowBG: Color {
        isNight ? Color(red: 0.17, green: 0.17, blue: 0.18) : .white
    }

    var body: some View {
        NavigationStack {
            List {
                if isSearching {
                    HStack {
                        ProgressView().tint(ink)
                        Text("搜索中…").foregroundStyle(subInk)
                    }
                    .listRowBackground(rowBG)
                } else if let searchError {
                    Text(searchError).foregroundStyle(.orange)
                        .listRowBackground(rowBG)
                } else if !results.isEmpty {
                    Section {
                        ForEach(results) { place in
                            placeRow(place)
                                .listRowBackground(rowBG)
                        }
                    } header: {
                        Text("搜索结果（点按添加）")
                            .foregroundStyle(subInk)
                    }
                } else if keyword.trimmingCharacters(in: .whitespaces).count >= 2 {
                    Text("没有找到这个城市，换个写法试试（如「巴中」「成都」）。")
                        .foregroundStyle(subInk)
                        .listRowBackground(rowBG)
                } else {
                    Text("输入城市名搜索，如：巴中、成都、北京、东京。")
                        .foregroundStyle(subInk)
                        .listRowBackground(rowBG)
                }
            }
            .scrollContentBackground(.hidden)
            .background(pageBG)
            .navigationTitle("添加城市")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(pageBG, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(isNight ? .dark : .light, for: .navigationBar)
            .searchable(text: $keyword, prompt: "搜索城市，如：巴中、成都、北京")
            .onChange(of: keyword) { _, newValue in
                scheduleSearch(newValue)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .foregroundStyle(ink)
                }
            }
        }
        .background(pageBG)
        .foregroundStyle(ink)
        .tint(ink)
    }

    private func placeRow(_ place: Place) -> some View {
        Button {
            viewModel.addFavorite(place)
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name).foregroundStyle(ink)
                    if let detail = place.detail, !detail.isEmpty {
                        Text(detail).font(.caption).foregroundStyle(subInk)
                    }
                }
                Spacer()
                Image(systemName: viewModel.isFavorite(place)
                      ? "checkmark.circle.fill" : "plus.circle")
                    .foregroundStyle(viewModel.isFavorite(place) ? .green : subInk)
            }
        }
    }

    /// 输入防抖 400ms 再发搜索请求。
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
}
