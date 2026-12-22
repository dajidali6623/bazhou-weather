import SwiftUI
import WidgetKit

/// 小组件视图：按 family 分发。
/// 取色结合苹果天气与天迹：晴天低饱和蓝渐变（上深下浅）白字，
/// 多云灰蓝、阴天浅灰蓝、雪浅冷白蓝、雾霾浅灰黄（浅底深藏青字），
/// 雨深灰蓝、夜深蓝（深底白字）；饱和度克制，不用艳蓝。
/// 中尺寸布局学天迹左右分栏：左城市+大温度+状况高低温，
/// 竖分隔线，右 5 小时（垂直居中填满）+ 风速/日出日落一行。
/// 系统深色模式时整组件切深底白字（保留场景色相压暗），不跟昼夜混。
struct WeatherWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    var entry: WeatherWidgetEntry

    var body: some View {
        content
            .containerBackground(for: .widget) {
                WidgetWeatherBackground(entry: entry, isSystemDark: colorScheme == .dark)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .systemMedium:
            MediumWidgetView(entry: entry, isSystemDark: colorScheme == .dark)
        case .accessoryCircular:
            CircularWidgetView(entry: entry)
        case .accessoryRectangular:
            RectangularWidgetView(entry: entry)
        default:
            SmallWidgetView(entry: entry, isSystemDark: colorScheme == .dark)
        }
    }
}

// MARK: - 场景取色

/// 天气场景：由场景代码（降水/雾霾提前切，见 WeatherSceneResolver）+ 昼夜决定。
private enum WidgetScene {
    case sunny      // 晴（白天）：苹果式蓝渐变上深下浅，白字
    case cloudy     // 多云：灰蓝浅底，深字
    case overcast   // 阴：浅灰蓝，深字
    case rain       // 雨：深灰蓝，白字
    case thunder    // 雷雨：更深的灰蓝紫，白字
    case snow       // 雪：浅冷白蓝，深字
    case fog        // 雾 / 雾霾：浅灰黄，深字
    case night      // 夜晚（无降水时）：深蓝，白字

    init(code: Int?, isDay: Bool) {
        let code = code ?? 2
        switch code {
        case 95...99:
            self = .thunder
        case 51...67, 80...82:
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

    init(entry: WeatherWidgetEntry) {
        self.init(code: entry.sceneCode ?? entry.weatherCode, isDay: entry.isDay)
    }

    /// 系统深色模式：保留场景色相整体压暗，深底白字；
    /// 系统浅色：按场景本身深浅（晴/雨/夜深底，其余浅底深字）。
    func isDarkBackground(isSystemDark: Bool) -> Bool {
        isSystemDark || isDarkBackground
    }

    func gradient(isSystemDark: Bool) -> [Color] {
        guard isSystemDark else { return gradient }
        switch self {
        case .sunny:
            return [Color(red: 0.10, green: 0.22, blue: 0.38),
                    Color(red: 0.18, green: 0.34, blue: 0.52)]
        case .cloudy:
            return [Color(red: 0.20, green: 0.28, blue: 0.36),
                    Color(red: 0.30, green: 0.40, blue: 0.48)]
        case .overcast:
            return [Color(red: 0.23, green: 0.28, blue: 0.33),
                    Color(red: 0.34, green: 0.40, blue: 0.46)]
        case .rain:
            return [Color(red: 0.13, green: 0.20, blue: 0.27),
                    Color(red: 0.22, green: 0.31, blue: 0.39)]
        case .thunder:
            return [Color(red: 0.09, green: 0.13, blue: 0.22),
                    Color(red: 0.18, green: 0.24, blue: 0.36)]
        case .snow:
            return [Color(red: 0.24, green: 0.33, blue: 0.43),
                    Color(red: 0.36, green: 0.46, blue: 0.56)]
        case .fog:
            return [Color(red: 0.28, green: 0.27, blue: 0.20),
                    Color(red: 0.39, green: 0.38, blue: 0.29)]
        case .night:
            return gradient
        }
    }

    func foreground(isSystemDark: Bool) -> Color {
        isDarkBackground(isSystemDark: isSystemDark)
            ? .white : Color(red: 0.12, green: 0.20, blue: 0.28)
    }

    func accent(isSystemDark: Bool) -> Color {
        isDarkBackground(isSystemDark: isSystemDark)
            ? Color(red: 0.98, green: 0.72, blue: 0.42)
            : Color(red: 0.72, green: 0.42, blue: 0.16)
    }

    /// 背景渐变（上→下），低饱和。
    var gradient: [Color] {
        switch self {
        case .sunny:
            // 苹果式蓝但降饱和：上深下浅。
            return [Color(red: 0.24, green: 0.42, blue: 0.62),
                    Color(red: 0.47, green: 0.64, blue: 0.79)]
        case .cloudy:
            return [Color(red: 0.62, green: 0.71, blue: 0.78),
                    Color(red: 0.78, green: 0.84, blue: 0.88)]
        case .overcast:
            // 天迹式浅灰蓝。
            return [Color(red: 0.73, green: 0.78, blue: 0.81),
                    Color(red: 0.84, green: 0.88, blue: 0.90)]
        case .rain:
            return [Color(red: 0.29, green: 0.38, blue: 0.46),
                    Color(red: 0.43, green: 0.52, blue: 0.60)]
        case .thunder:
            return [Color(red: 0.18, green: 0.24, blue: 0.36),
                    Color(red: 0.32, green: 0.40, blue: 0.52)]
        case .snow:
            return [Color(red: 0.85, green: 0.90, blue: 0.94),
                    Color(red: 0.94, green: 0.96, blue: 0.98)]
        case .fog:
            return [Color(red: 0.79, green: 0.77, blue: 0.69),
                    Color(red: 0.88, green: 0.87, blue: 0.80)]
        case .night:
            return [Color(red: 0.08, green: 0.14, blue: 0.24),
                    Color(red: 0.16, green: 0.24, blue: 0.39)]
        }
    }

    /// 深底场景白字，浅底场景深藏青字，自动切换保对比。
    var isDarkBackground: Bool {
        switch self {
        case .sunny, .rain, .thunder, .night: return true
        case .cloudy, .overcast, .snow, .fog: return false
        }
    }

    var foreground: Color {
        isDarkBackground ? .white : Color(red: 0.12, green: 0.20, blue: 0.28)
    }

    /// 「现在」强调色：橙棕（深底上提亮一档保可读）。
    var accent: Color {
        isDarkBackground
            ? Color(red: 0.98, green: 0.72, blue: 0.42)
            : Color(red: 0.72, green: 0.42, blue: 0.16)
    }
}

/// 纯色渐变背景，干净克制，不用写实图与手绘装饰。
struct WidgetWeatherBackground: View {
    var entry: WeatherWidgetEntry
    var isSystemDark: Bool = false

    var body: some View {
        LinearGradient(colors: WidgetScene(entry: entry).gradient(isSystemDark: isSystemDark),
                       startPoint: .top, endPoint: .bottom)
    }
}

// MARK: - 桌面小尺寸：城市、大温度、状况高低温（上下均衡填满）

struct SmallWidgetView: View {
    var entry: WeatherWidgetEntry
    var isSystemDark: Bool = false

    private var scene: WidgetScene { WidgetScene(entry: entry) }
    private var foreground: Color { scene.foreground(isSystemDark: isSystemDark) }
    private var onLight: Bool { !scene.isDarkBackground(isSystemDark: isSystemDark) }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.placeName)
                .font(.system(size: 16, weight: .medium))
                .lineLimit(1)
            Spacer(minLength: 2)
            HStack(alignment: .center, spacing: 6) {
                Text(Format.temp(entry.temperature))
                    .font(.system(size: 48, weight: .light).monospacedDigit())
                WeatherIcon(code: entry.weatherCode, isDay: entry.isDay, size: 28,
                            onLightBackground: onLight)
            }
            if let hint = entry.nextRainHint {
                Text(hint)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } else {
                Text(WeatherCodeInfo.text(entry.weatherCode))
                    .font(.system(size: 13, weight: .medium))
            }
            Spacer(minLength: 2)
            Text("\(Format.temp(entry.high)) / \(Format.temp(entry.low))")
                .font(.system(size: 14).monospacedDigit())
                .opacity(0.9)
                .lineLimit(1)
            if let updated = entry.updatedText {
                Text(updated)
                    .font(.system(size: 11))
                    .opacity(0.65)
                    .lineLimit(1)
            }
        }
        .foregroundStyle(foreground)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - 桌面中尺寸：天迹式左右分栏（左右均衡、小时行垂直居中）

struct MediumWidgetView: View {
    var entry: WeatherWidgetEntry
    var isSystemDark: Bool = false

    private var scene: WidgetScene { WidgetScene(entry: entry) }
    private var foreground: Color { scene.foreground(isSystemDark: isSystemDark) }
    private var onLight: Bool { !scene.isDarkBackground(isSystemDark: isSystemDark) }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            // 左：城市顶、大温度居中、状况与空气/更新底，上下填满不留空。
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.placeName)
                    .font(.system(size: 16, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 2)
                HStack(alignment: .center, spacing: 6) {
                    Text(Format.temp(entry.temperature))
                        .font(.system(size: 48, weight: .light).monospacedDigit())
                    WeatherIcon(code: entry.weatherCode, isDay: entry.isDay, size: 28,
                                onLightBackground: onLight)
                }
                Text("\(WeatherCodeInfo.text(entry.weatherCode)) · \(Format.temp(entry.high)) / \(Format.temp(entry.low))")
                    .font(.system(size: 13, weight: .medium))
                    .opacity(0.92)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 2)
                if let probability = entry.precipitationProbability, probability >= 10 {
                    Text("\(entry.precipitationKindText) \(Format.percent(probability))")
                        .font(.system(size: 12, weight: .medium))
                        .opacity(0.88)
                        .lineLimit(1)
                }
                if let aqi = entry.usAQI {
                    Text("空气 \(Int(aqi.rounded())) · \(Format.aqiLevel(aqi))")
                        .font(.system(size: 12, weight: .medium))
                        .opacity(0.88)
                        .lineLimit(1)
                }
                if let updated = entry.updatedText {
                    Text(updated)
                        .font(.system(size: 11))
                        .opacity(0.65)
                        .lineLimit(1)
                }
            }
            .frame(width: 116, alignment: .leading)
            .frame(maxHeight: .infinity)

            // 竖分隔线。
            Rectangle()
                .fill(foreground.opacity(0.28))
                .frame(width: 1)
                .padding(.vertical, 2)

            // 右：5 小时（或降雨柱）整体垂直居中填满上部，
            // 不再挤在顶部；风速/日出日落固定底部一行。
            VStack(alignment: .leading, spacing: 6) {
                Spacer(minLength: 0)
                if entry.hasRainInNext12Hours {
                    RainChartView(items: entry.rainHourly, isSnow: entry.isSnow,
                                  foreground: foreground)
                } else if !entry.hourly.isEmpty {
                    // 等宽网格：每列同宽，时刻/图标/温度三行定高居中，
                    // 图标放大加深，数字等宽，避免参差与贴浅底看不清。
                    HStack(spacing: 0) {
                        ForEach(Array(entry.hourly.enumerated()), id: \.offset) { index, item in
                            VStack(spacing: 6) {
                                Text(item.label)
                                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                                    .foregroundStyle(index == 0
                                        ? scene.accent(isSystemDark: isSystemDark)
                                        : foreground.opacity(0.88))
                                    .lineLimit(1)
                                    .frame(height: 16)
                                WeatherIcon(code: item.weatherCode, isDay: item.isDay,
                                            size: 24, onLightBackground: onLight)
                                    .frame(width: 30, height: 26)
                                Text(Format.temp(item.temperature))
                                    .font(.system(size: 16, weight: .medium).monospacedDigit())
                                    .lineLimit(1)
                                    .frame(height: 19)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                Spacer(minLength: 0)
                Divider().overlay(foreground.opacity(0.28))
                // 风速 + 日出日落一行完整显示：等宽数字、两端对齐占满右栏。
                HStack(spacing: 8) {
                    if let wind = entry.windSpeed {
                        HStack(spacing: 3) {
                            Image(systemName: "wind")
                                .font(.system(size: 11, weight: .medium))
                            Text("\(Int(wind.rounded())) km/h")
                                .font(.system(size: 11, weight: .medium).monospacedDigit())
                                .lineLimit(1)
                                .fixedSize()
                        }
                    }
                    Spacer(minLength: 4)
                    if let sunrise = entry.sunrise, let sunset = entry.sunset {
                        HStack(spacing: 3) {
                            Image(systemName: "sunrise")
                                .font(.system(size: 11, weight: .medium))
                            Text("\(sunrise)–\(sunset)")
                                .font(.system(size: 11, weight: .medium).monospacedDigit())
                                .lineLimit(1)
                                .fixedSize()
                        }
                    }
                }
                .opacity(0.92)
            }
            .frame(maxHeight: .infinity)
        }
        .foregroundStyle(foreground)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - 逐小时降雨柱状图（未来 12 小时，中尺寸右栏）

/// 圆角渐变柱：柱高为降水量 mm，与主 App 24 小时预报卡同一口径，
/// 青绿→蓝色按降水量变色。数据是逐小时预报，不是分钟级雷达实况。
struct RainChartView: View {
    var items: [WeatherWidgetEntry.RainItem]
    var isSnow: Bool = false
    var foreground: Color = .white

    private let maxBarHeight: CGFloat = 36

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(rainPeriodText)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let maxAmount = items.compactMap(\.precipitation).max() {
                    Text("最大 \(Format.mm(maxAmount))")
                        .font(.system(size: 11, weight: .medium))
                        .opacity(0.85)
                }
            }
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    VStack(spacing: 2) {
                        // 每 3 小时在柱顶标降水量 mm，其余占位保底边对齐；
                        // 峰值另在标题右侧「最大 Xmm」标出。
                        Text(index % 3 == 0 ? amountLabel(item) : " ")
                            .font(.system(size: 9, weight: .medium).monospacedDigit())
                            .opacity(0.9)
                            .lineLimit(1)
                            .fixedSize()
                            .frame(height: 11)
                        Capsule(style: .continuous)
                            .fill(LinearGradient(
                                colors: barColors(for: item),
                                startPoint: .bottom, endPoint: .top))
                            .frame(width: 9, height: barHeight(for: item))
                        Text(index % 3 == 0 ? item.label : " ")
                            .font(.system(size: 9, weight: .medium))
                            .opacity(0.85)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: maxBarHeight + 26, alignment: .bottom)
        }
    }

    private func barHeight(for item: WeatherWidgetEntry.RainItem) -> CGFloat {
        let ceiling = Format.precipitationCeiling(
            maxAmount: items.compactMap(\.precipitation).max() ?? 0)
        let amount = item.precipitation ?? 0
        // 降水代码但量为 0（毛毛雨）也画一根矮柱，不当没下。
        guard item.isRainy else { return 3 }
        return max(6, maxBarHeight * CGFloat(amount / ceiling))
    }

    /// 柱顶数字：微量标清（0.03mm），降水代码但量为 0 标「<0.1mm」。
    private func amountLabel(_ item: WeatherWidgetEntry.RainItem) -> String {
        if (item.precipitation ?? 0) <= 0, item.isRainy { return "<0.1mm" }
        return Format.mm(item.precipitation)
    }

    private func barColors(for item: WeatherWidgetEntry.RainItem) -> [Color] {
        let amount = item.precipitation ?? 0
        if amount >= 2.5 {
            return [Color(red: 0.22, green: 0.48, blue: 0.82),
                    Color(red: 0.42, green: 0.68, blue: 0.92)]
        }
        if amount >= 0.5 {
            return [Color(red: 0.26, green: 0.62, blue: 0.80),
                    Color(red: 0.48, green: 0.80, blue: 0.88)]
        }
        if item.isRainy {
            return [Color(red: 0.34, green: 0.74, blue: 0.68),
                    Color(red: 0.60, green: 0.87, blue: 0.79)]
        }
        return [foreground.opacity(0.25), foreground.opacity(0.40)]
    }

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
                    .font(.system(size: 13, weight: .medium))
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
