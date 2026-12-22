import SwiftUI

/// 全局浅色视觉语言：浅蓝白底、白色圆角卡、深蓝灰文字。
/// 参考清爽型天气 App 的留白与层级，同时保留顶部写实天空图。
enum AppTheme {
    static let ink = Color(red: 0.13, green: 0.20, blue: 0.28)
    static let secondaryInk = Color(red: 0.38, green: 0.47, blue: 0.56)
    static let tertiaryInk = Color(red: 0.58, green: 0.66, blue: 0.73)
    static let accent = Color(red: 0.16, green: 0.47, blue: 0.68)
    static let paleBlue = Color(red: 0.90, green: 0.95, blue: 0.98)
    static let pageBottom = Color(red: 0.965, green: 0.982, blue: 0.992)
    static let hairline = Color(red: 0.16, green: 0.30, blue: 0.42).opacity(0.08)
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
    /// 白色底浓度：浅色底上保证深色文字可读，卡片略实、按钮略透。
    var tintOpacity: Double = 0.52
    /// 内层小格子/图标底不投阴影：阴影要离屏渲染，十几处叠加拖滚动。
    var castsShadow: Bool = true

    @ViewBuilder
    func body(content: Content) -> some View {
        if interactive {
            // 悬浮按钮不用实时模糊/glassEffect：它们压在滚动内容上，
            // 背景模糊每帧都要重算，是滚动掉帧的隐藏大头。
            // 改近不透明白底 + 高光 + 亮边，浅色底上观感接近玻璃。
            content
                .background {
                    shape.fill(Color.white.opacity(0.92))
                    shape.fill(highlight)
                }
                .overlay(borderOverlay)
                .shadow(color: Color(red: 0.25, green: 0.42, blue: 0.58).opacity(0.14),
                        radius: 8, y: 3)
        } else {
            // 卡片/图标底不用实时模糊：十几张卡叠 blur 是滚动掉帧主因。
            // 改近不透明实色 + 斜向高光 + 亮边模拟玻璃；接近不透明还能让
            // GPU 跳过卡片下方动画背景的混合（遮挡剔除），滚动更跟手。
            content
                .background {
                    shape.fill(Color.white.opacity(min(tintOpacity + 0.44, 0.96)))
                    shape.fill(highlight)
                }
                .overlay(borderOverlay)
                .shadow(color: castsShadow
                        ? Color(red: 0.25, green: 0.42, blue: 0.58).opacity(0.06)
                        : Color.clear,
                        radius: castsShadow ? 5 : 0, y: castsShadow ? 2 : 0)
        }
    }

    private var highlight: LinearGradient {
        LinearGradient(colors: [Color.white.opacity(0.35), Color.white.opacity(0)],
                       startPoint: .topLeading, endPoint: .center)
    }

    private var borderOverlay: some View {
        shape.strokeBorder(
            LinearGradient(colors: [Color.white.opacity(0.95),
                                    Color.white.opacity(0.25),
                                    AppTheme.hairline],
                           startPoint: .top, endPoint: .bottom),
            lineWidth: 0.9)
    }
}

extension View {
    /// 玻璃卡片。
    func glassCard(cornerRadius: CGFloat = 24, castsShadow: Bool = true) -> some View {
        modifier(LiquidGlass(
            shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            castsShadow: castsShadow))
    }

    /// 玻璃胶囊（标签 / 底部定位按钮）。
    func glassCapsule(interactive: Bool = false) -> some View {
        modifier(LiquidGlass(shape: Capsule(style: .continuous),
                             interactive: interactive, tintOpacity: 0.42))
    }

    /// 玻璃圆形（图标底 / 顶部按钮）。
    func glassCircle(interactive: Bool = false) -> some View {
        modifier(LiquidGlass(shape: Circle(), interactive: interactive,
                             tintOpacity: 0.42, castsShadow: interactive))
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

/// 通用卡片容器：标题配圆形浅蓝图标底，正文深色文字、充足留白。
struct Card<Content: View>: View {
    var title: String? = nil
    var systemImage: String? = nil
    /// 标题行右侧小字摘要（如 24 小时卡的「5°~11° · 无雨雪」）。
    var trailing: String? = nil
    /// 半宽双卡并排时撑满同行高度，两张卡上下边缘对齐（内容靠顶，多余留白在底部）。
    var fillsHeight: Bool = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title {
                HStack(spacing: 10) {
                    if let systemImage {
                        Image(systemName: systemImage)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AppTheme.accent)
                            .frame(width: 34, height: 34)
                            .glassCircle()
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
        .glassCard(cornerRadius: 24)
    }
}

/// 详情小格子：白卡 + 圆形浅色图标，标签与值层级分明。
struct DetailCell: View {
    var systemImage: String
    var label: String
    var value: String
    var subValue: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppTheme.accent)
                    .frame(width: 26, height: 26)
                    .glassCircle()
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
        .glassCard(cornerRadius: 20, castsShadow: false)
    }
}

/// 数据源颜色圆点。
struct SourceDot: View {
    var color: Color
    var body: some View {
        Circle().fill(color).frame(width: 9, height: 9)
    }
}
