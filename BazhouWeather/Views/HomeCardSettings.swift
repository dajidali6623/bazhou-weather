import SwiftUI

/// 首页可自定义的卡片种类。当前天气头部不算卡片，不在此列、不可删。
enum HomeCard: String, CaseIterable, Codable, Identifiable {
    case modelComparison
    case minuteRain
    case hourly
    case daily
    case airQuality
    case wind
    case sun
    case lifeIndex
    case details

    var id: String { rawValue }

    var title: String {
        switch self {
        case .modelComparison: return "智能预报"
        case .minuteRain: return "降水预报"
        case .hourly: return "逐小时预报"
        case .daily: return "10 天预报"
        case .airQuality: return "空气质量"
        case .wind: return "风"
        case .sun: return "日出日落"
        case .lifeIndex: return "生活指数"
        case .details: return "天气详情"
        }
    }

    var subtitle: String {
        switch self {
        case .modelComparison: return "数据源说明（纯彩云）"
        case .minuteRain: return "降雨/降雪预报：累计量、开始·最强·停止与逐小时降水量柱，配彩云 Token 附分钟级降水图（有雨/雪时才显示并自动置顶）"
        case .hourly: return "未来 24 小时逐小时预报"
        case .daily: return "未来 10 天温度区间"
        case .airQuality: return "US AQI 等级、彩色指示条与 PM2.5（默认显示）"
        case .wind: return "风速、风向与阵风"
        case .sun: return "日出、日落与白昼时长（与生活指数并排半宽）"
        case .lifeIndex: return "穿衣、洗车与感冒提示（与日出日落并排半宽）"
        case .details: return "苹果式双列网格：紫外线、日出日落、风、降水、体感、湿度、能见度、气压、空气质量"
        }
    }

    var systemImage: String {
        switch self {
        case .modelComparison: return "sparkles"
        case .minuteRain: return "cloud.rain"
        case .hourly: return "chart.xyaxis.line"
        case .daily: return "calendar"
        case .airQuality: return "aqi.medium"
        case .wind: return "wind"
        case .sun: return "sunrise"
        case .lifeIndex: return "heart"
        case .details: return "square.grid.2x2"
        }
    }
}

/// 单张卡片的配置：种类 + 是否显示。数组顺序即首页顺序。
struct HomeCardConfig: Codable, Identifiable, Equatable {
    var card: HomeCard
    var isVisible: Bool

    var id: String { card.id }
}

/// 首页卡片配置存储：顺序与可见性持久化到 UserDefaults。
final class HomeCardStore: ObservableObject {
    @Published private(set) var configs: [HomeCardConfig]

    private static let defaultsKey = "homeCards.v3.apple"

    /// 苹果天气式默认顺序：空气质量 → 小时 → 10 日 → 详情网格；
    /// 降水卡有雨时自动置顶到空气质量之前。空气质量默认显示（da 2026-12-28 明确，
    /// 不要藏在自定义里）；风/日出日落已并入详情网格，独立卡与智能预报默认隐藏。
    static var defaultConfigs: [HomeCardConfig] {
        [
            HomeCardConfig(card: .minuteRain, isVisible: true),
            HomeCardConfig(card: .airQuality, isVisible: true),
            HomeCardConfig(card: .hourly, isVisible: true),
            HomeCardConfig(card: .daily, isVisible: true),
            HomeCardConfig(card: .details, isVisible: true),
            HomeCardConfig(card: .wind, isVisible: false),
            HomeCardConfig(card: .sun, isVisible: false),
            HomeCardConfig(card: .lifeIndex, isVisible: false),
            HomeCardConfig(card: .modelComparison, isVisible: false)
        ]
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let saved = try? JSONDecoder().decode([HomeCardConfig].self, from: data),
           !saved.isEmpty {
            // 合并：已保存的按原顺序保留，新增卡片种类自动补到末尾并默认显示，
            // 这样以后加新卡片老用户也能看到。
            var merged = saved
            for card in HomeCard.allCases where !merged.contains(where: { $0.card == card }) {
                // 插到默认顺序中前一张卡之后（如生活指数紧跟日出日落，
                // 保证半宽双卡并排），找不到前任才追加到末尾。
                let all = HomeCard.allCases
                if let ownIndex = all.firstIndex(of: card), ownIndex > 0,
                   let predecessor = merged.firstIndex(where: { $0.card == all[ownIndex - 1] }) {
                    merged.insert(HomeCardConfig(card: card, isVisible: true),
                                  at: predecessor + 1)
                } else {
                    merged.append(HomeCardConfig(card: card, isVisible: true))
                }
            }
            configs = merged
        } else {
            configs = Self.defaultConfigs
        }
    }

    /// 首页实际渲染的卡片（按顺序、只含显示的）。
    var visibleCards: [HomeCard] {
        configs.filter(\.isVisible).map(\.card)
    }

    func setVisible(_ visible: Bool, for card: HomeCard) {
        guard let index = configs.firstIndex(where: { $0.card == card }) else { return }
        configs[index].isVisible = visible
        save()
    }

    func move(fromOffsets: IndexSet, toOffset: Int) {
        configs.move(fromOffsets: fromOffsets, toOffset: toOffset)
        save()
    }

    func resetToDefault() {
        configs = Self.defaultConfigs
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(configs) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }
}

/// 首页卡片布局页（晚霞白卡风，深浅跟随外观）：开关显示/隐藏 + 拖动排序 + 恢复默认。
struct HomeCardSettingsView: View {
    @ObservedObject var store: HomeCardStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var showResetConfirm = false

    private var isDark: Bool { colorScheme == .dark }
    private var pageBackground: Color {
        isDark ? Color(red: 0.07, green: 0.09, blue: 0.13)
               : Color(red: 0.90, green: 0.93, blue: 0.96)
    }
    private var cardBackground: Color {
        isDark ? Color(red: 0.15, green: 0.17, blue: 0.21) : .white
    }
    private var ink: Color {
        isDark ? .white : Color(red: 0.07, green: 0.09, blue: 0.12)
    }
    private var secondary: Color {
        isDark ? Color.white.opacity(0.62)
               : Color(red: 0.42, green: 0.47, blue: 0.53)
    }
    private var accent: Color { Color(red: 0.10, green: 0.66, blue: 0.57) }

    var body: some View {
        List {
            Section {
                ForEach(store.configs) { config in
                    HStack(spacing: 12) {
                        Image(systemName: config.card.systemImage)
                            .foregroundStyle(accent)
                            .frame(width: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(config.card.title)
                                .foregroundStyle(ink)
                            Text(config.card.subtitle)
                                .font(.caption)
                                .foregroundStyle(secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { config.isVisible },
                            set: { store.setVisible($0, for: config.card) }
                        ))
                        .labelsHidden()
                        .tint(accent)
                    }
                    .opacity(config.isVisible ? 1 : 0.45)
                    .listRowBackground(cardBackground)
                }
                .onMove { store.move(fromOffsets: $0, toOffset: $1) }
            } header: {
                Text("首页卡片")
                    .foregroundStyle(secondary)
            } footer: {
                Text("打开开关显示、关掉隐藏；点右上角「编辑」后拖动右侧把手可调整顺序。当前天气头部固定显示，不可删除。降水预报卡片只在有明显降雨时出现，配了彩云 Token 会附分钟级降水图。也可以在首页长按任意卡片直接隐藏。")
                    .foregroundStyle(secondary)
            }

            Section {
                Button("恢复默认", role: .destructive) {
                    showResetConfirm = true
                }
                .listRowBackground(cardBackground)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(pageBackground.ignoresSafeArea())
        .navigationTitle("首页卡片布局")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(pageBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
                    .foregroundStyle(ink)
            }
        }
        .confirmationDialog("恢复默认卡片顺序与显示？",
                            isPresented: $showResetConfirm,
                            titleVisibility: .visible) {
            Button("恢复默认", role: .destructive) { store.resetToDefault() }
            Button("取消", role: .cancel) {}
        }
    }
}
