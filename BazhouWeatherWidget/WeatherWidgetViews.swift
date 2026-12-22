import SwiftUI
import WidgetKit

/// 小组件视图：按 family 分发，风格与主 App 一致
/// （天气渐变背景、白字、SF Symbols；锁屏走系统单色渲染）。
struct WeatherWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: WeatherWidgetEntry

    var body: some View {
        content
            .containerBackground(for: .widget) {
                // iOS 17+ 小组件背景 API；锁屏 family 系统会忽略渐变改单色。
                WidgetGradientBackground(entry: entry)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .systemMedium:
            MediumWidgetView(entry: entry)
        case .accessoryCircular:
            CircularWidgetView(entry: entry)
        case .accessoryRectangular:
            RectangularWidgetView(entry: entry)
        default:
            SmallWidgetView(entry: entry)
        }
    }
}

/// 随昼夜/天气变化的渐变背景，与主 App 同一思路。
struct WidgetGradientBackground: View {
    var entry: WeatherWidgetEntry

    var body: some View {
        ZStack {
            LinearGradient(
                colors: colors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            // 玻璃感：左上斜向高光 + 顶部亮边，模拟液态玻璃反光。
            LinearGradient(
                colors: [Color.white.opacity(0.38), Color.white.opacity(0.05),
                         Color.white.opacity(0)],
                startPoint: .topLeading,
                endPoint: .center
            )
            RadialGradient(
                colors: [Color.white.opacity(0.30), Color.white.opacity(0)],
                center: .topLeading, startRadius: 0, endRadius: 220
            )
        }
    }

    private var colors: [Color] {
        let code = entry.weatherCode ?? 2
        if !entry.isDay {
            return [Color(red: 0.05, green: 0.09, blue: 0.22),
                    Color(red: 0.13, green: 0.20, blue: 0.38)]
        }
        switch code {
        case 0, 1: // 晴
            return [Color(red: 0.20, green: 0.55, blue: 0.95),
                    Color(red: 0.45, green: 0.75, blue: 1.00)]
        case 51...82, 95...99: // 雨 / 雷雨
            return [Color(red: 0.25, green: 0.35, blue: 0.50),
                    Color(red: 0.40, green: 0.52, blue: 0.68)]
        case 71...77, 85, 86: // 雪
            return [Color(red: 0.55, green: 0.68, blue: 0.85),
                    Color(red: 0.78, green: 0.86, blue: 0.96)]
        default: // 多云 / 阴 / 雾
            return [Color(red: 0.35, green: 0.55, blue: 0.80),
                    Color(red: 0.58, green: 0.72, blue: 0.90)]
        }
    }
}

// MARK: - 桌面小尺寸：城市、当前温度、图标、今日高低温

struct SmallWidgetView: View {
    var entry: WeatherWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.placeName)
                .font(.headline)
                .lineLimit(1)
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: WeatherCodeInfo.symbol(entry.weatherCode, isDay: entry.isDay))
                    .font(.title3)
                    .symbolRenderingMode(.multicolor)
                Text(Format.temp(entry.temperature))
                    .font(.system(size: 44, weight: .light))
            }
            if let hint = entry.nextRainHint {
                // 未来 12 小时有明显降水时，优先提示降雨时段。
                Label(hint, systemImage: "cloud.rain.fill")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            } else {
                Text(WeatherCodeInfo.text(entry.weatherCode))
                    .font(.subheadline)
            }
            Text("最高 \(Format.temp(entry.high))  最低 \(Format.temp(entry.low))")
                .font(.caption)
                .opacity(0.85)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - 桌面中尺寸：当前温度 + 预报一致性 + 未来几小时

struct MediumWidgetView: View {
    var entry: WeatherWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.placeName)
                        .font(.headline)
                        .lineLimit(1)
                    Text(Format.temp(entry.temperature))
                        .font(.system(size: 40, weight: .light))
                    Text("\(WeatherCodeInfo.text(entry.weatherCode))  最高 \(Format.temp(entry.high))  最低 \(Format.temp(entry.low))")
                        .font(.caption)
                        .opacity(0.9)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 4) {
                    Image(systemName: WeatherCodeInfo.symbol(entry.weatherCode, isDay: entry.isDay))
                        .font(.title2)
                        .symbolRenderingMode(.multicolor)
                    if let spread = entry.consensusSpread {
                        // 只提示一致程度，不列数据源明细。
                        Label(spread < 2 ? "预报意见接近" : (spread <= 4 ? "预报略有分歧" : "预报分歧较大"),
                              systemImage: "sparkles")
                            .font(.caption2)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.white.opacity(0.22), in: Capsule())
                            .overlay(Capsule().strokeBorder(
                                LinearGradient(colors: [.white.opacity(0.75),
                                                        .white.opacity(0.15)],
                                               startPoint: .top, endPoint: .bottom),
                                lineWidth: 0.7))
                    }
                    if let probability = entry.precipitationProbability {
                        Label("降雨 \(Format.percent(probability))",
                              systemImage: "cloud.rain.fill")
                            .font(.caption2)
                            .opacity(0.9)
                    }
                    if let aqi = entry.usAQI {
                        // 空气质量简要：US AQI 数值 + 等级（模型估算，口径见主 App）。
                        Label("空气质量 \(Int(aqi.rounded())) · \(Format.aqiLevel(aqi))",
                              systemImage: "leaf.fill")
                            .font(.caption2)
                            .opacity(0.9)
                            .lineLimit(1)
                    }
                }
            }

            Divider().overlay(Color.white.opacity(0.35))
            if entry.hasRainInNext12Hours {
                // 未来 12 小时有明显降水：逐小时降雨柱状图。
                RainChartView(items: entry.rainHourly)
            } else if !entry.hourly.isEmpty {
                // 无雨：未来几小时温度/图标走势。
                HStack(spacing: 0) {
                    ForEach(entry.hourly) { item in
                        VStack(spacing: 3) {
                            Text(item.label)
                                .font(.caption2)
                                .opacity(0.85)
                            Image(systemName: WeatherCodeInfo.symbol(item.weatherCode, isDay: item.isDay))
                                .font(.callout)
                                .symbolRenderingMode(.multicolor)
                            Text(Format.temp(item.temperature))
                                .font(.callout.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - 逐小时降雨柱状图（未来 12 小时）

/// 圆角渐变柱：柱高综合降水概率与降水量，青绿→蓝色按强度变色，
/// 底部时间刻度 + 强度图例。数据是逐小时预报，不是分钟级雷达实况。
struct RainChartView: View {
    var items: [WeatherWidgetEntry.RainItem]

    private let maxBarHeight: CGFloat = 28

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: "cloud.rain.fill")
                    .font(.caption)
                Text(rainPeriodText)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let maxProbability = items.compactMap(\.probability).max() {
                    Text("最大概率 \(Format.percent(maxProbability))")
                        .font(.caption2)
                        .opacity(0.85)
                }
            }
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    VStack(spacing: 2) {
                        Capsule(style: .continuous)
                            .fill(LinearGradient(
                                colors: barColors(for: item),
                                startPoint: .bottom, endPoint: .top))
                            .frame(width: 10, height: barHeight(for: item))
                        // 每 3 小时标一个时刻，避免挤。
                        Text(index % 3 == 0 ? item.label : " ")
                            .font(.system(size: 9))
                            .opacity(0.85)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: maxBarHeight + 13, alignment: .bottom)
            HStack(spacing: 9) {
                legendDot(color: Color(red: 0.55, green: 0.86, blue: 0.80), text: "微雨")
                legendDot(color: Color(red: 0.40, green: 0.78, blue: 0.88), text: "小雨")
                legendDot(color: Color(red: 0.45, green: 0.70, blue: 1.0), text: "中到大雨")
                Spacer(minLength: 0)
                Text("逐小时降水")
                    .font(.system(size: 8))
                    .opacity(0.75)
            }
        }
    }

    private func barHeight(for item: WeatherWidgetEntry.RainItem) -> CGFloat {
        let probabilityFraction = min(max((item.probability ?? 0) / 100, 0), 1)
        let amountFraction = min(max((item.precipitation ?? 0) / 5, 0), 1)
        let fraction = max(probabilityFraction, amountFraction)
        // 最小 4pt，保证无雨小时也有个圆角底座。
        return max(4, maxBarHeight * CGFloat(fraction))
    }

    /// 按强度变色，与主 App 降水卡一致：微雨青绿、小雨青蓝、中到大雨深蓝。
    private func barColors(for item: WeatherWidgetEntry.RainItem) -> [Color] {
        let amount = item.precipitation ?? 0
        let probability = item.probability ?? 0
        if amount >= 2.5 || probability >= 85 {
            return [Color(red: 0.25, green: 0.55, blue: 0.98),
                    Color(red: 0.50, green: 0.78, blue: 1.0)]
        }
        if amount >= 0.5 || probability >= 55 {
            return [Color(red: 0.30, green: 0.72, blue: 0.90),
                    Color(red: 0.55, green: 0.88, blue: 0.94)]
        }
        if item.isRainy {
            return [Color(red: 0.40, green: 0.84, blue: 0.78),
                    Color(red: 0.68, green: 0.94, blue: 0.86)]
        }
        return [Color.white.opacity(0.28), Color.white.opacity(0.42)]
    }

    private func legendDot(color: Color, text: String) -> some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(.system(size: 8)).opacity(0.85)
        }
    }

    /// 降雨时段：第一个到最后一个明显降雨小时，如「14时–17时有雨」。
    private var rainPeriodText: String {
        let rainy = items.filter { $0.isRainy }
        guard let first = rainy.first, let last = rainy.last else {
            return "未来 12 小时逐小时降水"
        }
        if first.label == last.label {
            return "\(first.label)有雨"
        }
        return "\(first.label)–\(last.label)有雨"
    }
}

// MARK: - 锁屏圆形：图标 + 温度

struct CircularWidgetView: View {
    var entry: WeatherWidgetEntry

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: WeatherCodeInfo.symbol(entry.weatherCode, isDay: entry.isDay))
                    .font(.callout)
                Text(Format.temp(entry.temperature))
                    .font(.headline)
            }
        }
    }
}

// MARK: - 锁屏矩形：城市、温度、状况、降雨概率

struct RectangularWidgetView: View {
    var entry: WeatherWidgetEntry

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: WeatherCodeInfo.symbol(entry.weatherCode, isDay: entry.isDay))
                .font(.title2)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(entry.placeName) \(Format.temp(entry.temperature))")
                    .font(.headline)
                    .lineLimit(1)
                Text(rectangularDetail)
                    .font(.caption)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private var rectangularDetail: String {
        var parts = [WeatherCodeInfo.text(entry.weatherCode),
                     "最高 \(Format.temp(entry.high)) 最低 \(Format.temp(entry.low))"]
        if let probability = entry.precipitationProbability {
            parts.append("降雨 \(Format.percent(probability))")
        }
        return parts.joined(separator: " · ")
    }
}
