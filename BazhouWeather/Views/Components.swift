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
    func body(content: Content) -> some View {
        content
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 18)
            .animation(.spring(response: 0.55, dampingFraction: 0.85)
                .delay(Double(index) * 0.07), value: appeared)
    }
}

extension View {
    func cardEntrance(_ index: Int, appeared: Bool) -> some View {
        modifier(CardEntrance(index: index, appeared: appeared))
    }
}

/// 白色近不透明圆角卡：柔和阴影 + 极细描边，和浅蓝白页面底拉开层级。
struct GlassBackground: ViewModifier {
    var cornerRadius: CGFloat = 24
    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.white.opacity(0.96))
            }
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(AppTheme.hairline, lineWidth: 0.7)
            )
            .shadow(color: Color(red: 0.25, green: 0.42, blue: 0.58).opacity(0.10),
                    radius: 18, y: 7)
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 24) -> some View {
        modifier(GlassBackground(cornerRadius: cornerRadius))
    }
}

/// 通用卡片容器：标题配圆形浅蓝图标底，正文深色文字、充足留白。
struct Card<Content: View>: View {
    var title: String? = nil
    var systemImage: String? = nil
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
                            .background(AppTheme.paleBlue, in: Circle())
                    }
                    Text(title)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(AppTheme.ink)
                    Spacer(minLength: 0)
                }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
                    .background(AppTheme.paleBlue, in: Circle())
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
            if let subValue {
                Text(subValue)
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glassCard(cornerRadius: 20)
    }
}

/// 数据源颜色圆点。
struct SourceDot: View {
    var color: Color
    var body: some View {
        Circle().fill(color).frame(width: 9, height: 9)
    }
}
