import SwiftUI

/// 降水卡片：配了彩云 Token 且拿到 minutely 数据时升级为分钟级降水卡
/// （每 5 分钟一根圆头柱、峰值胶囊、持续/开始分钟文案、强度图例）；
/// 未配置彩云时保持逐小时一句话提示，逐小时降水概率柱统一在
/// 24 小时预报卡里，避免同一页两张口径不同的降水图。
struct MinuteRainView: View {
    var outlook: RainOutlook?
    var minutely: MinutePrecipitation?
    var timeZone: TimeZone

    private var isSnow: Bool { outlook?.isSnow ?? false }
    private var kind: String { isSnow ? "降雪" : "降雨" }

    var body: some View {
        // 正在下毛毛雨但彩云分钟量低于门槛时，分钟卡会说「无明显降雨」，
        // 与当前状况矛盾；这时改显示逐小时提示（当前有降雨）。
        if let minutely,
           !(outlook?.isCurrentlyPrecipitating == true && !minutely.hasPrecipitation) {
            minuteCard(minutely)
        } else if let outlook {
            hourlyCard(outlook)
        }
    }

    // MARK: 分钟级降水（彩云）

    private func minuteCard(_ data: MinutePrecipitation) -> some View {
        Card(title: "分钟级降水",
             systemImage: isSnow ? "cloud.snow.fill" : "cloud.rain.fill",
             tint: .blue) {
            // 持续/开始分钟文案（蓝色副标题，参考图样式）
            Text(data.headline(kind: kind))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppTheme.accent)
                .fixedSize(horizontal: false, vertical: true)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("每 5 分钟雷达预报")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryInk)
                Spacer(minLength: 0)
                if data.peak > 0 {
                    Text("峰值 \(peakText(data.peak)) mm/h")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .glassCapsule()
                        .fixedSize()
                }
            }

            bars(data)

            // 时间轴：现在 / +30 / +60 / +90 / +120 分，与 24 档柱对齐
            HStack(spacing: 0) {
                axisLabel("现在", alignment: .leading)
                axisLabel("+30 分")
                axisLabel("+60 分")
                axisLabel("+90 分")
                axisLabel("+120 分", alignment: .trailing)
            }

            HStack(spacing: 14) {
                legend(color: Self.lightColor, text: isSnow ? "微雪" : "微雨")
                legend(color: Self.midColor, text: isSnow ? "小雪" : "小雨")
                legend(color: Self.heavyColor, text: isSnow ? "中到大雪" : "中到大雨")
                Spacer(minLength: 0)
                if let percent = data.maxProbabilityPercent {
                    Text("最高概率 \(Format.percent(percent))")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.tertiaryInk)
                }
            }

            if let description = data.description {
                Text(description)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.tertiaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// 24 根圆头柱：柱高按强度开方缩放（小雨也看得见），按强度染色；
    /// 无降水档留一根极淡的矮柱占位，时间轴不断。
    private func bars(_ data: MinutePrecipitation) -> some View {
        let scale = max(data.peak, 2.5)
        return HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(data.buckets.enumerated()), id: \.offset) { _, value in
                Capsule(style: .continuous)
                    .fill(barColor(value))
                    .frame(maxWidth: .infinity)
                    .frame(height: barHeight(value, scale: scale))
            }
        }
        .frame(height: 72, alignment: .bottom)
    }

    private func barHeight(_ value: Double, scale: Double) -> CGFloat {
        guard value >= MinutePrecipitation.wetThreshold else { return 5 }
        return 12 + 60 * CGFloat(sqrt(min(value / scale, 1)))
    }

    // 强度染色（mm/h）：微 <1 青绿、小 1~2.5 浅蓝、中到大 ≥2.5 深蓝。
    private static let lightColor = Color(red: 0.45, green: 0.78, blue: 0.72)
    private static let midColor = Color(red: 0.45, green: 0.68, blue: 0.88)
    private static let heavyColor = Color(red: 0.16, green: 0.47, blue: 0.80)

    private func barColor(_ value: Double) -> Color {
        if value < MinutePrecipitation.wetThreshold {
            return AppTheme.paleBlue
        } else if value < 1 {
            return Self.lightColor
        } else if value < 2.5 {
            return Self.midColor
        }
        return Self.heavyColor
    }

    private func peakText(_ peak: Double) -> String {
        peak < 1 ? String(format: "%.2f", peak) : String(format: "%.1f", peak)
    }

    private func axisLabel(_ text: String,
                           alignment: Alignment = .center) -> some View {
        Text(text)
            .font(.caption2)
            .foregroundStyle(AppTheme.tertiaryInk)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: alignment)
    }

    private func legend(color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text)
                .font(.caption2)
                .foregroundStyle(AppTheme.secondaryInk)
        }
    }

    // MARK: 逐小时提示（未配置彩云时）

    private func hourlyCard(_ outlook: RainOutlook) -> some View {
        Card(title: "降水提示", systemImage: outlook.isSnow ? "cloud.snow.fill" : "cloud.rain.fill", tint: .blue) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(outlook.summary)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let peak = outlook.hours.map(\.amount).max(), peak > 0 {
                    Text("单小时峰值 \(Format.mm(peak))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .glassCapsule()
                        .fixedSize()
                } else if outlook.expectsRain {
                    Text("微量降水")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .glassCapsule()
                        .fixedSize()
                }
            }
            Text("逐小时降水量见 24 小时预报")
                .font(.caption2)
                .foregroundStyle(AppTheme.tertiaryInk)
        }
        .accessibilityElement(children: .combine)
    }
}
