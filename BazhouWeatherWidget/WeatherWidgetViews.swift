import SwiftUI
import WidgetKit

/// 小组件视图：照晚霞天气中号小组件版式复刻（布局借鉴，不抄素材）。
/// - 浅色：淡蓝灰底 + 黑字，右栏白色圆角内卡（弧形温度条 + 4 个逐小时）。
/// - 深色系统：深海军蓝底 + 白字，右卡深灰蓝。
/// - 真雾霾（数据源真报霾、代码 49）：中灰底（保留 build-128 规则，
///   AQI 高本身不切雾霾），左栏白字、右卡仍白卡黑字保可读。
/// - 数据逻辑/Provider 不动：逐小时、降水概率、更新时间/源名照旧取 entry。
/// - 注：entry 目前没有体感温度字段，左栏该行暂显今日高/低；
///   Provider 补 apparentTemperature 后把 highLowLine 换成「体感 x°」即可。
struct WeatherWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    var entry: WeatherWidgetEntry

    private var palette: WidgetPalette {
        WidgetPalette(entry: entry, isDark: colorScheme == .dark)
    }

    var body: some View {
        content
            .overlay(alignment: .bottom) {
                // 锁屏小尺寸不叠底部胶囊挤压内容，原因写进矩形版详情行。
                if family != .accessoryCircular,
                   family != .accessoryRectangular,
                   let hint = overlayHint {
                    Text(hint)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.55), in: Capsule())
                        .padding(.bottom, 6)
                }
            }
            .containerBackground(for: .widget) {
                if family == .accessoryCircular || family == .accessoryRectangular {
                    Color.clear
                } else {
                    WidgetBackdrop(palette: palette)
                }
            }
    }

    /// 底部胶囊文案：示例标「示例」；失败按原因给不同指引。
    private var overlayHint: String? {
        if entry.isExample { return "示例" }
        guard entry.temperature == nil else { return nil }
        let small = family == .systemSmall
        switch entry.failure {
        case .missingKey:
            return small ? "长按编辑填 Key"
                         : "还没填 Key · 长按编辑把 App 里的 Key 粘进去"
        case .invalidKey:
            return small ? "Key 不对 · 长按编辑检查"
                         : "Key 不对或无权限 · 长按编辑检查 Key"
        case .rateLimited:
            return small ? "请求太频繁 · 稍后再看"
                         : "请求太频繁或额度用完 · 稍后再看"
        case .network:
            return small ? "网络不通 · 点开 App 刷新"
                         : "网络不通 · 点开 App 下拉刷新"
        case .noData, nil:
            return entry.isFailed || entry.needsToken
                ? "暂无数据 · 点开 App 刷新" : nil
        }
    }

    private var adjustedEntry: WeatherWidgetEntry {
        var copy = entry
        // 昼夜与主 App 统一随系统外观：系统浅色即使实际夜晚也按白天，
        // 系统深色按夜晚。逐小时图标仍按各自时刻昼夜，不动。
        copy.isDay = colorScheme != .dark
        return copy
    }

    @ViewBuilder
    private var content: some View {
        let entry = adjustedEntry
        switch family {
        case .systemMedium:
            MediumWidgetView(entry: entry, palette: palette)
        case .systemLarge:
            LargeWidgetView(entry: entry, palette: palette)
        case .accessoryCircular:
            CircularWidgetView(entry: entry)
        case .accessoryRectangular:
            RectangularWidgetView(entry: entry)
        default:
            SmallWidgetView(entry: entry, palette: palette)
        }
    }
}

// MARK: - 配色（晚霞式：浅色淡蓝灰/深色海军蓝/真雾霾中灰）

struct WidgetPalette {
    var background: [Color]
    var ink: Color
    var secondary: Color
    var card: Color
    var cardInk: Color
    var cardSecondary: Color
    var track: Color
    var accent: Color
    var precip: Color
    /// 左栏图标是否在浅底上（云体加深）；雾霾灰底用浅云+白雾线。
    var leftIconOnLight: Bool
    /// 右卡图标是否在浅底上（白卡时 true，深灰卡时 false）。
    var cardIconOnLight: Bool
    var isHaze: Bool

    init(entry: WeatherWidgetEntry, isDark: Bool) {
        // 雾霾判定与 build-128 一致：只有真报霾（代码 49）才切中灰，
        // AQI 高不切；深色系统下雾霾也保持中灰，不被海军蓝盖掉。
        isHaze = (entry.sceneCode ?? entry.weatherCode) == 49
        if isHaze {
            background = [Color(red: 0.58, green: 0.58, blue: 0.56),
                          Color(red: 0.47, green: 0.47, blue: 0.45)]
            ink = .white
            secondary = Color.white.opacity(0.80)
            card = Color.white.opacity(0.96)
            cardInk = Color(red: 0.08, green: 0.10, blue: 0.13)
            cardSecondary = Color(red: 0.42, green: 0.47, blue: 0.53)
            track = Color(red: 0.84, green: 0.88, blue: 0.92)
            accent = Color(red: 0.04, green: 0.52, blue: 0.46)
            precip = Color(red: 0.10, green: 0.42, blue: 0.85)
            leftIconOnLight = false
            cardIconOnLight = true
        } else if isDark {
            background = [Color(red: 0.05, green: 0.09, blue: 0.18),
                          Color(red: 0.08, green: 0.14, blue: 0.25)]
            ink = .white
            secondary = Color.white.opacity(0.66)
            card = Color(red: 0.15, green: 0.20, blue: 0.29)
            cardInk = .white
            cardSecondary = Color.white.opacity(0.62)
            track = Color.white.opacity(0.20)
            accent = Color(red: 0.30, green: 0.85, blue: 0.74)
            precip = Color(red: 0.55, green: 0.80, blue: 1.0)
            leftIconOnLight = false
            cardIconOnLight = false
        } else {
            background = [Color(red: 0.89, green: 0.93, blue: 0.97),
                          Color(red: 0.79, green: 0.87, blue: 0.94)]
            ink = Color(red: 0.07, green: 0.09, blue: 0.12)
            secondary = Color(red: 0.40, green: 0.46, blue: 0.53)
            card = .white
            cardInk = Color(red: 0.07, green: 0.09, blue: 0.12)
            cardSecondary = Color(red: 0.42, green: 0.47, blue: 0.53)
            track = Color(red: 0.84, green: 0.89, blue: 0.93)
            accent = Color(red: 0.04, green: 0.54, blue: 0.47)
            precip = Color(red: 0.10, green: 0.42, blue: 0.85)
            leftIconOnLight = true
            cardIconOnLight = true
        }
        // 经典瓷白：瓷白底+黑字（经典版式，浅色版）。
        if entry.styleRaw == "classicPorcelain", !isHaze {
            background = [Color(red: 0.98, green: 0.99, blue: 1.0),
                          Color(red: 0.93, green: 0.95, blue: 0.97)]
            ink = Color(red: 0.07, green: 0.09, blue: 0.12)
            secondary = Color(red: 0.42, green: 0.47, blue: 0.53)
            card = Color(red: 0.94, green: 0.96, blue: 0.98)
            cardInk = ink
            cardSecondary = secondary
            track = Color(red: 0.84, green: 0.89, blue: 0.93)
            accent = Color(red: 0.04, green: 0.54, blue: 0.47)
            precip = Color(red: 0.10, green: 0.42, blue: 0.85)
            leftIconOnLight = true
            cardIconOnLight = true
        }
        // 经典模式照晚霞截图：蓝灰渐变底+白字+深蓝透卡（雾霾仍中灰）。
        if entry.styleRaw == "classic", !isHaze {
            background = [Color(red: 0.42, green: 0.56, blue: 0.72),
                          Color(red: 0.24, green: 0.40, blue: 0.60)]
            ink = .white
            secondary = Color.white.opacity(0.78)
            card = Color(red: 0.16, green: 0.32, blue: 0.52).opacity(0.72)
            cardInk = .white
            cardSecondary = Color.white.opacity(0.72)
            track = Color.white.opacity(0.30)
            accent = Color(red: 0.45, green: 0.95, blue: 0.85)
            precip = Color(red: 0.65, green: 0.85, blue: 1.0)
            leftIconOnLight = false
            cardIconOnLight = false
        }
    }
}

/// 背景：淡色渐变 + 右上柔光，清爽不抢字（不画场景云雨）。
private struct WidgetBackdrop: View {
    var palette: WidgetPalette

    var body: some View {
        ZStack {
            LinearGradient(colors: palette.background,
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(
                colors: [Color.white.opacity(palette.isHaze ? 0.10 : 0.35),
                         Color.clear],
                center: UnitPoint(x: 0.92, y: 0.02),
                startRadius: 0, endRadius: 220)
        }
    }
}

// MARK: - 共用小件

/// 左栏：定位箭头+城市 / 大温度 / 图标+状况 / 高低（体感位）/ AQI+刻度 / 更新。
private struct LeftColumn: View {
    var entry: WeatherWidgetEntry
    var palette: WidgetPalette
    var tempSize: CGFloat = 37
    var showAQI: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 3) {
                if entry.isCurrentLocation || entry.streetName != nil {
                    Image(systemName: "location.north.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(palette.accent)
                        .rotationEffect(.degrees(45))
                }
                Text(entry.streetName ?? entry.placeName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .allowsTightening(true)
            }
            .frame(height: 17)

            Text(Format.temp(entry.temperature))
                .font(.system(size: tempSize, weight: .medium, design: .rounded)
                    .monospacedDigit())
                .foregroundStyle(palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(height: tempSize + 3, alignment: .leading)

            HStack(spacing: 4) {
                WeatherIcon(code: entry.weatherCode, isDay: entry.isDay,
                            size: 13, onLightBackground: palette.leftIconOnLight)
                Text(conditionText)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(height: 16)

            // 只显体感，不显最高/最低（da 定版）；体感缺失时留空行保版式。
            Text(entry.apparentTemperature != nil
                 ? "体感 \(Format.temp(entry.apparentTemperature))" : " ")
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(palette.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(height: 14)

            Spacer(minLength: 2)

            if showAQI {
                AQIBlock(entry: entry, palette: palette)
            }
        }
    }
}

extension LeftColumn {
    /// 状况词照晚霞：阴→阴天、晴→晴朗/晴夜，其余原词。
    var conditionText: String {
        switch entry.weatherCode {
        case 3: return "阴天"
        case 0: return entry.isDay ? "晴朗" : "晴夜"
        default: return WeatherCodeInfo.text(entry.weatherCode)
        }
    }
}

/// US AQI 数值 + 小刻度条（位置按 AQI/300，颜色随等级段）。
/// 口径为 US AQI（da 定版：数据国内、标准国外），不用中国 AQI 分级词。
private struct AQIBlock: View {
    var entry: WeatherWidgetEntry
    var palette: WidgetPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text("US AQI")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.secondary)
                Text(entry.usAQI.map { "\(Int($0.rounded()))" } ?? "—")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(palette.ink)
            }
            .frame(height: 14)
            tickScale
                .frame(height: 9)
        }
    }

    private var levelColor: Color {
        guard let aqi = entry.usAQI else { return palette.secondary }
        switch aqi {
        case ..<51: return Color(red: 0.10, green: 0.62, blue: 0.35)
        case ..<101: return Color(red: 0.75, green: 0.62, blue: 0.05)
        case ..<151: return Color(red: 0.92, green: 0.50, blue: 0.10)
        case ..<201: return Color(red: 0.88, green: 0.25, blue: 0.22)
        case ..<301: return Color(red: 0.58, green: 0.30, blue: 0.72)
        default: return Color(red: 0.55, green: 0.16, blue: 0.25)
        }
    }

    /// 15 根小竖刻度，当前 AQI 所在根加高加粗并染等级色。
    private var tickScale: some View {
        let count = 15
        let active: Int? = entry.usAQI.map {
            min(count - 1, max(0, Int($0 / 300 * Double(count))))
        }
        return HStack(alignment: .center, spacing: 3) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == active ? levelColor
                          : palette.secondary.opacity(0.35))
                    .frame(width: index == active ? 3.5 : 2.5,
                           height: index == active ? 9 : 6)
            }
        }
    }
}

/// 右栏内卡：弧形温度条（低/当前/高）+ 4 个逐小时（现在起）。
/// 无逐小时（如高德）时下半截换 3 天行，不留空白。降水逻辑不变。
private struct RightCard: View {
    var entry: WeatherWidgetEntry
    var palette: WidgetPalette

    var body: some View {
        VStack(spacing: 2) {
            ArcTemperatureGauge(entry: entry, palette: palette)
                .frame(height: 46)
            if !entry.hourly.isEmpty {
                HourlyColumns(entry: entry, palette: palette)
            } else if !entry.daily.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(entry.daily.prefix(3).enumerated()),
                            id: \.offset) { _, day in
                        DailyRow(day: day, range: dailyRange,
                                 current: entry.temperature,
                                 palette: palette, compact: true)
                            .frame(maxHeight: .infinity)
                    }
                }
            } else {
                Spacer(minLength: 0)
                Text("暂无逐小时预报")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.cardSecondary)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.card,
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: Color.black.opacity(0.06), radius: 6, y: 2)
    }

    private var dailyRange: ClosedRange<Double> {
        let lows = entry.daily.prefix(5).compactMap(\.low)
        let highs = entry.daily.prefix(5).compactMap(\.high)
        let low = lows.min() ?? 0
        return low...max(highs.max() ?? low + 1, low + 1)
    }
}

/// 弧形温度条：浅弧刻度轨 + 低→当前青绿填充段 + 两端圆点，
/// 下方低（灰）/当前（粗黑）/高（灰）三数按位置对齐。
private struct ArcTemperatureGauge: View {
    var entry: WeatherWidgetEntry
    var palette: WidgetPalette

    private var low: Double? { entry.low ?? entry.hourly.compactMap(\.temperature).min() }
    private var high: Double? { entry.high ?? entry.hourly.compactMap(\.temperature).max() }
    private var current: Double? { entry.temperature }

    /// 刻度范围：照晚霞低/高点落在弧约 25%/75% 处，
    /// 两侧各外扩半个温差。小温差时不能再保底外扩 2°，
    /// 否则当前=最高时指针只到 67%，和最高标签对不上。
    private var range: ClosedRange<Double> {
        let values = [low, high, current].compactMap { $0 }
        guard let minValue = values.min(), let maxValue = values.max() else {
            return 0...10
        }
        let span = max(maxValue - minValue, 1)
        let pad = span * 0.5
        return (minValue - pad)...(maxValue + pad)
    }

    /// 低点位置：当前不高于最低时，低点左移留一小段填充
    /// （照晚霞当前=最低时两点仍分开），其余按刻度。
    private var lowFraction: Double {
        let currentF = fraction(current)
        let lowF = fraction(low)
        if current != nil, low != nil, currentF <= lowF {
            return max(currentF - 0.11, 0.02)
        }
        return lowF
    }

    /// 当前与最高四舍五入同值时只显粗体当前数，不再并排两个同数。
    private var showHighLabel: Bool {
        guard let current, let high else { return high != nil }
        return Int(current.rounded()) != Int(high.rounded())
    }

    private func fraction(_ value: Double?) -> Double {
        guard let value else { return 0 }
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return min(max((value - range.lowerBound) / span, 0), 1)
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let arcHeight: CGFloat = 24
            let xs = labelPositions(width: width)
            let lowX = xs.low
            let currentX = xs.current
            let highX = xs.high
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    var context = context
                    drawArc(context: &context, size: size)
                }
                .frame(width: width, height: arcHeight)
                .clipped()
                label(Format.temp(low), x: lowX, bold: false)
                    .offset(y: arcHeight + 2)
                label(Format.temp(current), x: currentX, bold: true)
                    .offset(y: arcHeight - 1)
                if showHighLabel {
                    label(Format.temp(high), x: highX, bold: false)
                        .offset(y: arcHeight + 2)
                }
            }
        }
    }

    /// 三数 x 按弧上点位对齐：当前数恒在指针正下方不挪，
    /// 只有灰色低/高数在太近时向外让开，避免叠字。
    private func labelPositions(width: CGFloat)
        -> (low: CGFloat, current: CGFloat, high: CGFloat) {
        var lowX = clampX(lowFraction, width: width)
        let currentX = clampX(fraction(current), width: width)
        var highX = clampX(fraction(high), width: width)
        if currentX - lowX < 34 { lowX = max(14, currentX - 34) }
        if showHighLabel, highX - currentX < 34 {
            highX = min(width - 14, currentX + 34)
        }
        return (lowX, currentX, highX)
    }

    /// 标签 x 与弧上点位同一映射（圆弧正弦投影），不用线性近似，
    /// 免得指针和正下方数字错开几 pt。
    private func clampX(_ fraction: Double, width: CGFloat) -> CGFloat {
        let halfAngle = 22.0 * Double.pi / 180
        let inset: CGFloat = 8
        let radius = (width / 2 - inset) / CGFloat(sin(halfAngle))
        let angle = -Double.pi / 2 - halfAngle + 2 * halfAngle * fraction
        let x = width / 2 + radius * CGFloat(cos(angle))
        return min(max(x, 14), width - 14)
    }

    private func label(_ text: String, x: CGFloat, bold: Bool) -> some View {
        Text(text)
            .font(.system(size: bold ? 13.5 : 12,
                          weight: bold ? .bold : .regular).monospacedDigit())
            .foregroundStyle(bold ? palette.cardInk : palette.cardSecondary)
            .lineLimit(1)
            .frame(width: 36, height: 16)
            .position(x: x, y: 8)
    }

    private func drawArc(context: inout GraphicsContext, size: CGSize) {
        // 浅弧：半角 28°，圆心在弧下方。
        let halfAngle = 22.0 * Double.pi / 180
        let inset: CGFloat = 8
        let radius = (size.width / 2 - inset) / CGFloat(sin(halfAngle))
        let center = CGPoint(x: size.width / 2,
                             y: 8 + radius)
        let start = Angle(radians: -Double.pi / 2 - halfAngle)
        let end = Angle(radians: -Double.pi / 2 + halfAngle)
        func angle(_ fraction: Double) -> Angle {
            Angle(radians: start.radians
                  + (end.radians - start.radians) * fraction)
        }
        func point(_ fraction: Double, radiusOffset: CGFloat = 0) -> CGPoint {
            let a = angle(fraction).radians
            let r = radius + radiusOffset
            return CGPoint(x: center.x + r * CGFloat(cos(a)),
                           y: center.y + r * CGFloat(sin(a)))
        }

        // 底轨
        var track = Path()
        track.addArc(center: center, radius: radius,
                     startAngle: start, endAngle: end, clockwise: false)
        context.stroke(track, with: .color(palette.track),
                       style: StrokeStyle(lineWidth: 7, lineCap: .round))

        // 刻度小线（轨内侧）
        var ticks = Path()
        for index in 0...24 {
            let f = Double(index) / 24
            ticks.move(to: point(f, radiusOffset: -7))
            ticks.addLine(to: point(f, radiusOffset: index % 6 == 0 ? 1 : -2))
        }
        context.stroke(ticks,
                       with: .color(palette.cardSecondary.opacity(0.45)),
                       lineWidth: 1)

        // 低 → 当前填充段（当前不高于低时低点左移留一小段）
        let lowF = lowFraction
        let currentF = fraction(current)
        if low != nil, current != nil, abs(currentF - lowF) > 0.005 {
            var fill = Path()
            fill.addArc(center: center, radius: radius,
                        startAngle: angle(min(lowF, currentF)),
                        endAngle: angle(max(lowF, currentF)),
                        clockwise: false)
            context.stroke(fill, with: .color(palette.accent.opacity(0.85)),
                           style: StrokeStyle(lineWidth: 7, lineCap: .round))
        }

        // 低点（小白芯）与当前点（大环）
        if low != nil {
            let p = point(lowF)
            context.fill(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3,
                                                width: 6, height: 6)),
                         with: .color(palette.card))
            context.stroke(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3,
                                                  width: 6, height: 6)),
                           with: .color(palette.accent), lineWidth: 1.6)
        }
        if current != nil {
            let p = point(currentF)
            context.fill(Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6,
                                                width: 12, height: 12)),
                         with: .color(palette.card))
            context.stroke(Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6,
                                                  width: 12, height: 12)),
                           with: .color(palette.accent), lineWidth: 3)
            context.fill(Path(ellipseIn: CGRect(x: p.x - 2.2, y: p.y - 2.2,
                                                width: 4.4, height: 4.4)),
                         with: .color(palette.accent))
        }
    }
}

/// 4 个逐小时列：现在（青绿粗）/时刻 · 图标 · 降水%（蓝，定高）· 温度。
private struct HourlyColumns: View {
    var entry: WeatherWidgetEntry
    var palette: WidgetPalette

    /// 照晚霞第一格「现在」：旧快照逐小时从下一整点起时，
    /// 用实况温度/状况补第一格，后面接 3 个整点。
    private var displayItems: [WeatherWidgetEntry.HourlyItem] {
        if entry.hourly.first?.label == "现在" {
            return Array(entry.hourly.prefix(4))
        }
        let now = WeatherWidgetEntry.HourlyItem(
            label: "现在", temperature: entry.temperature,
            weatherCode: entry.weatherCode, isDay: entry.isDay,
            precipitationProbability: nil)
        let rest = entry.hourly.filter { !$0.isSunset && !$0.isSunrise }
        return [now] + Array(rest.prefix(3))
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(displayItems.enumerated()),
                    id: \.offset) { _, item in
                VStack(spacing: 2) {
                    Text(item.label)
                        .font(.system(size: 12,
                                      weight: item.label == "现在" ? .bold : .medium)
                            .monospacedDigit())
                        .foregroundStyle(item.label == "现在"
                                         ? palette.accent : palette.cardSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(height: 15)
                    icon(for: item)
                        .frame(width: 24, height: 17)
                    Text(precipText(for: item))
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(palette.precip)
                        .lineLimit(1)
                        .frame(height: 13)
                    Text(Format.temp(item.temperature))
                        .font(.system(size: 14.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(palette.cardInk)
                        .lineLimit(1)
                        .frame(height: 17)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private func icon(for item: WeatherWidgetEntry.HourlyItem) -> some View {
        if item.isSunset || item.isSunrise {
            Image(systemName: item.isSunset ? "sunset.fill" : "sunrise.fill")
                .font(.system(size: 16))
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color(red: 1.0, green: 0.72, blue: 0.10),
                                 palette.cardSecondary)
        } else {
            WeatherIcon(code: item.weatherCode, isDay: item.isDay, size: 16,
                        onLightBackground: palette.cardIconOnLight)
        }
    }

    private func precipText(for item: WeatherWidgetEntry.HourlyItem) -> String {
        guard let probability = item.precipitationProbability,
              probability >= 10 else { return " " }
        return Format.percent(probability)
    }
}

/// 逐日一行（大号/无逐小时回退共用）：星期 / 图标 / 低温 / 温度条 / 高温。
private struct DailyRow: View {
    var day: WeatherWidgetEntry.DailyItem
    var range: ClosedRange<Double>
    var current: Double?
    var palette: WidgetPalette
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 7) {
            Text(day.weekday.isEmpty ? day.label : day.weekday)
                .font(.system(size: compact ? 13 : 15, weight: .medium))
                .foregroundStyle(palette.cardInk)
                .lineLimit(1)
                .frame(width: compact ? 36 : 44, alignment: .leading)
            WeatherIcon(code: day.weatherCode, isDay: true,
                        size: compact ? 16 : 19,
                        onLightBackground: palette.cardIconOnLight)
                .frame(width: 26, height: compact ? 18 : 22)
            Text(Format.temp(day.low))
                .font(.system(size: compact ? 13 : 15).monospacedDigit())
                .foregroundStyle(palette.cardSecondary)
                .lineLimit(1)
                .frame(width: 32, alignment: .trailing)
            temperatureBar
            Text(Format.temp(day.high))
                .font(.system(size: compact ? 13 : 15, weight: .medium)
                    .monospacedDigit())
                .foregroundStyle(palette.cardInk)
                .lineLimit(1)
                .frame(width: 32, alignment: .leading)
        }
        .frame(minHeight: compact ? 22 : 30)
    }

    private var temperatureBar: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let start = fraction(day.low) * width
            let end = fraction(day.high) * width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.track)
                    .frame(height: 4)
                Capsule()
                    .fill(LinearGradient(
                        colors: [Color(red: 0.30, green: 0.72, blue: 0.85),
                                 Color(red: 0.45, green: 0.82, blue: 0.55),
                                 Color(red: 0.98, green: 0.72, blue: 0.28)],
                        startPoint: .leading, endPoint: .trailing))
                    .frame(width: min(max(end - start, 6), max(width - start, 0)),
                           height: 4)
                    .offset(x: start)
                if day.isToday, let current {
                    Circle()
                        .fill(palette.card)
                        .overlay(Circle().strokeBorder(palette.cardSecondary,
                                                       lineWidth: 1))
                        .frame(width: 7, height: 7)
                        .offset(x: min(max(fraction(current) * width - 3.5, 0),
                                       max(width - 7, 0)))
                }
            }
            .frame(height: geometry.size.height, alignment: .center)
        }
        .frame(height: 12)
    }

    private func fraction(_ value: Double?) -> CGFloat {
        guard let value else { return 0 }
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return CGFloat(min(max((value - range.lowerBound) / span, 0), 1))
    }
}

// MARK: - 桌面小尺寸（同风格：城市/大温度/状况/高低/AQI）

struct SmallWidgetView: View {
    var entry: WeatherWidgetEntry
    var palette: WidgetPalette

    var body: some View {
        if entry.styleRaw == "classic" || entry.styleRaw == "classicPorcelain" {
            // 经典小号：地点/大温度/状况/高低，照经典版式收紧。
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 3) {
                    Text(entry.streetName ?? entry.placeName)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.65)
                    if entry.isCurrentLocation || entry.streetName != nil {
                        Image(systemName: "location.north.fill")
                            .font(.system(size: 9, weight: .bold))
                            .rotationEffect(.degrees(45))
                    }
                }
                Text(Format.temp(entry.temperature))
                    .font(.system(size: 42, weight: .light, design: .rounded)
                        .monospacedDigit())
                HStack(spacing: 4) {
                    WeatherIcon(code: entry.weatherCode, isDay: entry.isDay,
                                size: 14,
                                onLightBackground: palette.leftIconOnLight)
                    Text(entry.weatherCode == 3 ? "阴天"
                         : WeatherCodeInfo.text(entry.weatherCode))
                        .font(.system(size: 14, weight: .medium))
                }
                Text("最高\(Format.temp(entry.high)) 最低\(Format.temp(entry.low))")
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(palette.secondary)
            }
            .foregroundStyle(palette.ink)
            .padding(.leading, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            LeftColumn(entry: entry, palette: palette, tempSize: 41)
                .padding(.leading, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

// MARK: - 桌面中尺寸（晚霞版式：左当前+AQI，右白卡弧形条+4 逐小时）

struct MediumWidgetView: View {
    var entry: WeatherWidgetEntry
    var palette: WidgetPalette

    var body: some View {
        if entry.styleRaw == "classic" || entry.styleRaw == "classicPorcelain" {
            ClassicMediumView(entry: entry, palette: palette)
        } else {
            // 右边小卡片照晚霞占比加大：左栏收窄、右卡贴边。
            HStack(alignment: .center, spacing: 6) {
                LeftColumn(entry: entry, palette: palette)
                    .frame(width: 96, alignment: .leading)
                    .layoutPriority(1)
                RightCard(entry: entry, palette: palette)
            }
            .padding(.leading, 16)
            .padding(.trailing, 6)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// 经典版式（照晚霞经典小组件截图）：左上地点+大温度，右上图标/状况/
/// 最高最低，下排 6 个逐小时（现在起）。瓷白同版式浅色。
private struct ClassicMediumView: View {
    var entry: WeatherWidgetEntry
    var palette: WidgetPalette

    private var items: [WeatherWidgetEntry.HourlyItem] {
        let rest = entry.hourly.filter { !$0.isSunset && !$0.isSunrise }
        if rest.first?.label == "现在" { return Array(rest.prefix(6)) }
        let now = WeatherWidgetEntry.HourlyItem(
            label: "现在", temperature: entry.temperature,
            weatherCode: entry.weatherCode, isDay: entry.isDay)
        return [now] + Array(rest.prefix(5))
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 3) {
                        Text(entry.streetName ?? entry.placeName)
                            .font(.system(size: 16, weight: .semibold))
                            .lineLimit(1).minimumScaleFactor(0.65)
                        if entry.isCurrentLocation || entry.streetName != nil {
                            Image(systemName: "location.north.fill")
                                .font(.system(size: 10, weight: .bold))
                                .rotationEffect(.degrees(45))
                        }
                    }
                    Text(Format.temp(entry.temperature))
                        .font(.system(size: 40, weight: .light, design: .rounded)
                            .monospacedDigit())
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 1) {
                    WeatherIcon(code: entry.weatherCode, isDay: entry.isDay,
                                size: 17,
                                onLightBackground: palette.leftIconOnLight)
                    Text(conditionText)
                        .font(.system(size: 15, weight: .medium))
                    HStack(spacing: 8) {
                        highLow(label: "最高", value: entry.high)
                        highLow(label: "最低", value: entry.low)
                    }
                }
            }
            .foregroundStyle(palette.ink)
            HStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    VStack(spacing: 2) {
                        Text(item.label)
                            .font(.system(size: 12.5, weight: .medium)
                                .monospacedDigit())
                            .foregroundStyle(palette.secondary)
                        WeatherIcon(code: item.weatherCode, isDay: item.isDay,
                                    size: 15,
                                    onLightBackground: palette.leftIconOnLight)
                            .frame(height: 16)
                        Text(precipText(item))
                            .font(.system(size: 10, weight: .semibold)
                                .monospacedDigit())
                            .foregroundStyle(palette.precip)
                            .frame(height: 12)
                        Text(Format.temp(item.temperature))
                            .font(.system(size: 14, weight: .medium)
                                .monospacedDigit())
                            .foregroundStyle(palette.ink)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func highLow(label: String, value: Double?) -> some View {
        HStack(spacing: 2) {
            Text(label)
                .font(.system(size: 9))
                .foregroundStyle(palette.secondary)
                .frame(width: 11)
                .lineLimit(2)
            Text(Format.temp(value))
                .font(.system(size: 15, weight: .medium).monospacedDigit())
        }
    }

    private func precipText(_ item: WeatherWidgetEntry.HourlyItem) -> String {
        guard let probability = item.precipitationProbability,
              probability >= 10 else { return " " }
        return Format.percent(probability)
    }

    private var conditionText: String {
        switch entry.weatherCode {
        case 3: return "阴天"
        case 0: return entry.isDay ? "晴朗" : "晴夜"
        default: return WeatherCodeInfo.text(entry.weatherCode)
        }
    }
}

// MARK: - 桌面大尺寸（上：中号版式；下：白卡 5 日行）

struct LargeWidgetView: View {
    var entry: WeatherWidgetEntry
    var palette: WidgetPalette

    var body: some View {
        VStack(spacing: 10) {
            if entry.styleRaw == "classic" || entry.styleRaw == "classicPorcelain" {
                ClassicMediumView(entry: entry, palette: palette)
                    .frame(height: 148)
            } else {
                HStack(alignment: .center, spacing: 10) {
                    LeftColumn(entry: entry, palette: palette, tempSize: 43)
                        .padding(.leading, 8)
                        .frame(width: 140, alignment: .leading)
                        .layoutPriority(1)
                    RightCard(entry: entry, palette: palette)
                }
                .frame(height: 148)
            }

            if !entry.daily.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(entry.daily.prefix(5).enumerated()),
                            id: \.offset) { _, day in
                        DailyRow(day: day, range: temperatureRange,
                                 current: entry.temperature, palette: palette)
                            .frame(maxHeight: .infinity)
                        if day.label != entry.daily.prefix(5).last?.label {
                            Divider().overlay(palette.track)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.card,
                            in: RoundedRectangle(cornerRadius: 22,
                                                 style: .continuous))
                .shadow(color: Color.black.opacity(0.06), radius: 6, y: 2)
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var temperatureRange: ClosedRange<Double> {
        let lows = entry.daily.prefix(5).compactMap(\.low)
        let highs = entry.daily.prefix(5).compactMap(\.high)
        let low = lows.min() ?? 0
        return low...max(highs.max() ?? low + 1, low + 1)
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

// MARK: - 锁屏矩形：城市、温度、状况、高低温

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
        if entry.isExample { return "示例" }
        if entry.temperature == nil {
            switch entry.failure {
            case .missingKey: return "还没填 Key · 长按编辑"
            case .invalidKey: return "Key 不对 · 长按编辑检查"
            case .rateLimited: return "请求太频繁 · 稍后再看"
            case .network: return "网络不通"
            case .noData, nil: return "暂无数据"
            }
        }
        let parts = [WeatherCodeInfo.text(entry.weatherCode),
                     "\(Format.temp(entry.high))/\(Format.temp(entry.low))"]
        return parts.joined(separator: " · ")
    }
}
