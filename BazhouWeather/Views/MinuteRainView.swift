import SwiftUI

/// 未来 12 小时逐小时降水提示（Open-Meteo 逐小时降水概率/降水量）。
/// 这是逐小时预报，不是分钟级雷达实况；无明显降雨时调用方不展示本卡片。
struct MinuteRainView: View {
    var outlook: RainOutlook
    var timeZone: TimeZone

    private let maxBarHeight: CGFloat = 86

    var body: some View {
        Card(title: "逐小时降水", systemImage: outlook.isSnow ? "cloud.snow.fill" : "cloud.rain.fill", tint: .blue) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(outlook.summary)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let peak = outlook.hours.map(\.amount).max(), peak > 0 {
                    Text("峰值 \(String(format: "%.1f", peak)) mm")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .glassCapsule()
                }
            }

            // 参考图的圆角柱：柱宽适中、圆角头、青绿→蓝色渐变，按强度变色。
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(Array(outlook.hours.enumerated()), id: \.element.id) { index, hour in
                    VStack(spacing: 6) {
                        Capsule(style: .continuous)
                            .fill(LinearGradient(
                                colors: barColors(for: hour),
                                startPoint: .bottom, endPoint: .top))
                            .frame(width: 13, height: barHeight(for: hour))
                        Text(timeLabel(index: index, date: hour.date))
                            .font(.caption2)
                            .foregroundStyle(AppTheme.tertiaryInk)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("\(APIDate.hourLabel(hour.date, timeZone: timeZone))，降水概率 \(Format.percent(hour.probability))，降水量 \(String(format: "%.1f", hour.amount)) 毫米")
                }
            }
            .frame(height: maxBarHeight + 22, alignment: .bottom)
            .padding(.top, 4)

            HStack(spacing: 14) {
                legendDot(color: Color(red: 0.55, green: 0.82, blue: 0.78), text: outlook.isSnow ? "微雪" : "微雨")
                legendDot(color: Color(red: 0.35, green: 0.72, blue: 0.78), text: outlook.isSnow ? "小雪" : "小雨")
                legendDot(color: Color(red: 0.20, green: 0.52, blue: 0.82), text: outlook.isSnow ? "中到大雪" : "中到大雨")
                Spacer(minLength: 0)
                Text("逐小时预报")
                    .font(.caption2)
                    .foregroundStyle(AppTheme.tertiaryInk)
            }
        }
    }

    /// 柱高综合降水概率与降水量：概率决定大势，降水量大时柱子更高。
    private func barHeight(for hour: RainOutlook.Hour) -> CGFloat {
        let probabilityFraction = min(max(hour.probability / 100, 0), 1)
        let amountFraction = min(max(hour.amount / 5, 0), 1)
        let fraction = max(probabilityFraction, amountFraction)
        return max(7, maxBarHeight * CGFloat(fraction))
    }

    /// 按强度变色：微雨浅青绿、小雨青蓝、中到大雨深蓝。
    private func barColors(for hour: RainOutlook.Hour) -> [Color] {
        if hour.amount >= 2.5 || hour.probability >= 85 {
            return [Color(red: 0.16, green: 0.45, blue: 0.82),
                    Color(red: 0.35, green: 0.68, blue: 0.95)]
        }
        if hour.amount >= 0.5 || hour.probability >= 55 {
            return [Color(red: 0.22, green: 0.62, blue: 0.82),
                    Color(red: 0.45, green: 0.80, blue: 0.88)]
        }
        if hour.amount > 0 || hour.probability >= 30 {
            return [Color(red: 0.35, green: 0.75, blue: 0.74),
                    Color(red: 0.62, green: 0.88, blue: 0.82)]
        }
        return [Color(red: 0.78, green: 0.88, blue: 0.92),
                Color(red: 0.88, green: 0.94, blue: 0.97)]
    }

    private func timeLabel(index: Int, date: Date) -> String {
        if index == 0 { return "现在" }
        if index % 3 == 0 { return APIDate.hourLabel(date, timeZone: timeZone) }
        return " "
    }

    private func legendDot(color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text)
                .font(.caption2)
                .foregroundStyle(AppTheme.secondaryInk)
        }
    }
}
