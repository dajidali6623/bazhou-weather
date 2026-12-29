import SwiftUI
import WidgetKit

/// 小组件视图：照苹果天气小组件做（da 2026-12-28「小组件也改成一模一样」）。
/// - 背景与主 App 新背景一致：全天气场景渐变（上深下浅三段，色值同
///   AnimatedWeatherBackground）+ 太阳/月亮光晕 + 晴天镜头光斑 + 羽化云团，
///   雨丝/雪点/雾带/星星静态点缀；不用写实照片云。统一白字。
/// - 版式照苹果：城市、温度、图标+状况、最高/最低，逐小时一排
///   （时刻/图标/降水概率/温度）。中尺寸左栏当前天气、右栏 5 小时；
///   大尺寸上当前+逐小时、下 5 日预报温度条。
/// - 保留 da 定版：未来 5 小时、显示更新时间不显示时钟、多色图标、
///   跟随系统深色（深色时背景整体压暗、白字不变）。
struct WeatherWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    var entry: WeatherWidgetEntry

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
                        .background(Color.black.opacity(0.35), in: Capsule())
                        .padding(.bottom, 6)
                }
            }
            .containerBackground(for: .widget) {
                // 真报霾（代码 49）时夜间版也用雾霾中灰底（照苹果），
                // 不被夜间版深蓝底盖掉（da 2026-12-29：小组件没有雾霾颜色）。
                if family == .systemMedium, colorScheme == .dark, !entry.daily.isEmpty,
                   (entry.sceneCode ?? entry.weatherCode) != 49 {
                    // 夜间版深色底（照苹果天气小组件夜间样式，da 2026-12-28 截图）。
                    LinearGradient(
                        colors: [Color(red: 0.12, green: 0.15, blue: 0.23),
                                 Color(red: 0.19, green: 0.23, blue: 0.32)],
                        startPoint: .top, endPoint: .bottom)
                } else {
                    WidgetWeatherBackground(entry: adjustedEntry, isSystemDark: colorScheme == .dark)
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
        // 当前图标/背景昼夜随系统外观，与主 App 一致。
        let entry = adjustedEntry
        switch family {
        case .systemMedium:
            MediumWidgetView(entry: entry)
        case .systemLarge:
            LargeWidgetView(entry: entry)
        case .accessoryCircular:
            CircularWidgetView(entry: entry)
        case .accessoryRectangular:
            RectangularWidgetView(entry: entry)
        default:
            SmallWidgetView(entry: entry)
        }
    }
}

// MARK: - 场景（与主 App AnimatedWeatherBackground.Scene 同判定、同色值）

private enum WidgetScene {
    case clear, cloudy, overcast, rain, thunder, snow, fog, haze, dust, wind, night, dawn, dusk

    init(entry: WeatherWidgetEntry, isSystemDark: Bool) {
        let code = entry.sceneCode ?? entry.weatherCode
        // 晨昏优先于晴/多云（降水/雾/阴不切晨昏）；系统深色时不启用，与主 App 一致。
        if entry.isDay, !isSystemDark,
           code == 0 || code == 1 || code == 2,
           let phase = Self.sunPhase(entry: entry) {
            self = phase
            return
        }
        // 雾霾：只有数据源真报霾（代码 49）才用中灰背景，AQI 高不切。
        if code == 49 {
            self = .haze
            return
        }
        if let code, [50, 101, 102, 104, 105].contains(code) {
            self = .dust
            return
        }
        if code == 103 {
            self = entry.isDay ? .wind : .night
            return
        }
        switch code {
        case 95, 96, 99:
            self = .thunder
        case 71, 73, 75, 77, 85, 86:
            self = .snow
        case 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82:
            self = .rain
        case 45, 48:
            self = .fog
        case 3:
            self = .overcast
        case 0, 1:
            self = entry.isDay ? .clear : .night
        case 2:
            self = entry.isDay ? .cloudy : .night
        default:
            self = entry.isDay ? .cloudy : .night
        }
    }

    /// 日出/日落 ±45 分钟内（按 entry 的日出日落时刻与抓取时间算）。
    private static func sunPhase(entry: WeatherWidgetEntry) -> WidgetScene? {
        func minutes(_ text: String?) -> Int? {
            guard let text else { return nil }
            let parts = text.split(separator: ":")
            guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1])
            else { return nil }
            return h * 60 + m
        }
        let now = Calendar.current.dateComponents([.hour, .minute], from: entry.date)
        let nowMinutes = (now.hour ?? 0) * 60 + (now.minute ?? 0)
        if let sunrise = minutes(entry.sunrise), abs(nowMinutes - sunrise) <= 45 {
            return .dawn
        }
        if let sunset = minutes(entry.sunset), abs(nowMinutes - sunset) <= 45 {
            return .dusk
        }
        return nil
    }

    /// 苹果式场景渐变（上深下浅三段），色值与主 App gradientStops 完全一致。
    func gradientStops(isDay: Bool) -> [Gradient.Stop] {
        func stops(_ top: (Double, Double, Double),
                   _ mid: (Double, Double, Double),
                   _ bottom: (Double, Double, Double)) -> [Gradient.Stop] {
            [
                .init(color: Color(red: top.0, green: top.1, blue: top.2), location: 0),
                .init(color: Color(red: mid.0, green: mid.1, blue: mid.2), location: 0.45),
                .init(color: Color(red: bottom.0, green: bottom.1, blue: bottom.2), location: 1)
            ]
        }
        if !isDay {
            switch self {
            case .snow:
                return stops((0.13, 0.20, 0.33), (0.22, 0.32, 0.46), (0.34, 0.44, 0.58))
            case .fog:
                return stops((0.16, 0.17, 0.19), (0.25, 0.26, 0.27), (0.36, 0.36, 0.34))
            case .haze:
                // 夜间雾霾照苹果小组件：中性中灰（不偏蓝、不压成深蓝夜底），
                // 只比白天雾霾略深，白字/白雾线仍清楚。
                return stops((0.42, 0.42, 0.41), (0.38, 0.38, 0.37), (0.34, 0.34, 0.33))
            case .dust:
                return stops((0.26, 0.24, 0.21), (0.37, 0.34, 0.30), (0.47, 0.43, 0.38))
            case .rain:
                return stops((0.09, 0.14, 0.23), (0.16, 0.23, 0.34), (0.26, 0.35, 0.47))
            case .thunder:
                return stops((0.06, 0.09, 0.17), (0.12, 0.17, 0.27), (0.20, 0.27, 0.39))
            default:
                return stops((0.03, 0.07, 0.19), (0.07, 0.14, 0.33), (0.13, 0.23, 0.44))
            }
        }
        switch self {
        case .clear:
            return stops((0.13, 0.38, 0.72), (0.27, 0.55, 0.85), (0.36, 0.58, 0.82))
        case .cloudy:
            return stops((0.20, 0.42, 0.66), (0.40, 0.60, 0.79), (0.45, 0.60, 0.74))
        case .overcast:
            return stops((0.33, 0.42, 0.52), (0.50, 0.59, 0.68), (0.48, 0.56, 0.65))
        case .fog:
            return stops((0.44, 0.46, 0.44), (0.58, 0.60, 0.56), (0.52, 0.53, 0.50))
        case .rain:
            return stops((0.18, 0.27, 0.39), (0.32, 0.42, 0.55), (0.46, 0.57, 0.69))
        case .thunder:
            return stops((0.12, 0.17, 0.28), (0.22, 0.30, 0.43), (0.34, 0.44, 0.57))
        case .snow:
            return stops((0.38, 0.50, 0.64), (0.55, 0.66, 0.78), (0.52, 0.63, 0.74))
        case .haze:
            return stops((0.66, 0.65, 0.62), (0.62, 0.61, 0.59), (0.57, 0.56, 0.54))
        case .dust:
            return stops((0.72, 0.64, 0.52), (0.68, 0.60, 0.49), (0.62, 0.54, 0.44))
        case .wind:
            return stops((0.24, 0.44, 0.66), (0.42, 0.60, 0.78), (0.48, 0.61, 0.74))
        case .dawn:
            return stops((0.16, 0.24, 0.48), (0.52, 0.42, 0.58), (0.96, 0.60, 0.36))
        case .dusk:
            return stops((0.10, 0.16, 0.38), (0.42, 0.30, 0.50), (0.92, 0.48, 0.28))
        case .night:
            return stops((0.03, 0.07, 0.19), (0.07, 0.14, 0.33), (0.13, 0.23, 0.44))
        }
    }
}

// MARK: - 背景：渐变 + 光晕/光斑 + 羽化云团 + 静态粒子（与主 App 同一套）

struct WidgetWeatherBackground: View {
    var entry: WeatherWidgetEntry
    var isSystemDark: Bool = false

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let scene = WidgetScene(entry: entry, isSystemDark: isSystemDark)
            ZStack {
                LinearGradient(stops: scene.gradientStops(isDay: entry.isDay),
                               startPoint: .top, endPoint: .bottom)

                softClouds(scene: scene, size: size)

                switch scene {
                case .clear:
                    sunGlow(size: size, strength: 1.0)
                    lensFlare(size: size)
                case .cloudy, .wind:
                    sunGlow(size: size, strength: 0.45)
                case .haze, .dust:
                    if entry.isDay { sunGlow(size: size, strength: 0.55) }
                case .dawn, .dusk:
                    horizonGlow(size: size)
                case .night:
                    moonGlow(size: size)
                    stars(size: size)
                case .overcast:
                    if !entry.isDay {
                        moonGlow(size: size)
                    }
                default:
                    EmptyView()
                }

                particles(scene: scene, size: size)

                // 可读性压暗：顶部与底部略深，与主 App 一致。
                LinearGradient(
                    stops: [
                        .init(color: Color.black.opacity(0.10), location: 0),
                        .init(color: Color.black.opacity(0.0), location: 0.35),
                        .init(color: Color.black.opacity(0.06), location: 0.75),
                        .init(color: Color.black.opacity(0.18), location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom)

                // 系统深色：保留场景色相整体压暗（夜景本身已深，只轻压）。
                // 雾霾中灰已按夜间定值，不再叠黑压暗，否则又变回深色无雾霾感。
                if isSystemDark, scene != .haze {
                    Color.black.opacity(scene == .night ? 0.15 : 0.34)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
    }

    /// 羽化云团布局同主 App softClouds（晴天一团没有，保持干净）。
    private func softClouds(scene: WidgetScene, size: CGSize) -> some View {
        struct Blob { var x: CGFloat; var y: CGFloat; var width: CGFloat
                      var opacity: Double; var tint: Color }
        let white = Color.white
        let blobs: [Blob]
        switch scene {
        case .clear:
            blobs = []
        case .cloudy, .wind:
            blobs = [
                Blob(x: 0.18, y: 0.06, width: 1.15, opacity: 0.50, tint: white),
                Blob(x: 0.82, y: 0.13, width: 1.05, opacity: 0.44, tint: white),
                Blob(x: 0.45, y: 0.24, width: 1.25, opacity: 0.34, tint: white),
                Blob(x: 0.95, y: 0.34, width: 0.95, opacity: 0.26, tint: white)
            ]
        case .overcast:
            let grey = entry.isDay ? Color(red: 0.82, green: 0.86, blue: 0.90)
                                   : Color(red: 0.35, green: 0.42, blue: 0.55)
            blobs = [
                Blob(x: 0.25, y: 0.05, width: 1.30, opacity: 0.55, tint: grey),
                Blob(x: 0.85, y: 0.16, width: 1.20, opacity: 0.48, tint: grey),
                Blob(x: 0.40, y: 0.28, width: 1.35, opacity: 0.40, tint: grey),
                Blob(x: 0.90, y: 0.42, width: 1.05, opacity: 0.30, tint: grey)
            ]
        case .rain, .thunder:
            let dark = scene == .thunder
                ? Color(red: 0.30, green: 0.36, blue: 0.46)
                : Color(red: 0.42, green: 0.50, blue: 0.60)
            blobs = [
                Blob(x: 0.30, y: 0.04, width: 1.35, opacity: 0.60, tint: dark),
                Blob(x: 0.88, y: 0.14, width: 1.20, opacity: 0.52, tint: dark),
                Blob(x: 0.45, y: 0.26, width: 1.30, opacity: 0.42, tint: dark)
            ]
        case .snow:
            blobs = [
                Blob(x: 0.25, y: 0.07, width: 1.20, opacity: 0.36, tint: white),
                Blob(x: 0.85, y: 0.18, width: 1.10, opacity: 0.30, tint: white),
                Blob(x: 0.45, y: 0.32, width: 1.20, opacity: 0.22, tint: white)
            ]
        case .fog:
            let tint = Color(red: 0.88, green: 0.88, blue: 0.84)
            blobs = [
                Blob(x: 0.30, y: 0.10, width: 1.30, opacity: 0.30, tint: tint),
                Blob(x: 0.85, y: 0.30, width: 1.20, opacity: 0.26, tint: tint),
                Blob(x: 0.40, y: 0.55, width: 1.35, opacity: 0.24, tint: tint)
            ]
        case .haze, .dust:
            let tint = Color(red: 0.93, green: 0.93, blue: 0.92)
            blobs = [
                Blob(x: 0.30, y: 0.10, width: 1.30, opacity: 0.08, tint: tint),
                Blob(x: 0.85, y: 0.32, width: 1.20, opacity: 0.06, tint: tint),
                Blob(x: 0.40, y: 0.58, width: 1.35, opacity: 0.05, tint: tint)
            ]
        case .dawn, .dusk:
            let tint = Color(red: 1.0, green: 0.78, blue: 0.66)
            blobs = [
                Blob(x: 0.25, y: 0.12, width: 1.20, opacity: 0.30, tint: tint),
                Blob(x: 0.85, y: 0.24, width: 1.10, opacity: 0.26, tint: tint),
                Blob(x: 0.45, y: 0.40, width: 1.25, opacity: 0.20, tint: tint)
            ]
        case .night:
            let tint = Color(red: 0.55, green: 0.65, blue: 0.85)
            blobs = [
                Blob(x: 0.80, y: 0.10, width: 1.10, opacity: 0.16, tint: tint),
                Blob(x: 0.25, y: 0.26, width: 1.20, opacity: 0.13, tint: tint),
                Blob(x: 0.85, y: 0.44, width: 1.00, opacity: 0.10, tint: tint)
            ]
        }
        return ZStack {
            ForEach(Array(blobs.enumerated()), id: \.offset) { _, blob in
                Ellipse()
                    .fill(blob.tint.opacity(blob.opacity))
                    .frame(width: size.width * blob.width,
                           height: size.width * blob.width * 0.42)
                    .blur(radius: max(14, min(size.width, size.height) * 0.16))
                    .position(x: size.width * blob.x, y: size.height * blob.y)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    /// 晴天太阳光晕：左上角，白芯 + 暖黄大光晕（静态版，位置同主 App）。
    private func sunGlow(size: CGSize, strength: Double) -> some View {
        let radius = max(size.width, size.height) * 0.62
        return ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [Color(red: 1.0, green: 0.92, blue: 0.72)
                                .opacity(0.55 * strength),
                             Color(red: 1.0, green: 0.88, blue: 0.60)
                                .opacity(0.22 * strength),
                             Color.clear],
                    center: .center, startRadius: 0, endRadius: radius / 2))
                .frame(width: radius, height: radius)
            Circle()
                .fill(RadialGradient(
                    colors: [Color.white.opacity(0.90 * strength),
                             Color(red: 1.0, green: 0.95, blue: 0.82)
                                .opacity(0.45 * strength),
                             Color.clear],
                    center: .center, startRadius: 0, endRadius: radius * 0.18))
                .frame(width: radius * 0.36, height: radius * 0.36)
        }
        .position(x: size.width * 0.04, y: size.height * 0.10)
    }

    /// 镜头光斑：沿太阳对角线的 faint 光圈，同主 App。
    private func lensFlare(size: CGSize) -> some View {
        let orbs: [(t: CGFloat, d: CGFloat, a: Double)] = [
            (0.30, 0.07, 0.16), (0.48, 0.17, 0.10), (0.62, 0.11, 0.12),
            (0.78, 0.23, 0.07), (0.94, 0.14, 0.09)
        ]
        let sun = CGPoint(x: size.width * 0.04, y: size.height * 0.10)
        let far = CGPoint(x: size.width * 0.96, y: size.height * 0.58)
        let scale = max(size.width, size.height)
        return ZStack {
            ForEach(Array(orbs.enumerated()), id: \.offset) { _, orb in
                Circle()
                    .fill(RadialGradient(
                        colors: [Color.white.opacity(orb.a),
                                 Color(red: 0.75, green: 0.85, blue: 1.0)
                                    .opacity(orb.a * 0.5),
                                 Color.clear],
                        center: .center, startRadius: 0, endRadius: orb.d * scale / 2))
                    .frame(width: orb.d * scale, height: orb.d * scale)
                    .position(x: sun.x + (far.x - sun.x) * orb.t,
                              y: sun.y + (far.y - sun.y) * orb.t)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    /// 晨昏地平线光晕：低位暖橙大光团。
    private func horizonGlow(size: CGSize) -> some View {
        let radius = max(size.width, size.height) * 0.70
        return ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [Color(red: 1.0, green: 0.62, blue: 0.32).opacity(0.48),
                             Color(red: 1.0, green: 0.55, blue: 0.38).opacity(0.20),
                             Color.clear],
                    center: .center, startRadius: 0, endRadius: radius / 2))
                .frame(width: radius, height: radius)
            Circle()
                .fill(RadialGradient(
                    colors: [Color(red: 1.0, green: 0.85, blue: 0.60).opacity(0.72),
                             Color.clear],
                    center: .center, startRadius: 0, endRadius: radius * 0.15))
                .frame(width: radius * 0.30, height: radius * 0.30)
        }
        .position(x: size.width * 0.50, y: size.height * 0.52)
    }

    /// 夜晚月光晕：左上清冷微光。
    private func moonGlow(size: CGSize) -> some View {
        let radius = max(size.width, size.height) * 0.44
        return ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [Color(red: 0.85, green: 0.90, blue: 1.0).opacity(0.30),
                             Color(red: 0.75, green: 0.84, blue: 1.0).opacity(0.10),
                             Color.clear],
                    center: .center, startRadius: 0, endRadius: radius / 2))
                .frame(width: radius, height: radius)
            Circle()
                .fill(RadialGradient(
                    colors: [Color.white.opacity(0.75), Color.clear],
                    center: .center, startRadius: 0, endRadius: radius * 0.11))
                .frame(width: radius * 0.22, height: radius * 0.22)
        }
        .position(x: size.width * 0.16, y: size.height * 0.09)
    }

    /// 夜晚星星：静态星点（小组件不跑动画）。
    private func stars(size: CGSize) -> some View {
        Canvas { context, canvasSize in
            for index in 0..<48 {
                let seedX = Self.unit(index, salt: 400)
                let seedY = Self.unit(index, salt: 401)
                let seedR = Self.unit(index, salt: 402)
                let radius = 0.6 + seedR * 1.1
                let center = CGPoint(x: seedX * canvasSize.width,
                                     y: canvasSize.height * (0.02 + seedY * 0.62))
                let rect = CGRect(x: center.x - radius, y: center.y - radius,
                                  width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: rect),
                             with: .color(Color.white.opacity(0.35 + seedR * 0.40)))
            }
        }
        .frame(width: size.width, height: size.height)
    }

    /// 雨丝/雪点/雾带静态层，密度克制不糊字。
    @ViewBuilder
    private func particles(scene: WidgetScene, size: CGSize) -> some View {
        switch scene {
        case .rain, .thunder:
            Canvas { context, canvasSize in
                var path = Path()
                for index in 0..<70 {
                    let seedX = Self.unit(index, salt: 21)
                    let seedY = Self.unit(index, salt: 22)
                    let length = 9 + Self.unit(index, salt: 23) * 14
                    let x = seedX * (canvasSize.width + 40) - 20
                    let y = seedY * canvasSize.height
                    path.move(to: CGPoint(x: x, y: y))
                    path.addLine(to: CGPoint(x: x - length * 0.22, y: y + length))
                }
                context.stroke(path,
                               with: .color(Color(red: 0.75, green: 0.86, blue: 0.98)
                                   .opacity(0.38)),
                               lineWidth: 1)
            }
            .frame(width: size.width, height: size.height)
        case .snow:
            Canvas { context, canvasSize in
                for index in 0..<56 {
                    let seedX = Self.unit(index, salt: 31)
                    let seedY = Self.unit(index, salt: 32)
                    let radius = 1.0 + Self.unit(index, salt: 34) * 1.8
                    let center = CGPoint(x: seedX * canvasSize.width,
                                         y: seedY * canvasSize.height)
                    let rect = CGRect(x: center.x - radius, y: center.y - radius,
                                      width: radius * 2, height: radius * 2)
                    context.fill(Path(ellipseIn: rect),
                                 with: .color(Color.white.opacity(0.55)))
                }
            }
            .frame(width: size.width, height: size.height)
        case .fog, .haze, .dust:
            ZStack {
                ForEach(0..<4, id: \.self) { layer in
                    Ellipse()
                        .fill(Color(red: 0.94, green: 0.94, blue: 0.93)
                            .opacity(0.14 + Double(layer) * 0.05))
                        .frame(width: size.width * 1.25,
                               height: size.height * 0.30)
                        .blur(radius: max(12, min(size.width, size.height) * 0.14))
                        .position(x: size.width * (layer % 2 == 0 ? 0.35 : 0.68),
                                  y: size.height * (0.30 + Double(layer) * 0.20))
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        default:
            Color.clear
        }
    }

    /// 确定性伪随机 0–1（同主 App Particles.unit 思路，静态布局每次一致）。
    private static func unit(_ index: Int, salt: Int) -> Double {
        var hash = UInt64(bitPattern: Int64(index &* 374761393 &+ salt &* 668265263))
        hash = (hash ^ (hash >> 13)) &* 1274126177
        hash ^= hash >> 16
        return Double(hash % 10000) / 10000.0
    }
}

// MARK: - 共用小件（苹果式：白字、多色图标）

/// 当前天气块：城市 / 大温度 / 图标+状况 / 最高最低（+更新时间）。
private struct CurrentWeatherBlock: View {
    var entry: WeatherWidgetEntry
    var tempSize: CGFloat = 46
    var showUpdated: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 3) {
                Text(entry.placeName)
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if entry.isCurrentLocation {
                    Image(systemName: "location.fill")
                        .font(.system(size: 11, weight: .semibold))
                }
            }
            Text(Format.temp(entry.temperature))
                .font(.system(size: tempSize, weight: .light).monospacedDigit())
                .lineLimit(1)
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                WeatherIcon(code: entry.weatherCode, isDay: entry.isDay, size: 17)
                Text(WeatherCodeInfo.text(entry.weatherCode))
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
            }
            Text("最高 \(Format.temp(entry.high)) 最低 \(Format.temp(entry.low))")
                .font(.system(size: 14).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if showUpdated, let updated = entry.updatedText {
                Text(updated)
                    .font(.system(size: 10))
                    .opacity(0.65)
                    .lineLimit(1)
            }
        }
        .foregroundStyle(.white)
    }
}

/// 逐小时整行（苹果式）：时刻 / 图标 / 温度，等宽列；
/// 降水概率 ≥10% 时图标下蓝字标概率（定高占位，温度始终对齐）；
/// 日落/日出格用日落/日出图标、时刻标 HH:mm。
private struct HourlyRow: View {
    var entry: WeatherWidgetEntry
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(entry.hourly.enumerated()), id: \.offset) { _, item in
                VStack(spacing: compact ? 2 : 4) {
                    Text(item.label)
                        .font(.system(size: compact ? 12 : 13, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(height: compact ? 14 : 16)
                    icon(for: item)
                        .frame(width: 30, height: compact ? 20 : 24)
                    Text(precipText(for: item))
                        .font(.system(size: compact ? 10 : 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color(red: 0.62, green: 0.85, blue: 1.0))
                        .lineLimit(1)
                        .frame(height: compact ? 11 : 13)
                    Text(Format.temp(item.temperature))
                        .font(.system(size: compact ? 15 : 16, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .frame(height: compact ? 17 : 19)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private func icon(for item: WeatherWidgetEntry.HourlyItem) -> some View {
        if item.isSunset || item.isSunrise {
            Image(systemName: item.isSunset ? "sunset.fill" : "sunrise.fill")
                .font(.system(size: 21))
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color(red: 1.0, green: 0.72, blue: 0.10),
                                 Color.white.opacity(0.9))
        } else {
            WeatherIcon(code: item.weatherCode, isDay: item.isDay, size: 22)
        }
    }

    private func precipText(for item: WeatherWidgetEntry.HourlyItem) -> String {
        guard let probability = item.precipitationProbability,
              probability >= 10 else { return " " }
        return Format.percent(probability)
    }
}

/// 状况图标+词（苹果式右上）：只有真报霾（代码 49）才按雾霾显示，AQI 高不切。
private struct ConditionBlock: View {
    var entry: WeatherWidgetEntry
    var iconSize: CGFloat = 24
    var alignment: HorizontalAlignment = .trailing

    private var isHaze: Bool {
        entry.weatherCode == 49
    }

    var body: some View {
        VStack(alignment: alignment, spacing: 1) {
            if isHaze {
                Image(systemName: entry.isDay ? "sun.haze.fill" : "moon.haze.fill")
                    .font(.system(size: iconSize))
                    .symbolRenderingMode(.palette)
                    // 照苹果：第一层雾线白色、第二层太阳金黄，中灰底对比清楚
                    .foregroundStyle(Color.white,
                                     Color(red: 1.0, green: 0.75, blue: 0.05))
            } else {
                WeatherIcon(code: entry.weatherCode, isDay: entry.isDay, size: iconSize)
            }
            Text(isHaze ? "雾霾" : WeatherCodeInfo.text(entry.weatherCode))
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1)
            HighLowText(entry: entry)
        }
        .foregroundStyle(.white)
    }
}

/// 最高/最低（苹果式：竖排小标签 + 大数字，永不截断）。
private struct HighLowText: View {
    var entry: WeatherWidgetEntry

    var body: some View {
        HStack(alignment: .center, spacing: 5) {
            highLow(label: "最高", value: entry.high)
            highLow(label: "最低", value: entry.low)
        }
        .foregroundStyle(.white)
    }

    private func highLow(label: String, value: Double?) -> some View {
        HStack(spacing: 2) {
            VStack(spacing: 0) {
                ForEach(Array(label), id: \.self) { character in
                    Text(String(character))
                        .font(.system(size: 10, weight: .medium))
                        .lineLimit(1)
                }
            }
            Text(Format.temp(value))
                .font(.system(size: 19, weight: .medium).monospacedDigit())
                .lineLimit(1)
        }
    }
}

// MARK: - 桌面小尺寸（苹果式：城市、温度、图标状况、高低温）

struct SmallWidgetView: View {
    var entry: WeatherWidgetEntry

    var body: some View {
        CurrentWeatherBlock(entry: entry)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - 桌面中尺寸（苹果式：左当前天气，右 5 小时逐小时）

struct MediumWidgetView: View {
    @Environment(\.colorScheme) private var colorScheme
    var entry: WeatherWidgetEntry

    var body: some View {
        // 夜晚模式随系统外观：系统深色切苹果夜间版（左当前+一句话、
        // 右 5 天预报），系统浅色保持逐时版，不按日落切。
        if colorScheme == .dark, !entry.daily.isEmpty {
            NightMediumWidgetView(entry: entry)
        } else {
            dayBody
        }
    }

    private var dailyRange: ClosedRange<Double> {
        let lows = entry.daily.prefix(5).compactMap(\.low)
        let highs = entry.daily.prefix(5).compactMap(\.high)
        let low = lows.min() ?? 0
        return low...max(highs.max() ?? low + 1, low + 1)
    }

    private var dayBody: some View {
        // 中号高度有限（约 155pt，扣系统边距后可用约 135pt）：
        // 上排约 64pt + 间距 4 + 逐时约 66pt，完整落在安全区内，
        // 不再上下裁切（build-85 城市名/图标与逐时温度被切）。
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 3) {
                        Text(entry.placeName)
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        if entry.isCurrentLocation {
                            Image(systemName: "location.fill")
                                .font(.system(size: 10, weight: .semibold))
                        }
                    }
                    .frame(height: 17)
                    Text(Format.temp(entry.temperature))
                        .font(.system(size: 38, weight: .light).monospacedDigit())
                        .lineLimit(1)
                        .frame(height: 40)
                    if let updated = entry.updatedText {
                        Text(updated)
                            .font(.system(size: 8))
                            .opacity(0.6)
                            .lineLimit(1)
                            .frame(height: 9)
                    }
                }
                Spacer(minLength: 0)
                ConditionBlock(entry: entry, iconSize: 20)
            }
            .foregroundStyle(.white)
            if !entry.hourly.isEmpty {
                HourlyRow(entry: entry, compact: true)
            } else if !entry.daily.isEmpty {
                // 高德无逐小时：下半截用 5 天行，不留空白。
                VStack(spacing: 0) {
                    ForEach(Array(entry.daily.prefix(3).enumerated()), id: \.offset) { _, day in
                        NightDailyRow(day: day, range: dailyRange)
                            .frame(maxHeight: .infinity)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - 桌面中尺寸夜间版（照苹果天气小组件晚上样式，da 2026-12-28 截图）
// 深色底；左：城市 / 大温度 / 温度计图标 + 一句话提示；
// 右：5 天预报行（星期 / 图标 / 低温 / 温度条 / 高温，数字不带 °）。

struct NightMediumWidgetView: View {
    var entry: WeatherWidgetEntry

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 3) {
                    Text(entry.placeName)
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if entry.isCurrentLocation {
                        Image(systemName: "location.fill")
                            .font(.system(size: 11, weight: .semibold))
                    }
                }
                Text(Format.temp(entry.temperature))
                    .font(.system(size: 50, weight: .light).monospacedDigit())
                    .lineLimit(1)
                    .frame(height: 54)
                Spacer(minLength: 2)
                if let hint = entry.tomorrowHint {
                    Image(systemName: "thermometer.medium")
                        .font(.system(size: 15, weight: .medium))
                        .padding(.bottom, 3)
                    Text(hint)
                        .font(.system(size: 13, weight: .medium))
                        .lineSpacing(2)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(width: 126, alignment: .leading)

            VStack(spacing: 0) {
                ForEach(Array(entry.daily.prefix(5).enumerated()), id: \.offset) { _, day in
                    NightDailyRow(day: day, range: temperatureRange,
                                  nightMode: true)
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var temperatureRange: ClosedRange<Double> {
        let lows = entry.daily.prefix(5).compactMap(\.low)
        let highs = entry.daily.prefix(5).compactMap(\.high)
        let low = lows.min() ?? 0
        let high = highs.max() ?? low + 1
        return low...max(high, low + 1)
    }
}

private struct NightDailyRow: View {
    var day: WeatherWidgetEntry.DailyItem
    var range: ClosedRange<Double>
    /// 夜间版：今天行用夜间图标、未来用白天图标；白天版全用白天值。
    var nightMode: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            Text(day.weekday.isEmpty ? day.label : day.weekday)
                .font(.system(size: 14, weight: .medium))
                .lineLimit(1)
                .frame(width: 32, alignment: .leading)
            WeatherIcon(code: nightMode && day.isToday
                            ? (day.nightWeatherCode ?? day.weatherCode)
                            : day.weatherCode,
                        isDay: !(nightMode && day.isToday), size: 16)
                .frame(width: 26, height: 18)
            Text(number(day.low))
                .font(.system(size: 14).monospacedDigit())
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
                .frame(width: 26, alignment: .trailing)
            temperatureBar
            Text(number(day.high))
                .font(.system(size: 14, weight: .medium).monospacedDigit())
                .lineLimit(1)
                .frame(width: 26, alignment: .trailing)
        }
        .frame(minHeight: 23)
    }

    private func number(_ value: Double?) -> String {
        guard let value else { return "—" }
        return "\(Int(value.rounded()))"
    }

    private var temperatureBar: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let start = fraction(day.low) * width
            let end = fraction(day.high) * width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.18))
                    .frame(height: 4)
                Capsule()
                    .fill(LinearGradient(
                        colors: [Color(red: 0.35, green: 0.75, blue: 0.85),
                                 Color(red: 0.45, green: 0.85, blue: 0.80)],
                        startPoint: .leading, endPoint: .trailing))
                    .frame(width: min(max(end - start, 6), max(width - start, 0)), height: 4)
                    .offset(x: start)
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

// MARK: - 桌面大尺寸（苹果式：上当前+逐小时，下 5 日预报温度条）

struct LargeWidgetView: View {
    var entry: WeatherWidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 3) {
                        Text(entry.placeName)
                            .font(.system(size: 17, weight: .semibold))
                            .lineLimit(1)
                        if entry.isCurrentLocation {
                            Image(systemName: "location.fill")
                                .font(.system(size: 12, weight: .semibold))
                        }
                    }
                    Text(Format.temp(entry.temperature))
                        .font(.system(size: 44, weight: .light).monospacedDigit())
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                ConditionBlock(entry: entry, iconSize: 26)
            }
            .foregroundStyle(.white)

            if !entry.hourly.isEmpty {
                HourlyRow(entry: entry, compact: true)
            }

            if !entry.daily.isEmpty {
                Divider().overlay(Color.white.opacity(0.35))
                VStack(spacing: 0) {
                    ForEach(Array(entry.daily.prefix(5).enumerated()), id: \.offset) { _, day in
                        DailyRow(day: day, range: temperatureRange,
                                 current: entry.temperature)
                    }
                }
            }

            Spacer(minLength: 0)
            if let updated = entry.updatedText {
                Text(updated)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// 5 日温度条的全局刻度（最低的最低 ~ 最高的最高）。
    private var temperatureRange: ClosedRange<Double> {
        let lows = entry.daily.prefix(5).compactMap(\.low)
        let highs = entry.daily.prefix(5).compactMap(\.high)
        let low = lows.min() ?? 0
        let high = highs.max() ?? low + 1
        return low...max(high, low + 1)
    }
}

/// 大尺寸逐日一行：星期 / 图标（+降水概率）/ 低温 / 渐变温度条 / 高温，
/// 今天的条上带当前温度白点，同苹果 10 日预报行。
private struct DailyRow: View {
    var day: WeatherWidgetEntry.DailyItem
    var range: ClosedRange<Double>
    var current: Double?

    var body: some View {
        HStack(spacing: 8) {
            Text(day.label)
                .font(.system(size: 15, weight: .medium))
                .lineLimit(1)
                .frame(width: 44, alignment: .leading)
            VStack(spacing: 0) {
                WeatherIcon(code: day.weatherCode, isDay: true, size: 19)
                    .frame(width: 28, height: 21)
                Text(precipText)
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color(red: 0.62, green: 0.85, blue: 1.0))
                    .lineLimit(1)
                    .frame(height: 11)
            }
            .frame(width: 34)
            Text(Format.temp(day.low))
                .font(.system(size: 15).monospacedDigit())
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
                .frame(width: 34, alignment: .trailing)
            temperatureBar
            Text(Format.temp(day.high))
                .font(.system(size: 15, weight: .medium).monospacedDigit())
                .lineLimit(1)
                .frame(width: 34, alignment: .leading)
        }
        .foregroundStyle(.white)
        .frame(height: 30)
    }

    private var precipText: String {
        guard let probability = day.precipitationProbability,
              probability >= 10 else { return " " }
        return Format.percent(probability)
    }

    private var temperatureBar: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let span = range.upperBound - range.lowerBound
            let start = fraction(day.low) * width
            let end = fraction(day.high) * width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.28))
                    .frame(height: 4)
                Capsule()
                    .fill(LinearGradient(
                        colors: [Color(red: 0.35, green: 0.78, blue: 0.85),
                                 Color(red: 0.55, green: 0.85, blue: 0.55),
                                 Color(red: 0.98, green: 0.75, blue: 0.30),
                                 Color(red: 0.98, green: 0.52, blue: 0.25)],
                        startPoint: .leading, endPoint: .trailing))
                    .frame(width: min(max(end - start, 6), max(width - start, 0)), height: 4)
                    .offset(x: start)
                if day.isToday, let current {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 7, height: 7)
                        .offset(x: min(max(fraction(current) * width - 3.5, 0),
                                       width - 7))
                }
            }
            .frame(height: geometry.size.height, alignment: .center)
            .opacity(span > 0 ? 1 : 0)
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
