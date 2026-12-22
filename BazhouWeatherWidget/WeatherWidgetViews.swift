import SwiftUI
import WidgetKit

/// 小组件视图：按 family 分发。
/// 背景用主 App 写实天空图随天气/昼夜变化（静态图，小组件不能动画），
/// 布局与字重对齐苹果天气小组件：温度大而轻、次要信息克制；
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

/// 天气场景：由场景代码（降水/雾霾提前切，见 WeatherSceneResolver）+ 昼夜决定。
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

    /// 写实天空图（与主 App 同图，图片集已复制进小组件 Assets）。
    var imageName: String {
        switch self {
        case .sunny: return "bg-sunny"
        case .cloudy, .overcast, .snow, .fog: return "bg-cloudy"
        case .rain: return "bg-rain"
        case .night: return "bg-night"
        }
    }

    /// 色调叠加：雪偏冷、雾霾灰黄、阴天压灰，其余不加。
    var tint: Color {
        switch self {
        case .snow:
            return Color(red: 0.62, green: 0.78, blue: 0.98).opacity(0.28)
        case .fog:
            return Color(red: 0.78, green: 0.72, blue: 0.52).opacity(0.42)
        case .overcast:
            return Color(red: 0.45, green: 0.52, blue: 0.62).opacity(0.30)
        case .cloudy:
            return Color(red: 0.45, green: 0.58, blue: 0.78).opacity(0.18)
        case .sunny, .rain, .night:
            return .clear
        }
    }

    /// 整体压暗强度：多云图本身偏亮灰，压得最重保白字清晰。
    var darken: Double {
        switch self {
        case .sunny: return 0.10
        case .cloudy: return 0.30
        case .overcast: return 0.32
        case .rain: return 0.16
        case .snow: return 0.24
        case .fog: return 0.30
        case .night: return 0.08
        }
    }
}

/// 写实天空图背景：aspectFill 裁切 + 色调叠加 + 轻微暗角/底部压暗。
/// 不再手绘椭圆云、太阳光晕、雨丝等图形装饰，质感对齐苹果天气小组件。
struct WidgetWeatherBackground: View {
    var entry: WeatherWidgetEntry

    private var scene: WidgetScene {
        WidgetScene(code: entry.sceneCode ?? entry.weatherCode, isDay: entry.isDay)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Image(scene.imageName)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height,
                           alignment: scene == .sunny ? .top : .center)
                    .clipped()
                // 场景色调（雪冷色 / 雾霾灰黄 / 阴天压灰）。
                Rectangle().fill(scene.tint)
                // 整体压暗 + 上下暗角，白字在亮云上也清晰。
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(scene.darken + 0.10), location: 0),
                        .init(color: .black.opacity(scene.darken), location: 0.45),
                        .init(color: .black.opacity(scene.darken + 0.16), location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom)
            }
        }
    }
}

// MARK: - 桌面小尺寸：城市、当前温度、图标、今日高低温

struct SmallWidgetView: View {
    var entry: WeatherWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(entry.placeName)
                .font(.system(size: 15, weight: .medium))
                .lineLimit(1)
            Text(Format.temp(entry.temperature))
                .font(.system(size: 44, weight: .light))
            Spacer(minLength: 0)
            WeatherIcon(code: entry.weatherCode, isDay: entry.isDay, size: 22)
            if let hint = entry.nextRainHint {
                // 未来 12 小时有明显降水时，优先提示降雨时段。
                Text(hint)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } else {
                Text(WeatherCodeInfo.text(entry.weatherCode))
                    .font(.system(size: 13, weight: .medium))
            }
            Text("最高\(Format.temp(entry.high)) 最低\(Format.temp(entry.low))")
                .font(.system(size: 13))
                .opacity(0.9)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - 桌面中尺寸：城市+大温度+状况高低温，右侧降雨/AQI，逐小时 5 列

struct MediumWidgetView: View {
    var entry: WeatherWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(entry.placeName)
                        .font(.system(size: 15, weight: .medium))
                        .lineLimit(1)
                    Text(Format.temp(entry.temperature))
                        .font(.system(size: 40, weight: .light))
                    Text("\(WeatherCodeInfo.text(entry.weatherCode))  最高\(Format.temp(entry.high)) 最低\(Format.temp(entry.low))")
                        .font(.system(size: 13, weight: .medium))
                        .opacity(0.95)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                // 右上只留降雨/AQI 小字，不再放大图标与背景重复。
                VStack(alignment: .trailing, spacing: 4) {
                    if let probability = entry.precipitationProbability {
                        Label("\(entry.precipitationKindText) \(Format.percent(probability))",
                              systemImage: entry.isSnow ? "cloud.snow.fill" : "cloud.rain.fill")
                            .font(.system(size: 13, weight: .medium))
                            .lineLimit(1)
                    }
                    if let aqi = entry.usAQI {
                        // 空气质量简要：US AQI 数值 + 等级（模型估算，口径见主 App）。
                        Label("空气 \(Int(aqi.rounded())) · \(Format.aqiLevel(aqi))",
                              systemImage: "leaf.fill")
                            .font(.system(size: 13, weight: .medium))
                            .lineLimit(1)
                    }
                }
                .padding(.top, 2)
            }

            Divider().overlay(Color.white.opacity(0.35))
            if entry.hasRainInNext12Hours {
                // 未来 12 小时有明显降水：逐小时降雨柱状图。
                RainChartView(items: entry.rainHourly, isSnow: entry.isSnow)
            } else if !entry.hourly.isEmpty {
                // 无雨：未来几小时温度/图标走势。
                HStack(spacing: 0) {
                    ForEach(entry.hourly) { item in
                        VStack(spacing: 3) {
                            Text(item.label)
                                .font(.system(size: 12, weight: .medium))
                                .opacity(0.85)
                            WeatherIcon(code: item.weatherCode, isDay: item.isDay, size: 20)
                            Text(Format.temp(item.temperature))
                                .font(.system(size: 15, weight: .medium))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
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
                    .font(.system(size: 13, weight: .medium))
                Text(rainPeriodText)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let maxProbability = items.compactMap(\.probability).max() {
                    Text("最大概率 \(Format.percent(maxProbability))")
                        .font(.system(size: 12, weight: .medium))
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
                            .font(.system(size: 10, weight: .medium))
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
                    .font(.system(size: 9, weight: .medium))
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
            Text(text).font(.system(size: 9, weight: .medium)).opacity(0.95)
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
