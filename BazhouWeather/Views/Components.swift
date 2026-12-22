import SwiftUI

/// 外观模式：默认跟随 iOS 系统深色模式（系统切深色，App 进夜晚模式：
/// 夜空背景、更深的玻璃卡片、白字、月亮图标）；也可手动始终浅/深。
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
/// 玻璃卡片据此加深，背景/图标据此切夜空与月亮。
private struct NightAppearanceKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var isNightAppearance: Bool {
        get { self[NightAppearanceKey.self] }
        set { self[NightAppearanceKey.self] = newValue }
    }
}

/// 全局透明玻璃视觉语言（参考天迹）：全屏天气场景背景、透明卡片透出背景、白字。
/// 卡片只用低透明白填充 + 亮边描边，不用实时模糊，滚动性能不受影响。
enum AppTheme {
    static let ink = Color.white
    static let secondaryInk = Color.white.opacity(0.84)
    static let tertiaryInk = Color.white.opacity(0.68)
    static let accent = Color(red: 0.55, green: 0.82, blue: 1.0)
    static let paleBlue = Color.white.opacity(0.28)
    static let pageBottom = Color(red: 0.10, green: 0.18, blue: 0.30)
    static let hairline = Color.white.opacity(0.18)
}

/// 卡片染色：accent 给图标（深底提亮版），pale/paler 保留作兼容，
/// 实际卡底为透明玻璃：accent 低透明染色 + 白色低透明填充。
struct CardTint {
    var accent: Color
    var pale: Color
    var paler: Color

    static let blue = CardTint(
        accent: Color(red: 0.45, green: 0.75, blue: 1.0),
        pale: Color(red: 0.86, green: 0.92, blue: 0.98),
        paler: Color(red: 0.94, green: 0.97, blue: 1.00))
    static let orange = CardTint(
        accent: Color(red: 1.0, green: 0.68, blue: 0.35),
        pale: Color(red: 0.98, green: 0.90, blue: 0.80),
        paler: Color(red: 0.99, green: 0.95, blue: 0.90))
    static let teal = CardTint(
        accent: Color(red: 0.35, green: 0.90, blue: 0.92),
        pale: Color(red: 0.82, green: 0.93, blue: 0.94),
        paler: Color(red: 0.92, green: 0.97, blue: 0.97))
    static let purple = CardTint(
        accent: Color(red: 0.75, green: 0.65, blue: 1.0),
        pale: Color(red: 0.90, green: 0.87, blue: 0.97),
        paler: Color(red: 0.95, green: 0.94, blue: 0.99))
    static let green = CardTint(
        accent: Color(red: 0.45, green: 0.90, blue: 0.55),
        pale: Color(red: 0.85, green: 0.94, blue: 0.87),
        paler: Color(red: 0.93, green: 0.98, blue: 0.94))
    static let yellow = CardTint(
        accent: Color(red: 1.0, green: 0.85, blue: 0.35),
        pale: Color(red: 0.98, green: 0.93, blue: 0.78),
        paler: Color(red: 0.99, green: 0.97, blue: 0.90))
    static let grayBlue = CardTint(
        accent: Color(red: 0.75, green: 0.85, blue: 0.95),
        pale: Color(red: 0.87, green: 0.91, blue: 0.95),
        paler: Color(red: 0.94, green: 0.96, blue: 0.98))
    static let pink = CardTint(
        accent: Color(red: 1.0, green: 0.60, blue: 0.72),
        pale: Color(red: 0.98, green: 0.88, blue: 0.91),
        paler: Color(red: 0.99, green: 0.94, blue: 0.96))
    static let indigo = CardTint(
        accent: Color(red: 0.62, green: 0.70, blue: 1.0),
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

/// 液态玻璃材质：半透明模糊 + 边缘高光，让背景天空透过来。
/// iOS 26+ 用系统 glassEffect；低版本用 material + 白色半透明底 +
/// 顶部亮边渐变描边模拟，最低系统版本保持 iOS 17。
struct LiquidGlass<S: InsettableShape>: ViewModifier {
    var shape: S
    /// 是否可交互（按钮）：iOS 26 玻璃带弹性反馈，低版本靠 GlassButtonStyle。
    var interactive: Bool = false
    /// 底色渐变（近不透明实色）：默认极淡蓝灰到近白，
    /// 给卡片一点色彩又不花；染色卡传各自的淡色。
    var fillColors: [Color] = [Color.white.opacity(0.44),
                               Color.white.opacity(0.35)]
    /// 内层小格子/图标底不投阴影：阴影要离屏渲染，十几处叠加拖滚动。
    var castsShadow: Bool = true
    /// 夜晚模式（跟随系统深色）：玻璃底加一层深蓝压暗，白字更立体。
    @Environment(\.isNightAppearance) private var isNight

    /// 夜晚深玻璃罩：深海军蓝半透明，盖在原填充上、亮边之下。
    @ViewBuilder
    private var nightOverlay: some View {
        if isNight {
            shape.fill(Color(red: 0.03, green: 0.07, blue: 0.17).opacity(0.42))
        }
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if interactive {
            // 悬浮按钮不用实时模糊/glassEffect：它们压在滚动内容上，
            // 背景模糊每帧都要重算，是滚动掉帧的隐藏大头。
            // 改白色低透明填充 + 高光 + 亮边，透出背景的透明玻璃。
            content
                .background {
                    shape.fill(LinearGradient(
                        colors: [Color.white.opacity(0.44),
                                 Color.white.opacity(0.35)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    nightOverlay
                    shape.fill(highlight)
                }
                .overlay(borderOverlay)
                .shadow(color: Color.black.opacity(0.22),
                        radius: 8, y: 3)
        } else {
            // 卡片/图标底不用实时模糊：十几张卡叠 blur 是滚动掉帧主因。
            // 改白色半透明填充（0.35–0.45）+ 斜向高光 + 亮边描边，
            // 背景场景透过卡片可见，纯填充混合开销很低，滚动仍跟手。
            content
                .background {
                    shape.fill(LinearGradient(colors: fillColors,
                                              startPoint: .topLeading,
                                              endPoint: .bottomTrailing))
                    nightOverlay
                    shape.fill(highlight)
                }
                .overlay(borderOverlay)
                .shadow(color: castsShadow
                        ? Color.black.opacity(0.16)
                        : Color.clear,
                        radius: castsShadow ? 5 : 0, y: castsShadow ? 2 : 0)
        }
    }

    private var highlight: LinearGradient {
        LinearGradient(colors: [Color.white.opacity(0.12), Color.white.opacity(0)],
                       startPoint: .topLeading, endPoint: .center)
    }

    private var borderOverlay: some View {
        shape.strokeBorder(
            LinearGradient(colors: [Color.white.opacity(isNight ? 0.38 : 0.55),
                                    Color.white.opacity(isNight ? 0.20 : 0.28),
                                    Color.white.opacity(0.12)],
                           startPoint: .top, endPoint: .bottom),
            lineWidth: 0.9)
    }
}

extension View {
    /// 玻璃卡片。tint 给卡片淡淡染色；strongTint 用于详情小格子，
    /// 染色略深一档，与外层大卡拉开层次。
    func glassCard(cornerRadius: CGFloat = 24, castsShadow: Bool = true,
                   tint: CardTint? = nil, strongTint: Bool = false) -> some View {
        let colors: [Color]
        if let tint {
            // 透明玻璃 + 同色系淡淡染色：详情格子染色略深，与大卡拉开层次。
            colors = strongTint
                ? [tint.accent.opacity(0.38), Color.white.opacity(0.36)]
                : [tint.accent.opacity(0.30), Color.white.opacity(0.35)]
        } else {
            colors = [Color.white.opacity(0.44), Color.white.opacity(0.35)]
        }
        return modifier(LiquidGlass(
            shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            fillColors: colors, castsShadow: castsShadow))
    }

    /// 玻璃胶囊（标签 / 底部定位按钮）。
    func glassCapsule(interactive: Bool = false, tint: CardTint? = nil) -> some View {
        let t = tint ?? .blue
        return modifier(LiquidGlass(shape: Capsule(style: .continuous),
                                    interactive: interactive,
                                    fillColors: [t.accent.opacity(0.34),
                                                 Color.white.opacity(0.34)]))
    }

    /// 玻璃圆形（图标底 / 顶部按钮）。tint 时图标圆底同色系染色。
    func glassCircle(interactive: Bool = false, tint: CardTint? = nil) -> some View {
        let colors: [Color]
        if let tint {
            colors = [tint.accent.opacity(0.40), Color.white.opacity(0.35)]
        } else {
            colors = [Color.white.opacity(0.42), Color.white.opacity(0.34)]
        }
        return modifier(LiquidGlass(shape: Circle(), interactive: interactive,
                                    fillColors: colors, castsShadow: interactive))
    }
}

/// 玻璃按钮按压反馈：轻微缩放 + 提亮，弹性回弹，克制不花哨。
struct GlassButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.90 : 1)
            .brightness(configuration.isPressed ? 0.06 : 0)
            .animation(.spring(response: 0.32, dampingFraction: 0.62),
                       value: configuration.isPressed)
    }
}

/// 通用卡片容器：标题配圆形染色图标底，透明玻璃卡底透出场景背景，白字、充足留白。
struct Card<Content: View>: View {
    var title: String? = nil
    var systemImage: String? = nil
    /// 标题行右侧小字摘要（如 24 小时卡的「5°~11° · 无雨雪」）。
    var trailing: String? = nil
    /// 半宽双卡并排时撑满同行高度，两张卡上下边缘对齐（内容靠顶，多余留白在底部）。
    var fillsHeight: Bool = false
    /// 卡片染色：标题图标与卡底同色系，各卡不同色但都极淡。
    var tint: CardTint = .blue
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title {
                HStack(spacing: 10) {
                    if let systemImage {
                        Image(systemName: systemImage)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(tint.accent)
                            .frame(width: 34, height: 34)
                            .glassCircle(tint: tint)
                    }
                    Text(title)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(AppTheme.ink)
                    Spacer(minLength: 0)
                    if let trailing {
                        Text(trailing)
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.secondaryInk)
                            .lineLimit(1)
                    }
                }
            }
            content
        }
        .frame(maxWidth: .infinity,
               maxHeight: fillsHeight ? CGFloat.infinity : nil,
               alignment: .topLeading)
        .padding(18)
        .foregroundStyle(AppTheme.ink)
        .glassCard(cornerRadius: 24, tint: tint)
    }
}

/// 详情小格子：按类型透明染色的玻璃格 + 同色系圆形图标，标签与值层级分明。
struct DetailCell: View {
    var systemImage: String
    var label: String
    var value: String
    var subValue: String? = nil
    /// 按类型染色：体感橙、湿度蓝、风青、降水蓝、气压紫、
    /// 能见度绿、云量灰蓝、紫外线黄。
    var tint: CardTint = .blue

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint.accent)
                    .frame(width: 26, height: 26)
                    .glassCircle(tint: tint)
                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppTheme.secondaryInk)
                    .lineLimit(1)
            }
            Text(value)
                .font(.title3.weight(.semibold))
                .foregroundStyle(AppTheme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            // 副行始终占位：有无 subValue 格子都等高，网格整齐对齐。
            Text(subValue ?? " ")
                .font(.caption)
                .foregroundStyle(AppTheme.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .opacity(subValue == nil ? 0 : 1)
        }
        // minHeight 定死内容区高度：副行占位 + 最小高度双保险，八个格子严格等高。
        .frame(maxWidth: .infinity, minHeight: 88, maxHeight: .infinity,
               alignment: .topLeading)
        .padding(14)
        // 内层格子不投阴影（外层卡片已有阴影），少一层离屏渲染。
        .glassCard(cornerRadius: 20, castsShadow: false, tint: tint, strongTint: true)
    }
}

/// 数据源颜色圆点。
struct SourceDot: View {
    var color: Color
    var body: some View {
        Circle().fill(color).frame(width: 9, height: 9)
    }
}
