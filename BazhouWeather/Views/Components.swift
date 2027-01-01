import SwiftUI
import UIKit

/// 外观模式：默认跟随 iOS 系统深色模式（系统切深色，App 进夜晚模式：
/// 深海军蓝星空背景、深灰蓝卡片、白字）；也可手动始终浅/深。
/// 不按日出日落自动切换。
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "始终浅色"
        case .dark: return "始终深色（夜晚）"
        }
    }

    /// 是否夜晚：跟随系统看系统 colorScheme，手动模式直接定。
    func isNight(systemScheme: ColorScheme) -> Bool {
        switch self {
        case .system: return systemScheme == .dark
        case .light: return false
        case .dark: return true
        }
    }
}

/// 夜晚外观标记：由 ContentView 按外观模式 + 系统 colorScheme 解析后注入，
/// 背景/图标据此切夜空与月亮；文字与卡片颜色走 AppTheme 动态色，
/// 跟随 SwiftUI 注入的 colorScheme（手动浅/深也一致）。
private struct NightAppearanceKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var isNightAppearance: Bool {
        get { self[NightAppearanceKey.self] }
        set { self[NightAppearanceKey.self] = newValue }
    }
}

/// 极简模式视觉语言（晚霞天气式）：浅色淡蓝灰/奶油渐变底 + 白卡黑字，
/// 深色深海军蓝底 + 深灰蓝卡白字。全部动态色，浅/深自动切换，
/// 各处静态引用 AppTheme 的旧代码无需逐处改。
enum AppTheme {
    private static func dynamic(light: (Double, Double, Double, Double),
                                dark: (Double, Double, Double, Double)) -> Color {
        Color(uiColor: UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: c.3)
        })
    }

    /// 主文字：浅色近黑、深色白。
    static let ink = dynamic(light: (0.07, 0.10, 0.14, 1),
                             dark: (1, 1, 1, 1))
    /// 次级文字/标签：浅色蓝灰、深色半透明白。
    static let secondaryInk = dynamic(light: (0.36, 0.43, 0.52, 1),
                                      dark: (1, 1, 1, 0.72))
    static let tertiaryInk = dynamic(light: (0.55, 0.62, 0.70, 1),
                                     dark: (1, 1, 1, 0.50))
    static let accent = dynamic(light: (0.08, 0.42, 0.82, 1),
                                dark: (0.55, 0.82, 1.0, 1))
    /// 轨道/占位淡色。
    static let paleBlue = dynamic(light: (0.45, 0.58, 0.72, 0.22),
                                  dark: (1, 1, 1, 0.16))
    static let pageTop = dynamic(light: (0.86, 0.91, 0.95, 1),
                                 dark: (0.04, 0.09, 0.20, 1))
    static let pageBottom = dynamic(light: (0.94, 0.96, 0.97, 1),
                                    dark: (0.03, 0.06, 0.14, 1))
    static let hairline = dynamic(light: (0.10, 0.16, 0.24, 0.09),
                                  dark: (1, 1, 1, 0.13))
    /// 白卡底：浅色近不透明白、深色深灰蓝。
    static let cardFill = dynamic(light: (1, 1, 1, 0.97),
                                  dark: (0.08, 0.11, 0.17, 0.97))
    /// 卡内小块/选中列底：浅灰蓝、深色微亮。
    static let mutedFill = dynamic(light: (0.93, 0.96, 0.98, 1),
                                   dark: (1, 1, 1, 0.09))
    /// 圆形玻璃按钮底：半透明白（透出背景渐变），深色半透明深蓝。
    static let glassFill = dynamic(light: (1, 1, 1, 0.55),
                                   dark: (0.16, 0.23, 0.36, 0.55))
    static let glassBorder = dynamic(light: (1, 1, 1, 0.75),
                                     dark: (1, 1, 1, 0.28))
    static let cardShadow = dynamic(light: (0.25, 0.38, 0.52, 0.10),
                                    dark: (0, 0, 0, 0.35))
}

/// 卡片染色：accent 给图标/强调（浅底可读的深一档），pale/paler 兼容保留。
struct CardTint {
    var accent: Color
    var pale: Color
    var paler: Color

    static let blue = CardTint(
        accent: Color(red: 0.10, green: 0.45, blue: 0.88),
        pale: Color(red: 0.86, green: 0.92, blue: 0.98),
        paler: Color(red: 0.94, green: 0.97, blue: 1.00))
    static let orange = CardTint(
        accent: Color(red: 0.92, green: 0.48, blue: 0.10),
        pale: Color(red: 0.98, green: 0.90, blue: 0.80),
        paler: Color(red: 0.99, green: 0.95, blue: 0.90))
    static let teal = CardTint(
        accent: Color(red: 0.05, green: 0.58, blue: 0.60),
        pale: Color(red: 0.82, green: 0.93, blue: 0.94),
        paler: Color(red: 0.92, green: 0.97, blue: 0.97))
    static let purple = CardTint(
        accent: Color(red: 0.45, green: 0.35, blue: 0.88),
        pale: Color(red: 0.90, green: 0.87, blue: 0.97),
        paler: Color(red: 0.95, green: 0.94, blue: 0.99))
    static let green = CardTint(
        accent: Color(red: 0.10, green: 0.62, blue: 0.30),
        pale: Color(red: 0.85, green: 0.94, blue: 0.87),
        paler: Color(red: 0.93, green: 0.98, blue: 0.94))
    static let yellow = CardTint(
        accent: Color(red: 0.85, green: 0.60, blue: 0.05),
        pale: Color(red: 0.98, green: 0.93, blue: 0.78),
        paler: Color(red: 0.99, green: 0.97, blue: 0.90))
    static let grayBlue = CardTint(
        accent: Color(red: 0.38, green: 0.50, blue: 0.64),
        pale: Color(red: 0.87, green: 0.91, blue: 0.95),
        paler: Color(red: 0.94, green: 0.96, blue: 0.98))
    static let pink = CardTint(
        accent: Color(red: 0.88, green: 0.32, blue: 0.45),
        pale: Color(red: 0.98, green: 0.88, blue: 0.91),
        paler: Color(red: 0.99, green: 0.94, blue: 0.96))
    static let indigo = CardTint(
        accent: Color(red: 0.30, green: 0.40, blue: 0.88),
        pale: Color(red: 0.87, green: 0.89, blue: 0.98),
        paler: Color(red: 0.94, green: 0.95, blue: 0.99))
}

/// 卡片入场动画：依次淡入上移。
struct CardEntrance: ViewModifier {
    var index: Int
    var appeared: Bool
    /// 首屏入场播完后禁用：LazyVStack 滚动中新插入的卡片不再逐张做
    /// 淡入上移动画，避免滚动时卡片「飘」着进来显得卡顿。
    var enabled: Bool = true
    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 18)
                .animation(.spring(response: 0.55, dampingFraction: 0.85)
                    .delay(Double(index) * 0.07), value: appeared)
        } else {
            content
        }
    }
}

extension View {
    func cardEntrance(_ index: Int, appeared: Bool, enabled: Bool = true) -> some View {
        modifier(CardEntrance(index: index, appeared: appeared, enabled: enabled))
    }
}

/// 卡片/按钮底材质（晚霞式）：普通卡为近不透明白卡（深色深灰蓝卡），
/// 极淡阴影 + 发丝边；交互按钮为圆形玻璃（半透明 + 亮边）。
/// 不用实时模糊，静态填充保滚动流畅。fillColors/tint 仅兼容旧签名，不再染色卡底。
struct LiquidGlass<S: InsettableShape>: ViewModifier {
    var shape: S
    var interactive: Bool = false
    var fillColors: [Color] = []
    var castsShadow: Bool = true

    @ViewBuilder
    func body(content: Content) -> some View {
        if interactive {
            content
                .background { shape.fill(AppTheme.glassFill) }
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(colors: [AppTheme.glassBorder,
                                                AppTheme.hairline],
                                       startPoint: .top, endPoint: .bottom),
                        lineWidth: 0.8)
                }
                .shadow(color: AppTheme.cardShadow, radius: 8, y: 3)
        } else {
            content
                .background { shape.fill(AppTheme.cardFill) }
                .overlay { shape.strokeBorder(AppTheme.hairline, lineWidth: 0.7) }
                .shadow(color: castsShadow ? AppTheme.cardShadow : Color.clear,
                        radius: castsShadow ? 12 : 0, y: castsShadow ? 4 : 0)
        }
    }
}

extension View {
    /// 白卡（圆角默认 24）。tint/strongTint 兼容旧调用，卡底统一白/深灰蓝。
    func glassCard(cornerRadius: CGFloat = 24, castsShadow: Bool = true,
                   tint: CardTint? = nil, strongTint: Bool = false) -> some View {
        _ = (tint, strongTint)
        return modifier(LiquidGlass(
            shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            castsShadow: castsShadow))
    }

    /// 胶囊标签：浅灰蓝小块底（深色微亮），非交互时不投阴影。
    func glassCapsule(interactive: Bool = false, tint: CardTint? = nil) -> some View {
        _ = tint
        if interactive {
            return AnyView(modifier(LiquidGlass(
                shape: Capsule(style: .continuous), interactive: true)))
        }
        return AnyView(
            background { Capsule(style: .continuous).fill(AppTheme.mutedFill) }
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(AppTheme.hairline, lineWidth: 0.7)
                })
    }

    /// 玻璃圆形（顶部按钮 / 图标底）。
    func glassCircle(interactive: Bool = false, tint: CardTint? = nil) -> some View {
        _ = tint
        return modifier(LiquidGlass(shape: Circle(), interactive: interactive,
                                    castsShadow: interactive))
    }
}

/// 按钮按压反馈：轻微缩放，弹性回弹，克制不花哨。
struct GlassButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.32, dampingFraction: 0.62),
                       value: configuration.isPressed)
    }
}

/// 通用卡片容器（晚霞式）：左图标 + 粗标题，右侧 trailing 小字
/// （有 trailingAction 时整行右侧可点，样式「详情 >」），白卡圆角 24。
struct Card<Content: View>: View {
    var title: String? = nil
    var systemImage: String? = nil
    /// 标题后灰色副题（如日出卡「· 距日落 8 小时 52 分」）。
    var subtitle: String? = nil
    /// 标题行右侧小字（如「详情」「10 天详情」「累计 6.0 mm」）。
    var trailing: String? = nil
    /// 右侧点击动作；非 nil 时 trailing 后带 chevron 且可点。
    var trailingAction: (() -> Void)? = nil
    /// 半宽双卡并排时撑满同行高度，两张卡上下边缘对齐。
    var fillsHeight: Bool = false
    var tint: CardTint = .blue
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                HStack(spacing: 6) {
                    if let systemImage {
                        Image(systemName: systemImage)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AppTheme.secondaryInk)
                    }
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AppTheme.ink)
                        .lineLimit(1)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 14))
                            .foregroundStyle(AppTheme.tertiaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 4)
                    if let trailing {
                        if let trailingAction {
                            Button(action: trailingAction) {
                                HStack(spacing: 2) {
                                    Text(trailing)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                .font(.system(size: 15))
                                .foregroundStyle(AppTheme.secondaryInk)
                                .lineLimit(1)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(title)\(trailing)")
                        } else {
                            Text(trailing)
                                .font(.system(size: 14))
                                .foregroundStyle(AppTheme.secondaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                }
            }
            content
        }
        .frame(maxWidth: .infinity,
               maxHeight: fillsHeight ? CGFloat.infinity : nil,
               alignment: .topLeading)
        .padding(16)
        .foregroundStyle(AppTheme.ink)
        .glassCard(cornerRadius: 24)
    }
}

/// 详情小卡（晚霞式双列）：灰图标+标签+右 chevron、大数值+小单位、
/// 说明小字、底部发丝线 + 脚注。整卡可点由外层 Button 包裹。
struct DetailCell: View {
    var systemImage: String
    var label: String
    var value: String
    var unit: String? = nil
    var subValue: String? = nil
    var footer: String? = nil
    var tint: CardTint = .blue
    /// 右上是否显示 chevron（可点进详情时 true）。
    var showsChevron: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: .semibold))
                Text(label)
                    .font(.system(size: 14, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if showsChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppTheme.tertiaryInk)
                }
            }
            .foregroundStyle(AppTheme.secondaryInk)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 34, weight: .medium))
                    .foregroundStyle(AppTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                if let unit {
                    Text(unit)
                        .font(.system(size: 15))
                        .foregroundStyle(AppTheme.secondaryInk)
                        .lineLimit(1)
                }
            }
            .monospacedDigit()
            Text(subValue ?? " ")
                .font(.system(size: 14))
                .foregroundStyle(AppTheme.secondaryInk)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .opacity(subValue == nil ? 0 : 1)
            Spacer(minLength: 4)
            if let footer {
                Divider().overlay(AppTheme.hairline)
                Text(footer)
                    .font(.system(size: 13))
                    .foregroundStyle(AppTheme.tertiaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 124, maxHeight: .infinity,
               alignment: .topLeading)
        .padding(16)
        .glassCard(cornerRadius: 24)
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// 数据源颜色圆点。
struct SourceDot: View {
    var color: Color
    var body: some View {
        Circle().fill(color).frame(width: 9, height: 9)
    }
}

// MARK: - 通用指标详情页（晚霞详情式）

/// 详情页一行：左标签、右数值、数值下/旁小字。
struct DetailRowData: Identifiable {
    var id: String
    var label: String
    var value: String
    var sub: String? = nil
    var systemImage: String? = nil
    var weatherCode: Int? = nil
    var isDay: Bool = true
}

/// 详情页柱状图一根柱：标签、数值文字、0~1 高度占比。
struct DetailBarData: Identifiable {
    var id: String
    var label: String
    var valueText: String
    var fraction: Double
    var color: Color = AppTheme.accent
}

/// 指标详情 sheet：大数值 + 说明 + 逐小时柱图（可选）+ 逐小时/逐日列表。
/// 数据全部由调用方从 bundle 现有字段组装，无数据时 rows 为空显示「暂无数据」。
struct MetricDetailSheet: View {
    var title: String
    var systemImage: String
    var bigValue: String
    var bigUnit: String? = nil
    var subtitle: String? = nil
    var explanation: String? = nil
    var barsTitle: String? = nil
    var bars: [DetailBarData] = []
    var rowsTitle: String? = nil
    var rows: [DetailRowData] = []
    var footerNote: String? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isNightAppearance) private var isNight

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    header
                    if !bars.isEmpty {
                        Card(title: barsTitle ?? "逐小时", systemImage: "chart.bar.fill") {
                            barChart
                        }
                    }
                    Card(title: rowsTitle ?? "详情", systemImage: "list.bullet") {
                        if rows.isEmpty {
                            Text("暂无数据")
                                .foregroundStyle(AppTheme.secondaryInk)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                    rowView(row)
                                    if index < rows.count - 1 {
                                        Divider().overlay(AppTheme.hairline)
                                    }
                                }
                            }
                        }
                    }
                    if let footerNote {
                        Text(footerNote)
                            .font(.caption)
                            .foregroundStyle(AppTheme.tertiaryInk)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background {
                LinearGradient(colors: [AppTheme.pageTop, AppTheme.pageBottom],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            }
            .foregroundStyle(AppTheme.ink)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(AppTheme.secondaryInk)
                            .frame(width: 32, height: 32)
                            .background(AppTheme.mutedFill, in: Circle())
                    }
                    .accessibilityLabel("关闭")
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .environment(\.colorScheme, isNight ? .dark : .light)
        .preferredColorScheme(isNight ? .dark : .light)
    }

    private var header: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .semibold))
                Text(title)
                    .font(.system(size: 15, weight: .medium))
            }
            .foregroundStyle(AppTheme.secondaryInk)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(bigValue)
                    .font(.system(size: 64, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let bigUnit {
                    Text(bigUnit)
                        .font(.system(size: 20))
                        .foregroundStyle(AppTheme.secondaryInk)
                }
            }
            .monospacedDigit()
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 16))
                    .foregroundStyle(AppTheme.secondaryInk)
                    .multilineTextAlignment(.center)
            }
            if let explanation {
                Text(explanation)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.secondaryInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
    }

    private var barChart: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(bars) { bar in
                    VStack(spacing: 4) {
                        Text(bar.valueText)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(AppTheme.secondaryInk)
                            .lineLimit(1)
                            .fixedSize()
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(bar.color.opacity(0.85))
                            .frame(width: 14,
                                   height: 8 + 72 * min(max(bar.fraction, 0), 1))
                        Text(bar.label)
                            .font(.system(size: 10))
                            .foregroundStyle(AppTheme.tertiaryInk)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .frame(width: 34)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func rowView(_ row: DetailRowData) -> some View {
        HStack(spacing: 10) {
            if let code = row.weatherCode {
                WeatherIcon(code: code, isDay: row.isDay, size: 20,
                            onLightBackground: !isNight)
                    .frame(width: 26)
            } else if let systemImage = row.systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 14))
                    .foregroundStyle(AppTheme.secondaryInk)
                    .frame(width: 26)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(row.label)
                    .font(.system(size: 15))
                    .lineLimit(1)
                if let sub = row.sub {
                    Text(sub)
                        .font(.caption)
                        .foregroundStyle(AppTheme.tertiaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            Spacer(minLength: 8)
            Text(row.value)
                .font(.system(size: 16, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }
}

// MARK: - 数据组装小工具（只读 bundle 现有字段，不造数）

extension WeatherBundle {
    /// 从当前小时起的逐小时序列（最多 limit 个），缺值跳过。
    func hourlySeries(_ values: [Double?]?, limit: Int = 72)
        -> [(date: Date, value: Double)] {
        guard let hourly = main.hourly, let currentTime = main.current?.time
        else { return [] }
        let start = hourly.time.firstIndex { $0 >= String(currentTime.prefix(13)) } ?? 0
        return (0..<limit).compactMap { offset in
            let index = start + offset
            guard let key = hourly.time[safe: index],
                  let date = APIDate.parse(key, timeZone: timeZone),
                  let value = values?[safe: index] ?? nil else { return nil }
            return (date, value)
        }
    }

    /// 逐小时行标签：第一个「现在」，其余「HH时」，跨天带日期。
    func hourRowLabel(_ date: Date, isFirst: Bool) -> String {
        if isFirst { return "现在" }
        var calendar = Calendar.current
        calendar.timeZone = timeZone
        if calendar.isDateInToday(date) {
            return APIDate.hourLabel(date, timeZone: timeZone)
        }
        return "\(APIDate.dateLabel(date, timeZone: timeZone)) \(APIDate.hourLabel(date, timeZone: timeZone))"
    }
}

/// 指标等级词（晚霞式短词），只按数值分档，不编造数据。
enum WeatherWords {
    static func feels(_ value: Double?) -> String {
        guard let value else { return "—" }
        switch value {
        case ..<0: return "严寒"
        case ..<6: return "寒冷"
        case ..<12: return "凉"
        case ..<18: return "凉爽"
        case ..<26: return "舒适"
        case ..<32: return "偏热"
        default: return "炎热"
        }
    }

    /// 空气等级词：US AQI 标准（da 定版，不用中国标准），与 Format.aqiLevel 一致。
    static func airShort(_ aqi: Double?) -> String {
        Format.aqiLevel(aqi)
    }

    static func cloud(_ percent: Double?) -> String {
        guard let percent else { return "—" }
        switch percent {
        case ..<10: return "晴空万里"
        case ..<40: return "云量较少"
        case ..<75: return "云层较多"
        case ..<95: return "阴云密布"
        default: return "厚云密布"
        }
    }

    static func visibility(_ km: Double?) -> String {
        guard let km else { return "—" }
        switch km {
        case ..<1: return "很差"
        case ..<5: return "较差"
        case ..<10: return "良好"
        case ..<20: return "很好"
        default: return "极佳"
        }
    }

    static func pressure(_ hpa: Double?) -> String {
        guard let hpa else { return "—" }
        switch hpa {
        case ..<990: return "明显偏低"
        case ..<1005: return "偏低"
        case ..<1020: return "接近标准"
        case ..<1035: return "偏高"
        default: return "明显偏高"
        }
    }

    static func compassPoint(_ degrees: Double?) -> String {
        guard let degrees else { return "—" }
        let names = ["北", "东北", "东", "东南", "南", "西南", "西", "西北"]
        let index = Int((degrees.truncatingRemainder(dividingBy: 360) + 360 + 22.5) / 45) % 8
        return names[index]
    }
}

/// 太阳位置（NOAA 简化式，与 SolarDaylight 同源）：高度角/方位角（度，
/// 方位自北顺时针）。只用于日出与光影卡展示，误差约 1° 内。
enum SolarPosition {
    static func position(date: Date, latitude: Double, longitude: Double)
        -> (altitude: Double, azimuth: Double) {
        let rad = Double.pi / 180
        let julian = date.timeIntervalSince1970 / 86400 + 2440587.5
        let n = julian - 2451545.0
        let meanLongitude = (280.460 + 0.9856474 * n)
            .truncatingRemainder(dividingBy: 360)
        let meanAnomaly = (357.528 + 0.9856003 * n) * rad
        let eclipticLongitude = (meanLongitude
            + 1.915 * sin(meanAnomaly) + 0.020 * sin(2 * meanAnomaly)) * rad
        let obliquity = 23.439 * rad
        let declination = asin(sin(obliquity) * sin(eclipticLongitude))
        let rightAscension = atan2(cos(obliquity) * sin(eclipticLongitude),
                                   cos(eclipticLongitude))
        let gmst = (18.697374558 + 24.06570982441908 * n)
            .truncatingRemainder(dividingBy: 24)
        let localSidereal = (gmst * 15 + longitude) * rad
        var hourAngle = localSidereal - rightAscension
        while hourAngle > Double.pi { hourAngle -= 2 * Double.pi }
        while hourAngle < -Double.pi { hourAngle += 2 * Double.pi }
        let lat = latitude * rad
        let altitude = asin(sin(declination) * sin(lat)
                            + cos(declination) * cos(lat) * cos(hourAngle))
        var azimuth = atan2(sin(hourAngle),
                            cos(hourAngle) * sin(lat)
                                - tan(declination) * cos(lat)) / rad + 180
        azimuth = azimuth.truncatingRemainder(dividingBy: 360)
        if azimuth < 0 { azimuth += 360 }
        return (altitude / rad, azimuth)
    }
}

/// 一次指标详情 sheet 的全部内容（调用方从 bundle 组装后赋值触发弹出）。
struct MetricSheetData: Identifiable {
    var id: String
    var title: String
    var systemImage: String
    var bigValue: String
    var bigUnit: String? = nil
    var subtitle: String? = nil
    var explanation: String? = nil
    var barsTitle: String? = nil
    var bars: [DetailBarData] = []
    var rowsTitle: String? = nil
    var rows: [DetailRowData] = []
    var footerNote: String? = nil
}

extension View {
    /// 统一弹出指标详情 sheet（外观跟随夜晚标记）。
    func metricSheet(item: Binding<MetricSheetData?>,
                     isNight: Bool) -> some View {
        sheet(item: item) { data in
            MetricDetailSheet(title: data.title,
                              systemImage: data.systemImage,
                              bigValue: data.bigValue,
                              bigUnit: data.bigUnit,
                              subtitle: data.subtitle,
                              explanation: data.explanation,
                              barsTitle: data.barsTitle,
                              bars: data.bars,
                              rowsTitle: data.rowsTitle,
                              rows: data.rows,
                              footerNote: data.footerNote)
                .environment(\.isNightAppearance, isNight)
        }
    }
}
