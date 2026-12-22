import SwiftUI

/// 未来 12 小时降水提示：只给一句话总结 + 单小时降水量峰值，不再画柱状图。
/// 逐小时降水概率柱统一放在 24 小时预报卡里（柱高为概率 %），
/// 避免同一页出现两张口径不同的降水图。无明显降雨时调用方不展示本卡片。
struct MinuteRainView: View {
    var outlook: RainOutlook
    var timeZone: TimeZone

    var body: some View {
        Card(title: "降水提示", systemImage: outlook.isSnow ? "cloud.snow.fill" : "cloud.rain.fill", tint: .blue) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(outlook.summary)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let peak = outlook.hours.map(\.amount).max(), peak > 0 {
                    Text("单小时峰值 \(String(format: "%.1f", peak)) mm")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .glassCapsule()
                        .fixedSize()
                }
            }
            Text("逐小时降水概率见 24 小时预报")
                .font(.caption2)
                .foregroundStyle(AppTheme.tertiaryInk)
        }
        .accessibilityElement(children: .combine)
    }
}
