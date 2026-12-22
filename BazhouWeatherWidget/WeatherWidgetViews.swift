import SwiftUI
import WidgetKit

/// 小组件视图：按 family 分发。
/// 背景随天气/昼夜变化（静态绘制，小组件不能动画），
/// 底色统一压深、文字加粗放大，保证白字对比度清晰；
/// 锁屏走系统单色渲染，靠字重保证可读。
struct WeatherWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: WeatherWidgetEntry

    var body: some View {
        content
            .containerBackground(for: .widget) {
                // iOS 17+ 小组件背景 API；锁屏 family 系统会忽略渐变改单色。
                WidgetWeatherBackground(entry: entry)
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

// MARK: - 随天气/昼夜变化的背景

/// 天气场景：由天气代码 + 昼夜决定。
private enum WidgetScene {
    case sunny      // 晴（白天）
    case cloudy     // 多云
    case overcast   // 阴
    case rain       // 雨 / 雷雨
    case snow       // 雪
    case fog        // 雾 / 雾霾
    case night      // 夜晚（无降水时）

    init(code: Int?, isDay: Bool) {
        let code = code ?? 2
        switch code {
        case 51...67, 80...82, 95...99:
            self = .rain
        case 71...77, 85, 86:
            self = .snow
        case 45, 48:
            self = .fog
        default:
            if !isDay {
                self = .night
            } else if code == 3 {
                self = .overcast
            } else if code == 0 || code == 1 {
                self = .sunny
            } else {
                self = .cloudy
            }
        }
    }
}

/// 渐变底 + 简单图形装饰（太阳光晕 / 云团 / 雨丝 / 雪点 / 雾带 / 星月），
/// 参考主 App 天空图风格的静态版。底色都压到中深色，白字对比度足够。
struct WidgetWeatherBackground: View {
    var entry: WeatherWidgetEntry

    private var scene: WidgetScene {
        WidgetScene(code: entry.sceneCode ?? entry.weatherCode, isDay: entry.isDay)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(colors: gradientColors,
                               startPoint: .topLeading,
                               endPoint: .bottomTrailing)
                decoration(size: geo.size)
                // 底部轻压暗，逐小时一排文字更稳。
                LinearGradient(colors: [.clear, .black.opacity(0.16)],
                               startPoint: .center, endPoint: .bottom)
            }
        }
    }

    private var gradientColors: [Color] {
        switch scene {
        case .sunny:
            return [Color(red: 0.10, green: 0.42, blue: 0.88),
                    Color(red: 0.25, green: 0.62, blue: 0.97)]
        case .cloudy:
            return [Color(red: 0.22, green: 0.42, blue: 0.68),
                    Color(red: 0.38, green: 0.56, blue: 0.80)]
        case .overcast:
            return [Color(red: 0.32, green: 0.38, blue: 0.47),
                    Color(red: 0.47, green: 0.53, blue: 0.62)]
        case .rain:
            return [Color(red: 0.16, green: 0.24, blue: 0.38),
                    Color(red: 0.28, green: 0.39, blue: 0.55)]
        case .snow:
            // 冷蓝底（不用冷白，保证白字可读），雪点提亮氛围。
            return [Color(red: 0.30, green: 0.47, blue: 0.70),
                    Color(red: 0.47, green: 0.62, blue: 0.83)]
        case .fog:
            return [Color(red: 0.42, green: 0.40, blue: 0.33),
                    Color(red: 0.56, green: 0.53, blue: 0.44)]
        case .night:
            return [Color(red: 0.04, green: 0.08, blue: 0.22),
                    Color(red: 0.11, green: 0.18, blue: 0.38)]
        }
    }

    @ViewBuilder
    private func decoration(size: CGSize) -> some View {
        switch scene {
        case .sunny:
            // 右上太阳光晕 + 日轮。
            RadialGradient(colors: [Color.yellow.opacity(0.75),
                                    Color.orange.opacity(0.35), .clear],
                           center: UnitPoint(x: 0.86, y: 0.10),
                           startRadius: 0, endRadius: size.width * 0.55)
            Circle()
                .fill(Color(red: 1.0, green: 0.85, blue: 0.35))
                .frame(width: 44, height: 44)
                .position(x: size.width * 0.86, y: size.height * 0.16)
            cloudPuffs(size: size, tint: .white, opacity: 0.35)
        case .cloudy:
            cloudPuffs(size: size, tint: .white, opacity: 0.42)
        case .overcast:
            // 整片灰云幕：上部多层宽椭圆叠压。
            ForEach(0..<5, id: \.self) { i in
                Ellipse()
                    .fill(Color.white.opacity(0.16))
                    .frame(width: size.width * 0.85, height: size.height * 0.34)
                    .position(x: size.width * (0.30 + 0.14 * CGFloat(i)),
                              y: size.height * (0.02 + 0.07 * CGFloat(i)))
            }
            cloudPuffs(size: size, tint: Color(red: 0.85, green: 0.88, blue: 0.92),
                       opacity: 0.30)
        case .rain:
            cloudPuffs(size: size, tint: Color(red: 0.75, green: 0.82, blue: 0.92),
                       opacity: 0.28)
            // 斜雨丝纹理。
            ForEach(0..<30, id: \.self) { i in
                Capsule()
                    .fill(Color.white.opacity(0.38))
                    .frame(width: 2, height: 13 + CGFloat((i * 7) % 10))
                    .rotationEffect(.degrees(14))
                    .position(x: size.width * fraction(i, seed: 37),
                              y: size.height * fraction(i, seed: 53))
            }
        case .snow:
            ForEach(0..<36, id: \.self) { i in
                Circle()
                    .fill(Color.white.opacity(0.55 + 0.4 * fraction(i, seed: 29)))
                    .frame(width: 2.5 + CGFloat((i * 3) % 4),
                           height: 2.5 + CGFloat((i * 3) % 4))
                    .position(x: size.width * fraction(i, seed: 41),
                              y: size.height * fraction(i, seed: 59))
            }
            cloudPuffs(size: size, tint: .white, opacity: 0.30)
        case .fog:
            // 横向雾带，越靠下越浓。
            ForEach(0..<5, id: \.self) { i in
                Capsule()
                    .fill(Color.white.opacity(0.13 + 0.05 * CGFloat(i)))
                    .frame(width: size.width * 1.15, height: size.height * 0.20)
                    .position(x: size.width * (i % 2 == 0 ? 0.42 : 0.60),
                              y: size.height * (0.16 + 0.18 * CGFloat(i)))
            }
        case .night:
            ForEach(0..<34, id: \.self) { i in
                Circle()
                    .fill(Color.white.opacity(0.45 + 0.5 * fraction(i, seed: 31)))
                    .frame(width: i % 5 == 0 ? 2.6 : 1.6,
                           height: i % 5 == 0 ? 2.6 : 1.6)
                    .position(x: size.width * fraction(i, seed: 43),
                              y: size.height * fraction(i, seed: 61) * 0.85)
            }
            // 右上弯月。
            Image(systemName: "moon.fill")
                .font(.system(size: 34))
                .foregroundStyle(Color(red: 1.0, green: 0.92, blue: 0.70))
                .position(x: size.width * 0.87, y: size.height * 0.20)
            cloudPuffs(size: size, tint: Color(red: 0.70, green: 0.78, blue: 0.95),
                       opacity: 0.20)
        }
    }

    /// 几团柔边云：多椭圆叠压，分布在上半部，不挡主要文字。
    private func cloudPuffs(size: CGSize, tint: Color, opacity: Double) -> some View {
        ZStack {
            ForEach(0..<7, id: \.self) { i in
                Ellipse()
                    .fill(tint.opacity(opacity))
                    .frame(width: size.width * (0.34 + 0.05 * CGFloat(i % 3)),
                           height: size.height * 0.26)
                    .position(x: size.width * (0.10 + 0.14 * CGFloat(i)),
                              y: size.height * (i % 2 == 0 ? 0.06 : 0.16))
            }
        }
    }

    /// 确定性伪随机分数（0.04~0.96），装饰点位每次渲染一致。
    private func fraction(_ i: Int, seed: Int) -> CGFloat {
        CGFloat((i * seed) % 92 + 4) / 100
    }
}

// MARK: - 桌面小尺寸：城市、当前温度、图标、今日高低温

struct SmallWidgetView: View {
    var entry: WeatherWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.placeName)
                .font(.headline.weight(.semibold))
                .lineLimit(1)
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                WeatherIcon(code: entry.weatherCode, isDay: entry.isDay, size: 26)
                Text(Format.temp(entry.temperature))
                    .font(.system(size: 40, weight: .semibold))
            }
            if let hint = entry.nextRainHint {
                // 未来 12 小时有明显降水时，优先提示降雨时段。
                Label(hint, systemImage: entry.isSnow ? "cloud.snow.fill" : "cloud.rain.fill")
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
            } else {
                Text(WeatherCodeInfo.text(entry.weatherCode))
                    .font(.subheadline.weight(.semibold))
            }
            Text("最高 \(Format.temp(entry.high))  最低 \(Format.temp(entry.low))")
                .font(.footnote.weight(.semibold))
                .opacity(0.95)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - 桌面中尺寸：城市+大温度+状况高低温，右侧降雨/AQI，逐小时 5 列

struct MediumWidgetView: View {
    var entry: WeatherWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(entry.placeName)
                        .font(.headline.weight(.semibold))
                        .lineLimit(1)
                    Text(Format.temp(entry.temperature))
                        .font(.system(size: 36, weight: .semibold))
                    Text("\(WeatherCodeInfo.text(entry.weatherCode))  最高 \(Format.temp(entry.high))  最低 \(Format.temp(entry.low))")
                        .font(.footnote.weight(.semibold))
                        .opacity(0.97)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 3) {
                    WeatherIcon(code: entry.weatherCode, isDay: entry.isDay, size: 28)
                    if let probability = entry.precipitationProbability {
                        Label("\(entry.precipitationKindText) \(Format.percent(probability))",
                              systemImage: entry.isSnow ? "cloud.snow.fill" : "cloud.rain.fill")
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                    }
                    if let aqi = entry.usAQI {
                        // 空气质量简要：US AQI 数值 + 等级（模型估算，口径见主 App）。
                        Label("空气 \(Int(aqi.rounded())) · \(Format.aqiLevel(aqi))",
                              systemImage: "leaf.fill")
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                    }
                }
            }

            Divider().overlay(Color.white.opacity(0.45))
            if entry.hasRainInNext12Hours {
                // 未来 12 小时有明显降水：逐小时降雨柱状图。
                RainChartView(items: entry.rainHourly, isSnow: entry.isSnow)
            } else if !entry.hourly.isEmpty {
                // 无雨：未来几小时温度/图标走势。
                HStack(spacing: 0) {
                    ForEach(entry.hourly) { item in
                        VStack(spacing: 2) {
                            Text(item.label)
                                .font(.caption2.weight(.semibold))
                                .opacity(0.95)
                            WeatherIcon(code: item.weatherCode, isDay: item.isDay, size: 20)
                            Text(Format.temp(item.temperature))
                                .font(.subheadline.weight(.bold))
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
    var isSnow: Bool = false

    private let maxBarHeight: CGFloat = 22

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: isSnow ? "cloud.snow.fill" : "cloud.rain.fill")
                    .font(.footnote.weight(.semibold))
                Text(rainPeriodText)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let maxProbability = items.compactMap(\.probability).max() {
                    Text("最大概率 \(Format.percent(maxProbability))")
                        .font(.caption.weight(.semibold))
                        .opacity(0.95)
                }
            }
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    VStack(spacing: 2) {
                        Capsule(style: .continuous)
                            .fill(LinearGradient(
                                colors: barColors(for: item),
                                startPoint: .bottom, endPoint: .top))
                            .frame(width: 12, height: barHeight(for: item))
                        // 每 3 小时标一个时刻，避免挤。
                        Text(index % 3 == 0 ? item.label : " ")
                            .font(.system(size: 10, weight: .semibold))
                            .opacity(0.95)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: maxBarHeight + 15, alignment: .bottom)
            HStack(spacing: 9) {
                legendDot(color: Color(red: 0.55, green: 0.86, blue: 0.80), text: isSnow ? "微雪" : "微雨")
                legendDot(color: Color(red: 0.40, green: 0.78, blue: 0.88), text: isSnow ? "小雪" : "小雨")
                legendDot(color: Color(red: 0.45, green: 0.70, blue: 1.0), text: isSnow ? "中到大雪" : "中到大雨")
                Spacer(minLength: 0)
                Text("逐小时降水")
                    .font(.system(size: 9, weight: .semibold))
                    .opacity(0.9)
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
        return [Color.white.opacity(0.35), Color.white.opacity(0.50)]
    }

    private func legendDot(color: Color, text: String) -> some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(.system(size: 9, weight: .semibold)).opacity(0.95)
        }
    }

    /// 降雨时段：第一个到最后一个明显降雨小时，如「14时–17时有雨」。
    private var rainPeriodText: String {
        let rainy = items.filter { $0.isRainy }
        guard let first = rainy.first, let last = rainy.last else {
            return "未来 12 小时逐小时降水"
        }
        if first.label == last.label {
            return "\(first.label)有\(isSnow ? "雪" : "雨")"
        }
        return "\(first.label)–\(last.label)有\(isSnow ? "雪" : "雨")"
    }
}

// MARK: - 锁屏圆形：图标 + 温度（系统单色渲染，靠字重保清晰）

struct CircularWidgetView: View {
    var entry: WeatherWidgetEntry

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                WeatherIcon(code: entry.weatherCode, isDay: entry.isDay, size: 18)
                Text(Format.temp(entry.temperature))
                    .font(.headline.weight(.bold))
            }
        }
    }
}

// MARK: - 锁屏矩形：城市、温度、状况、降雨概率

struct RectangularWidgetView: View {
    var entry: WeatherWidgetEntry

    var body: some View {
        HStack(spacing: 8) {
            WeatherIcon(code: entry.weatherCode, isDay: entry.isDay, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(entry.placeName) \(Format.temp(entry.temperature))")
                    .font(.headline.weight(.bold))
                    .lineLimit(1)
                Text(rectangularDetail)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private var rectangularDetail: String {
        var parts = [WeatherCodeInfo.text(entry.weatherCode),
                     "最高 \(Format.temp(entry.high)) 最低 \(Format.temp(entry.low))"]
        if let probability = entry.precipitationProbability {
            parts.append("\(entry.precipitationKindText) \(Format.percent(probability))")
        }
        return parts.joined(separator: " · ")
    }
}
