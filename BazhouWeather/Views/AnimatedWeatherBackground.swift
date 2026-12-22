import SwiftUI

/// 动态天气背景：参考苹果天气——写实云层集中在上半屏、下半屏深色渐变干净托住卡片。
/// 夜：深蓝夜空 + 真实云层 + 月亮藏云后 + 稀疏星星；各天气同为苹果式写实图 + 动态层。
/// - 所有场景：天空图缓慢缩放呼吸 + 微小横移（不整图拉动）+ 两层半透明云雾无缝飘移（远慢近快，视差）
/// - 晴：太阳光晕呼吸；夜：星星闪烁 + 月光晕呼吸
/// - 多云：蓝天多白云图（与晴的太阳蓝天、阴的满天灰云区分）
/// - 阴：满天灰云图；雾/雾霾：灰黄雾图 + 多层雾带横向漂移
/// - 雨：深灰蓝雨幕图 + 远近两层斜雨丝，按天气代码分强度；雷雨同图加深色罩 + 闪电
/// - 雪：冷白蓝灰雪景图 + 三层雪花飘落（远雪点/多数小雪花/少量稍大雪花，大小混搭飘摆自转）
/// - 夜：深蓝星月图；夜间雨/雪/雾在各自图上加深蓝罩压暗
///
/// 降水层可拆到前景（见 Mode）：雪花/雨丝飘在卡片上方才有临场感，
/// 雾带和闪电仍留在背景，避免糊住文字。前景层不挡触摸、整体略降透明度。
///
/// 性能：云层/光晕/星星全部是系统动画的变换与透明度（合成器处理，零逐帧重绘），
/// 只有雨/雪/雾粒子走 Canvas TimelineView 且数量封顶，滚动不抢帧。
/// 系统开启「减弱动态效果」时降级为静态画面（固定时刻的一帧，不跑动画）。
struct AnimatedWeatherBackground: View {
    /// 绘制模式：启动页无卡片用 full；首页背景用 backgroundOnly，
    /// 再叠一层 precipitationOnly 让雪/雨飘在卡片上方。
    enum Mode {
        case full
        case backgroundOnly
        case precipitationOnly
    }

    var weatherCode: Int?
    var isDay: Bool
    /// 首页滚动中：暂停粒子 TimelineView（雨/雪/雾的逐帧 Canvas 重绘），
    /// 把帧预算全让给滚动；云层/光晕是合成器变换动画，继续跑不抢帧。
    var paused: Bool = false
    var mode: Mode = .full

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 天空图微移偏移：幅度只 ±7pt，配合缩放呼吸营造缓慢流动感，
    /// 不再整张图从右拉到左（用户反馈像拉图片、且边缘易露接缝）。
    @State private var drift: CGFloat = -7
    /// 天空图缩放呼吸开关：1.06 ↔ 1.11，单程 24 秒。
    /// 放大余量保证微移时四边始终盖满屏幕，不露底、不露边。
    @State private var breathe = false
    /// 太阳/月亮光晕呼吸开关。
    @State private var glowPulse = false

    private var scene: Scene {
        Scene(weatherCode: weatherCode, isDay: isDay)
    }

    /// 本模式下是否需要跑粒子 TimelineView：
    /// 背景层只画雾带/闪电，前景层只画雪/雨，避免空转逐帧重绘。
    private var needsParticleCanvas: Bool {
        switch mode {
        case .full:
            return scene.needsParticles
        case .backgroundOnly:
            return scene == .fog || scene == .thunder
        case .precipitationOnly:
            return scene.isPrecipitation
        }
    }

    @ViewBuilder
    private var particleCanvas: some View {
        if reduceMotion {
            canvas(time: 12)
        } else {
            TimelineView(.animation(minimumInterval: scene.frameInterval,
                                    paused: paused)) { timeline in
                canvas(time: timeline.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    var body: some View {
        if mode == .precipitationOnly {
            // 前景降水层：全屏透明覆盖，雪/雨飘在卡片与按钮上方；
            // 不挡触摸，整体略降透明度，飘过文字时不影响阅读。
            // 非降水场景直接透明，不跑 TimelineView 空转。
            if needsParticleCanvas {
                particleCanvas
                    .opacity(scene == .snow ? 0.88 : 0.85)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            } else {
                Color.clear
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        } else {
            backgroundBody
        }
    }

    private var backgroundBody: some View {
        GeometryReader { geometry in
            ZStack {
                // 全屏场景渐变打底（图加载/边缘兜底），随天气+昼夜变色。
                LinearGradient(colors: scene.gradientColors(isDay: isDay),
                               startPoint: .top, endPoint: .bottom)

                skyImage(size: geometry.size)

                // 光晕层：晴天太阳呼吸、夜晚月光呼吸（变换+透明度动画，合成器处理）。
                if scene == .clearDay {
                    sunGlow(size: geometry.size)
                } else if scene == .night {
                    moonGlow(size: geometry.size)
                    if !reduceMotion {
                        StarTwinkleLayer(size: geometry.size)
                    }
                }

                // 云雾飘移层：远/近两层单向循环横移，制造云层流动的视差。
                // 纯 offset 变换动画，不逐帧重绘，滚动时不抢帧。
                cloudLayers(size: geometry.size)

                // 粒子层只在雨/雪/雾/雷时存在；晴/多云/阴/夜不跑 TimelineView，
                // 避免常驻 30fps 失效重绘和滚动抢帧。
                // backgroundOnly 时这里只剩雾带/闪电，雪/雨在前景层画。
                if needsParticleCanvas {
                    particleCanvas
                }
            }
            // 天气/昼夜切换时整幅背景交叉淡入淡出，像苹果天气换场景不跳切。
            .id("\(scene)-\(isDay)")
            .transition(.opacity)
        }
        .animation(.easeInOut(duration: 0.9), value: scene)
        .animation(.easeInOut(duration: 0.9), value: isDay)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// 全屏写实天空图：铺满整个屏幕缓慢横移，叠场景色罩与压暗渐变，
    /// 透明玻璃卡片透出背景的同时保证白字可读（雪/雾等浅场景压暗更强）。
    private func skyImage(size: CGSize) -> some View {
        ZStack {
            Image(scene.imageName(isDay: isDay))
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                // 缩放呼吸 + ±7pt 微移：放大余量盖住微移，四边不露底；
                // 动感来自缓慢推近/拉远，不再整图横向拉动。
                .scaleEffect(reduceMotion ? 1.08 : (breathe ? 1.11 : 1.06))
                .offset(x: drift)
                .clipped()

            // 场景色罩：强化区分并压暗浅场景（雪冷蓝灰/雾灰黄压暗保白字）。
            Rectangle().fill(scene.tint(isDay: isDay))

            // 可读性压暗：顶部与底部略深，中部透亮，卡片区白字清晰。
            LinearGradient(
                stops: [
                    .init(color: Color.black.opacity(0.14), location: 0),
                    .init(color: Color.black.opacity(0.04), location: 0.35),
                    .init(color: Color.black.opacity(0.10), location: 0.75),
                    .init(color: Color.black.opacity(0.22), location: 1)
                ],
                startPoint: .top, endPoint: .bottom)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        // 图片+色罩+压暗合成单层纹理，滚动时少几层全屏混合。
        .compositingGroup()
        .onAppear {
            guard !reduceMotion else { drift = 0; return }
            withAnimation(.easeInOut(duration: 30).repeatForever(autoreverses: true)) {
                drift = 7
            }
            withAnimation(.easeInOut(duration: 24).repeatForever(autoreverses: true)) {
                breathe = true
            }
            withAnimation(.easeInOut(duration: 5).repeatForever(autoreverses: true)) {
                glowPulse = true
            }
        }
    }

    /// 两层云雾飘移：远层小而淡、飘得慢；近层大而稍实、飘得快。
    /// 减弱动态效果时只静态叠一层，不启动画。
    @ViewBuilder
    private func cloudLayers(size: CGSize) -> some View {
        let style = scene.cloudStyle
        let layerHeight = size.height * 0.72
        ZStack(alignment: .topLeading) {
            CloudDriftLayer(width: size.width, height: layerHeight,
                            duration: style.farDuration, color: style.farColor,
                            opacity: style.farOpacity, count: 3, seedBase: 200,
                            animated: !reduceMotion)
            CloudDriftLayer(width: size.width, height: layerHeight,
                            duration: style.nearDuration, color: style.nearColor,
                            opacity: style.nearOpacity, count: 2, seedBase: 300,
                            animated: !reduceMotion)
        }
        .frame(width: size.width, height: layerHeight, alignment: .topLeading)
        // 底部渐隐：云雾层下缘不再硬切出一条横线。
        .mask(LinearGradient(
            stops: [
                .init(color: .white, location: 0),
                .init(color: .white, location: 0.72),
                .init(color: .clear, location: 1)
            ],
            startPoint: .top, endPoint: .bottom))
        .clipped()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
    }

    /// 晴天太阳光晕：右上暖黄径向光，缩放+透明度呼吸，光线微动。
    private func sunGlow(size: CGSize) -> some View {
        ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [Color(red: 1.0, green: 0.85, blue: 0.45)
                                .opacity(glowPulse ? 0.50 : 0.34),
                             Color(red: 1.0, green: 0.80, blue: 0.40).opacity(0.16),
                             Color.clear],
                    center: .center, startRadius: 0, endRadius: 190))
                .frame(width: 380, height: 380)
                .scaleEffect(glowPulse ? 1.14 : 0.96)
            Circle()
                .fill(RadialGradient(
                    colors: [Color.white.opacity(glowPulse ? 0.55 : 0.40),
                             Color.clear],
                    center: .center, startRadius: 0, endRadius: 70))
                .frame(width: 140, height: 140)
                .scaleEffect(glowPulse ? 1.10 : 0.94)
        }
        .position(x: size.width * 0.80, y: size.height * 0.11)
        .allowsHitTesting(false)
    }

    /// 夜晚月光晕：右上清冷微光，呼吸比太阳更慢更淡。
    private func moonGlow(size: CGSize) -> some View {
        Circle()
            .fill(RadialGradient(
                colors: [Color(red: 0.85, green: 0.90, blue: 1.0)
                            .opacity(glowPulse ? 0.34 : 0.22),
                         Color(red: 0.75, green: 0.84, blue: 1.0).opacity(0.10),
                         Color.clear],
                center: .center, startRadius: 0, endRadius: 150))
            .frame(width: 300, height: 300)
            .scaleEffect(glowPulse ? 1.12 : 0.96)
            .position(x: size.width * 0.19, y: size.height * 0.065)
            .allowsHitTesting(false)
    }

    private func canvas(time: TimeInterval) -> some View {
        Canvas { context, size in
            switch scene {
            case .clearDay, .cloudy, .overcast, .night:
                // 写实图片本身承担云层与光感，动态层保持克制、干净。
                break
            case .fog:
                // 雾带只在背景：飘到卡片上方会糊住文字。
                if mode != .precipitationOnly {
                    drawFog(context: &context, size: size, time: time)
                }
            case .rain(let intensity):
                if mode != .backgroundOnly {
                    drawRain(context: &context, size: size, time: time,
                             intensity: intensity)
                }
            case .thunder:
                // 雨丝飘在卡片上方，闪电微光留在背景，不闪到文字上。
                if mode != .backgroundOnly {
                    drawRain(context: &context, size: size, time: time,
                             intensity: 1.15)
                }
                if mode != .precipitationOnly {
                    drawLightning(context: &context, size: size, time: time)
                }
            case .snow:
                if mode != .backgroundOnly {
                    drawSnow(context: &context, size: size, time: time)
                }
            }
        }
    }

    // MARK: 场景判定

    enum Scene: Equatable {
        case clearDay, cloudy, overcast, fog, rain(intensity: Double), thunder, snow, night

        init(weatherCode: Int?, isDay: Bool) {
            switch weatherCode {
            case 95, 96, 99:
                self = .thunder
            case 71, 73, 75, 77, 85, 86:
                self = .snow
            case 51, 53, 55, 56, 57: // 毛毛雨
                self = .rain(intensity: 0.45)
            case 61, 80: // 小雨
                self = .rain(intensity: 0.65)
            case 63, 66, 67, 81: // 中雨 / 冻雨
                self = .rain(intensity: 0.9)
            case 65, 82: // 大雨 / 暴雨阵雨
                self = .rain(intensity: 1.3)
            case 45, 48: // 雾 / 雾凇
                self = .fog
            case 3: // 阴
                self = .overcast
            case 0, 1:
                self = isDay ? .clearDay : .night
            case 2:
                self = isDay ? .cloudy : .night
            default:
                self = .cloudy
            }
        }


        var needsParticles: Bool {
            switch self {
            case .fog, .rain, .thunder, .snow: return true
            case .clearDay, .cloudy, .overcast, .night: return false
            }
        }

        /// 降水场景：雪/雨飘到卡片上方的前景层（雾不算，留在背景）。
        var isPrecipitation: Bool {
            switch self {
            case .rain, .thunder, .snow: return true
            case .clearDay, .cloudy, .overcast, .fog, .night: return false
            }
        }

        /// 雨丝需要 30fps 才顺，雪/雾 20fps 足够。
        var frameInterval: Double {
            switch self {
            case .rain, .thunder: return 1.0 / 30.0
            default: return 1.0 / 20.0
            }
        }

        /// 每种天气一张专用图，不再借图：多云=蓝天多白云、阴=满天灰云、
        /// 雪=冷白雪景、雾=灰黄雾、雨/雷=深灰蓝雨幕、晴=太阳蓝天、夜=星月。
        /// 阴天夜里用夜图（灰云图是白天的，夜里会出现违和的亮灰）。
        func imageName(isDay: Bool) -> String {
            switch self {
            case .clearDay:
                return "bg-sunny"
            case .cloudy:
                return "bg-partly"
            case .overcast:
                return isDay ? "bg-overcast" : "bg-night"
            case .fog:
                return "bg-fog"
            case .rain, .thunder:
                return "bg-rain"
            case .snow:
                return "bg-snow"
            case .night:
                return "bg-night"
            }
        }

        /// 图片色调罩：专用图本身已贴合天气，色罩只做强化区分——
        /// 雨压深灰蓝、雷更深、雪冷白、雾灰黄；夜间降水/雾加深蓝罩压暗。
        func tint(isDay: Bool) -> Color {
            if !isDay {
                switch self {
                case .snow:
                    return Color(red: 0.05, green: 0.10, blue: 0.26).opacity(0.42)
                case .fog:
                    return Color(red: 0.06, green: 0.10, blue: 0.22).opacity(0.46)
                case .rain, .thunder, .night, .overcast:
                    break // 雨图/夜图本身已暗，走下面常规罩
                case .clearDay, .cloudy:
                    break // 夜里不会进这两个场景（已切夜场景）
                }
            }
            switch self {
            case .clearDay:
                return Color(red: 0.10, green: 0.28, blue: 0.55).opacity(0.08)
            case .cloudy:
                return Color(red: 0.16, green: 0.30, blue: 0.48).opacity(0.14)
            case .overcast:
                return Color(red: 0.20, green: 0.28, blue: 0.40).opacity(0.22)
            case .fog:
                // 雾/雾霾灰黄但压暗，统一白字可读。
                return Color(red: 0.34, green: 0.33, blue: 0.26).opacity(0.40)
            case .rain:
                return Color(red: 0.08, green: 0.16, blue: 0.30).opacity(0.20)
            case .thunder:
                return Color(red: 0.04, green: 0.07, blue: 0.18).opacity(0.38)
            case .snow:
                // 雪景冷白蓝灰压暗成蓝灰，雪花与白字都立得住。
                return Color(red: 0.22, green: 0.34, blue: 0.50).opacity(0.30)
            case .night:
                return Color(red: 0.04, green: 0.08, blue: 0.24).opacity(0.12)
            }
        }

        /// 全屏场景渐变（图片兜底/边缘）：晴蓝、多云灰蓝、阴灰、雨深灰蓝、
        /// 雪冷蓝灰、雾霾灰黄、夜深蓝；昼夜区分。
        func gradientColors(isDay: Bool) -> [Color] {
            if !isDay {
                switch self {
                case .snow:
                    return [Color(red: 0.16, green: 0.24, blue: 0.38),
                            Color(red: 0.28, green: 0.38, blue: 0.52)]
                case .fog:
                    return [Color(red: 0.22, green: 0.23, blue: 0.24),
                            Color(red: 0.34, green: 0.34, blue: 0.30)]
                default:
                    return [Color(red: 0.03, green: 0.06, blue: 0.18),
                            Color(red: 0.08, green: 0.14, blue: 0.32)]
                }
            }
            switch self {
            case .clearDay:
                return [Color(red: 0.16, green: 0.42, blue: 0.78),
                        Color(red: 0.45, green: 0.68, blue: 0.92)]
            case .cloudy:
                return [Color(red: 0.30, green: 0.48, blue: 0.68),
                        Color(red: 0.55, green: 0.68, blue: 0.82)]
            case .overcast:
                return [Color(red: 0.32, green: 0.40, blue: 0.50),
                        Color(red: 0.52, green: 0.60, blue: 0.68)]
            case .fog:
                return [Color(red: 0.42, green: 0.42, blue: 0.36),
                        Color(red: 0.58, green: 0.56, blue: 0.46)]
            case .rain:
                return [Color(red: 0.16, green: 0.26, blue: 0.38),
                        Color(red: 0.34, green: 0.46, blue: 0.58)]
            case .thunder:
                return [Color(red: 0.10, green: 0.16, blue: 0.28),
                        Color(red: 0.24, green: 0.34, blue: 0.48)]
            case .snow:
                return [Color(red: 0.36, green: 0.48, blue: 0.62),
                        Color(red: 0.58, green: 0.68, blue: 0.80)]
            case .night:
                return [Color(red: 0.03, green: 0.06, blue: 0.18),
                        Color(red: 0.08, green: 0.14, blue: 0.32)]
            }
        }

        /// 云雾飘移层样式：颜色/透明度/单程时长（秒，越小飘得越快）。
        /// 近层时长约远层的 0.65 倍，形成视差；雨/雷飘得更快，夜最慢。
        var cloudStyle: CloudStyle {
            switch self {
            case .clearDay:
                return CloudStyle(farColor: .white, nearColor: .white,
                                  farOpacity: 0.17, nearOpacity: 0.23,
                                  farDuration: 80, nearDuration: 52)
            case .cloudy:
                return CloudStyle(farColor: .white,
                                  nearColor: Color(red: 0.94, green: 0.96, blue: 0.98),
                                  farOpacity: 0.23, nearOpacity: 0.30,
                                  farDuration: 66, nearDuration: 42)
            case .overcast:
                return CloudStyle(farColor: Color(red: 0.90, green: 0.93, blue: 0.96),
                                  nearColor: Color(red: 0.76, green: 0.82, blue: 0.88),
                                  farOpacity: 0.26, nearOpacity: 0.32,
                                  farDuration: 60, nearDuration: 38)
            case .fog:
                return CloudStyle(farColor: Color(red: 0.93, green: 0.92, blue: 0.87),
                                  nearColor: Color(red: 0.90, green: 0.89, blue: 0.84),
                                  farOpacity: 0.20, nearOpacity: 0.25,
                                  farDuration: 74, nearDuration: 50)
            case .rain:
                return CloudStyle(farColor: Color(red: 0.82, green: 0.88, blue: 0.94),
                                  nearColor: Color(red: 0.68, green: 0.76, blue: 0.85),
                                  farOpacity: 0.19, nearOpacity: 0.24,
                                  farDuration: 50, nearDuration: 32)
            case .thunder:
                return CloudStyle(farColor: Color(red: 0.74, green: 0.80, blue: 0.88),
                                  nearColor: Color(red: 0.58, green: 0.66, blue: 0.76),
                                  farOpacity: 0.22, nearOpacity: 0.29,
                                  farDuration: 42, nearDuration: 27)
            case .snow:
                return CloudStyle(farColor: .white,
                                  nearColor: Color(red: 0.95, green: 0.97, blue: 1.0),
                                  farOpacity: 0.22, nearOpacity: 0.28,
                                  farDuration: 70, nearDuration: 46)
            case .night:
                return CloudStyle(farColor: Color(red: 0.78, green: 0.85, blue: 0.98),
                                  nearColor: Color(red: 0.66, green: 0.75, blue: 0.92),
                                  farOpacity: 0.09, nearOpacity: 0.12,
                                  farDuration: 88, nearDuration: 58)
            }
        }

    }

    struct CloudStyle {
        var farColor: Color
        var nearColor: Color
        var farOpacity: Double
        var nearOpacity: Double
        var farDuration: Double
        var nearDuration: Double
    }

    // MARK: 各元素绘制

    /// 云层：两层视差——远层小而淡、飘得慢；近层大而稍实、飘得快一点。
    /// 每朵云由多个大小不一的云团叠加，径向渐变羽化边缘，不再是硬边椭圆。
    private func drawClouds(context: inout GraphicsContext, size: CGSize,
                            time: TimeInterval, count: Int,
                            opacity: Double, speed: Double,
                            body: Color = .white,
                            shadow: Color = Color(red: 0.42, green: 0.52, blue: 0.68)) {
        for index in 0..<count {
            let isFar = index % 2 == 0
            let seed = Particles.unit(index, salt: 11)
            let jitter = Particles.unit(index, salt: 12)
            // 远层 0.55–0.85 倍，近层 1.0–1.45 倍
            let scale: CGFloat = isFar ? 0.55 + jitter * 0.3 : 1.0 + jitter * 0.45
            let cloudWidth = 210 * scale
            let travel = size.width + cloudWidth * 2
            let layerSpeed = speed * (isFar ? 0.45 : 1.0) * (0.8 + seed * 0.4)
            let x = wrap(seed * travel + time * layerSpeed,
                         modulus: travel) - cloudWidth
            // 按序号分带分布，避免云朵挤在一起；远层偏上、近层偏下
            let band = (Double(index) + 0.5) / Double(max(count, 1))
            let yBase = isFar ? 0.02 + band * 0.22 : 0.10 + band * 0.30
            let bob = sin(time * 0.25 + seed * 6.28) * 4
            let y = size.height * yBase + bob
            drawCloud(context: &context, origin: CGPoint(x: x, y: y),
                      scale: scale,
                      opacity: opacity * (isFar ? 0.55 : 1.0),
                      variant: index, body: body, shadow: shadow)
        }
    }

    /// 一朵云：云底灰蓝阴影 + 主体云团 + 顶部受光，三层叠加营造体积感。
    /// 每个云团用径向渐变填充，中心实、边缘透明，天然羽化。
    private func drawCloud(context: inout GraphicsContext, origin: CGPoint,
                           scale: CGFloat, opacity: Double, variant: Int,
                           body: Color = .white,
                           shadow: Color = Color(red: 0.42, green: 0.52, blue: 0.68)) {
        // 云团布局（dx, dy, 半径），以约 210pt 宽为基准；底部一排压平、顶部隆起不规则
        let puffs: [(dx: CGFloat, dy: CGFloat, r: CGFloat)] = [
            (30, 46, 34), (62, 34, 44), (102, 26, 52), (142, 34, 42),
            (174, 46, 32), (80, 48, 40), (124, 48, 38), (102, 54, 46)
        ]
        // 按变体做镜像和轻微抖动，每朵云长得不一样
        let mirror: CGFloat = variant % 3 == 2 ? -1 : 1
        func center(_ puff: (dx: CGFloat, dy: CGFloat, r: CGFloat),
                    dyOffset: CGFloat) -> CGPoint {
            let jx = (Particles.unit(variant, salt: 60 + Int(puff.dx)) - 0.5) * 10
            return CGPoint(x: origin.x + (105 + mirror * (puff.dx - 105) + jx) * scale,
                           y: origin.y + (puff.dy + dyOffset) * scale)
        }
        func fillPuff(_ puff: (dx: CGFloat, dy: CGFloat, r: CGFloat),
                      dyOffset: CGFloat, color: Color, alpha: Double) {
            let c = center(puff, dyOffset: dyOffset)
            let r = puff.r * scale
            let rect = CGRect(x: c.x - r, y: c.y - r * 0.78,
                              width: r * 2, height: r * 1.56)
            context.fill(
                Path(ellipseIn: rect),
                with: .radialGradient(
                    Gradient(colors: [color.opacity(alpha),
                                      color.opacity(alpha * 0.55),
                                      color.opacity(0)]),
                    center: c, startRadius: 0, endRadius: r
                )
            )
        }
        // 1) 云底阴影：整体下移的灰蓝云团
        for puff in puffs {
            fillPuff(puff, dyOffset: 12, color: shadow, alpha: opacity * 0.38)
        }
        // 2) 主体：白色云团
        for puff in puffs {
            fillPuff(puff, dyOffset: 0, color: body, alpha: opacity)
        }
        // 3) 顶部受光：只给隆起的几个云团加一层更白的高光
        for puff in puffs.prefix(5) {
            fillPuff((puff.dx, puff.dy, puff.r * 0.62),
                     dyOffset: -10, color: body, alpha: opacity * 0.55)
        }
    }

    /// 雾/雾霾：多层雾带横向漂移 + 底部浓雾，灰黄朦胧、远景被吞没。
    private func drawFog(context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        // 远处 faint 云影，几乎被雾吞掉
        drawClouds(context: &context, size: size, time: time,
                   count: 3, opacity: 0.16, speed: 3,
                   body: Color(red: 0.92, green: 0.91, blue: 0.86),
                   shadow: Color(red: 0.66, green: 0.66, blue: 0.62))
        let fogColor = Color(red: 0.93, green: 0.92, blue: 0.87)
        // 雾带：每层由几个宽扁羽化团块组成，层间反向慢漂，越靠下越浓
        for layer in 0..<6 {
            let depth = Double(layer) / 5.0
            let y = size.height * (0.16 + depth * 0.78)
            let dir: Double = layer % 2 == 0 ? 1 : -1
            let speed = 11 + depth * 17
            for blob in 0..<4 {
                let seed = Particles.unit(layer * 10 + blob, salt: 81)
                let w = size.width * (0.75 + seed * 0.65)
                let h = size.height * (0.13 + depth * 0.10)
                let travel = size.width + w
                let x = wrap(seed * travel + dir * time * speed * (0.7 + seed * 0.6),
                             modulus: travel) - w / 2
                let center = CGPoint(x: x, y: y + sin(time * 0.18 + seed * 6.28) * 6)
                let alpha = 0.16 + depth * 0.26
                // 椭圆渐变：先把坐标系纵向压扁再画正圆渐变，
                // 四周边缘 alpha 都归零——直接给椭圆填圆形渐变的话
                // 上下边羽化不完，会显出一条条波浪硬边。
                var blobContext = context
                blobContext.translateBy(x: center.x, y: center.y)
                blobContext.scaleBy(x: 1, y: h / w)
                blobContext.fill(
                    Path(ellipseIn: CGRect(x: -w / 2, y: -w / 2,
                                           width: w, height: w)),
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: fogColor.opacity(alpha), location: 0),
                            .init(color: fogColor.opacity(alpha * 0.4), location: 0.55),
                            .init(color: fogColor.opacity(0), location: 1)
                        ]),
                        center: .zero, startRadius: 0, endRadius: w / 2))
            }
        }
        // 整体雾幕：下半部更浓，能见度低的朦胧感
        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .linearGradient(
                Gradient(colors: [fogColor.opacity(0.06), fogColor.opacity(0.22)]),
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: 0, y: size.height)))
    }

    /// 雨丝：远近两层斜雨——远层细密淡、近层稍粗亮；intensity 按小/中/大雨缩放数量与速度。
    private func drawRain(context: inout GraphicsContext, size: CGSize,
                          time: TimeInterval, intensity: Double) {
        // (数量, 线宽, 透明度, 基础速度, 长度范围, salt 偏移)
        let layers: [(count: Int, width: CGFloat, alpha: Double,
                      speed: Double, len: ClosedRange<Double>, salt: Int)] = [
            (Int(75 * intensity), 0.7, 0.26, 460, 9...16, 21),
            (Int(48 * intensity), 1.4, 0.50, 740, 16...30, 91)
        ]
        for layer in layers {
            var path = Path()
            for index in 0..<layer.count {
                let seedX = Particles.unit(index, salt: layer.salt)
                let seedY = Particles.unit(index, salt: layer.salt + 1)
                let speed = (layer.speed + Particles.unit(index, salt: layer.salt + 2) * 320)
                    * (0.8 + intensity * 0.25)
                let length = layer.len.lowerBound
                    + Particles.unit(index, salt: layer.salt + 3)
                    * (layer.len.upperBound - layer.len.lowerBound)
                let travel = size.height + 80
                let y = wrap(seedY * travel + time * speed, modulus: travel) - 40
                // 斜飘：下落同时向左漂，雨丝倾斜约 13°
                let x = wrap(seedX * (size.width + 160) - y * 0.22,
                             modulus: size.width + 160) - 80
                path.move(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x - length * 0.22, y: y + length))
            }
            context.stroke(path,
                           with: .color(Color(red: 0.75, green: 0.86, blue: 0.98)
                               .opacity(layer.alpha)),
                           lineWidth: layer.width)
        }
    }

    /// 雪花飘落三层视差：远层小雪点、中层多数小六角雪花、近层少量稍大雪花，大小混搭。
    /// 雪花是六臂结晶形（主臂 + 两级分叉），下落时左右飘摆并缓慢自转，
    /// 大小/速度/转速各不相同。每层所有雪花合并成一条路径描边两次
    /// （冰蓝底 + 白芯，浅色背景上也看得清），总数克制、20fps，滚动时暂停。
    private func drawSnow(context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        // 远层：小圆点，慢而淡，营造纵深（参考图的小雪点）。
        for index in 0..<30 {
            let seedX = Particles.unit(index, salt: 31)
            let seedY = Particles.unit(index, salt: 32)
            let speed = 20 + Particles.unit(index, salt: 33) * 26 // pt/s
            let radius = 1.0 + Particles.unit(index, salt: 34) * 1.4
            let travel = size.height + 40
            let y = wrap(seedY * travel + time * speed, modulus: travel) - 20
            let sway = sin(time * (0.6 + seedX * 0.7) + seedY * 6.28) * 10
            let x = seedX * size.width + sway
            let rect = CGRect(x: x - radius, y: y - radius,
                              width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: rect),
                         with: .color(Color(red: 0.68, green: 0.80, blue: 0.94)
                             .opacity(0.55)))
        }
        // 中层：多数小六角雪花（3–6pt），稀疏淡蓝灰，是雪花主体。
        drawSnowflakeLayer(context: &context, size: size, time: time,
                           count: 16, radiusRange: 3...6, speedRange: 34...58,
                           swayAmplitude: 12, lineWidth: 0.8, alpha: 0.55, salt: 41)
        // 近层：少量稍大一点的雪花（9–11pt）点缀层次，数量压到 4 朵、
        // 透明度更低，整体仍小而轻，不抢画面。
        drawSnowflakeLayer(context: &context, size: size, time: time,
                           count: 4, radiusRange: 9...11, speedRange: 52...76,
                           swayAmplitude: 18, lineWidth: 1.1, alpha: 0.42, salt: 61)
    }

    /// 一层六角雪花：全部雪花拼进同一条 Path，一次描边画完。
    private func drawSnowflakeLayer(context: inout GraphicsContext, size: CGSize,
                                    time: TimeInterval, count: Int,
                                    radiusRange: ClosedRange<Double>,
                                    speedRange: ClosedRange<Double>,
                                    swayAmplitude: Double, lineWidth: CGFloat,
                                    alpha: Double, salt: Int) {
        var path = Path()
        for index in 0..<count {
            let seedX = Particles.unit(index, salt: salt)
            let seedY = Particles.unit(index, salt: salt + 1)
            let seedR = Particles.unit(index, salt: salt + 2)
            let seedS = Particles.unit(index, salt: salt + 3)
            let seedSpin = Particles.unit(index, salt: salt + 4)
            let radius = radiusRange.lowerBound
                + seedR * (radiusRange.upperBound - radiusRange.lowerBound)
            let speed = speedRange.lowerBound
                + seedS * (speedRange.upperBound - speedRange.lowerBound)
            let travel = size.height + radius * 4
            let y = wrap(seedY * travel + time * speed, modulus: travel) - radius * 2
            // 飘摆：横向正弦摆动 + 一点整体风漂，摆幅随雪花大小放大。
            let sway = sin(time * (0.5 + seedX * 0.6) + seedY * 6.28)
                * swayAmplitude * (0.6 + seedR * 0.7)
            let driftTravel = size.width + 80
            let x = wrap(seedX * driftTravel + time * 7, modulus: driftTravel) - 40 + sway
            // 自转：方向/快慢各异，±0.55 rad/s 以内，慢悠悠转。
            let rotation = seedSpin * 6.28 + time * (seedSpin - 0.5) * 1.1
            appendSnowflake(to: &path, center: CGPoint(x: x, y: y),
                            radius: radius, rotation: rotation)
        }
        // 双层描边：淡蓝灰底 + 白芯，轻氛围不抢字。
        context.stroke(path,
                       with: .color(Color(red: 0.62, green: 0.76, blue: 0.92)
                           .opacity(alpha)),
                       style: StrokeStyle(lineWidth: lineWidth * 1.7, lineCap: .round))
        context.stroke(path,
                       with: .color(Color.white.opacity(alpha * 0.85)),
                       style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
    }

    /// 一朵六角雪花：6 条主臂，每条带两级斜分叉，经典结晶形。
    private func appendSnowflake(to path: inout Path, center: CGPoint,
                                 radius: Double, rotation: Double) {
        for arm in 0..<6 {
            let angle = rotation + Double(arm) * Double.pi / 3
            let dir = CGPoint(x: cos(angle), y: sin(angle))
            let tip = CGPoint(x: center.x + dir.x * radius,
                              y: center.y + dir.y * radius)
            path.move(to: center)
            path.addLine(to: tip)
            // 两级分叉：靠内长、靠外短，向臂尖方向斜出约 40°。
            for (fraction, lengthScale) in [(0.42, 0.36), (0.68, 0.26)] {
                let base = CGPoint(x: center.x + dir.x * radius * fraction,
                                   y: center.y + dir.y * radius * fraction)
                let branchLength = radius * lengthScale
                for sign in [-1.0, 1.0] {
                    let branchAngle = angle + sign * 0.70
                    path.move(to: base)
                    path.addLine(to: CGPoint(
                        x: base.x + cos(branchAngle) * branchLength,
                        y: base.y + sin(branchAngle) * branchLength))
                }
            }
        }
    }

    /// 闪电：每约 7 秒一次短暂微光 + 偶现闪电形。
    private func drawLightning(context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let cycle = time.truncatingRemainder(dividingBy: 7)
        // 双闪：0.00–0.12 强、0.18–0.30 弱，其余时间无。
        let flash: Double
        switch cycle {
        case 0..<0.12: flash = 0.35
        case 0.18..<0.30: flash = 0.20
        default: flash = 0
        }
        guard flash > 0 else { return }
        context.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .color(Color.white.opacity(flash)))
        // 闪电形（锯齿多边形），位置随周期序号变化。
        let boltSeed = Particles.unit(Int(time / 7), salt: 51)
        let baseX = size.width * (0.2 + boltSeed * 0.6)
        let topY = size.height * 0.08
        var bolt = Path()
        bolt.move(to: CGPoint(x: baseX, y: topY))
        bolt.addLine(to: CGPoint(x: baseX - 16, y: topY + 70))
        bolt.addLine(to: CGPoint(x: baseX + 2, y: topY + 70))
        bolt.addLine(to: CGPoint(x: baseX - 22, y: topY + 150))
        bolt.addLine(to: CGPoint(x: baseX + 26, y: topY + 58))
        bolt.addLine(to: CGPoint(x: baseX + 8, y: topY + 58))
        bolt.addLine(to: CGPoint(x: baseX + 24, y: topY))
        bolt.closeSubpath()
        context.fill(bolt, with: .color(Color.yellow.opacity(0.85)))
    }

    private func wrap(_ value: Double, modulus: Double) -> Double {
        guard modulus > 0 else { return 0 }
        let result = value.truncatingRemainder(dividingBy: modulus)
        return result >= 0 ? result : result + modulus
    }
}

/// 单向循环飘移的云雾层：同一图案并排两份，offset 从 0 线性移到 -width 后无缝重置。
/// 整个动画只是图层变换，由合成器处理，不逐帧重绘，滚动时不抢帧；
/// 图案先 drawingGroup 栅格化成纹理，移动时零绘制成本。
private struct CloudDriftLayer: View {
    var width: CGFloat
    var height: CGFloat
    var duration: Double
    var color: Color
    var opacity: Double
    var count: Int
    var seedBase: Int
    var animated: Bool

    @State private var offset: CGFloat = 0

    var body: some View {
        HStack(spacing: 0) {
            pattern
            pattern
        }
        .frame(width: width * 2, height: height, alignment: .leading)
        .offset(x: offset)
        .frame(width: width, height: height, alignment: .leading)
        .clipped()
        .onAppear {
            guard animated, width > 0 else { return }
            withAnimation(.linear(duration: duration)
                .repeatForever(autoreverses: false)) {
                offset = -width
            }
        }
    }

    /// 一份可平铺的云雾图案：几个宽扁的羽化团块错落分布。
    /// 每个团块同时画在 x-width / x / x+width 三处（环绕复制），
    /// 贴边团块被裁掉的半边会由相邻图案的复制补齐——
    /// 两份图案拼接处和循环重置时都严丝合缝，没有竖直接缝。
    /// 渐变羽化更软（中段只剩三成），团块不再显出椭圆轮廓。
    private var pattern: some View {
        ZStack {
            ForEach(0..<(count * 3), id: \.self) { item in
                let index = item / 3
                let copy = CGFloat(item % 3 - 1) // -1 / 0 / +1 环绕复制
                let seedX = Particles.unit(index, salt: seedBase)
                let seedY = Particles.unit(index, salt: seedBase + 1)
                let seedS = Particles.unit(index, salt: seedBase + 2)
                let blobWidth = width * (0.55 + seedS * 0.55)
                Circle()
                    .fill(RadialGradient(
                        stops: [
                            .init(color: color.opacity(opacity * 0.8), location: 0),
                            .init(color: color.opacity(opacity * 0.28), location: 0.55),
                            .init(color: color.opacity(0), location: 1)
                        ],
                        center: .center, startRadius: 0,
                        endRadius: blobWidth / 2))
                    .frame(width: blobWidth, height: blobWidth)
                    .scaleEffect(x: 1, y: 0.34)
                    .position(x: (seedX + copy) * width,
                              y: height * (0.16 + seedY * 0.62))
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .drawingGroup()
    }
}

/// 夜晚星星闪烁：星点分三组静态绘制（Canvas 只画一次），
/// 各组透明度以不同周期呼吸，错相形成闪烁；纯透明度动画，合成器处理。
private struct StarTwinkleLayer: View {
    var size: CGSize

    var body: some View {
        ZStack {
            StarGroup(size: size, seedBase: 400, period: 2.6)
            StarGroup(size: size, seedBase: 500, period: 3.4)
            StarGroup(size: size, seedBase: 600, period: 4.3)
        }
        .allowsHitTesting(false)
    }

    private struct StarGroup: View {
        var size: CGSize
        var seedBase: Int
        var period: Double

        @State private var dim = false

        var body: some View {
            Canvas { context, canvasSize in
                for index in 0..<16 {
                    let seedX = Particles.unit(index, salt: seedBase)
                    let seedY = Particles.unit(index, salt: seedBase + 1)
                    let seedR = Particles.unit(index, salt: seedBase + 2)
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
            .opacity(dim ? 0.25 : 1)
            .onAppear {
                withAnimation(.easeInOut(duration: period)
                    .repeatForever(autoreverses: true)) {
                    dim = true
                }
            }
        }
    }
}

/// 确定性伪随机：同一粒子每帧位置一致，不用真随机（避免抖动）。
enum Particles {
    static func unit(_ index: Int, salt: Int) -> Double {
        let value = sin(Double(index * 127 + salt * 311) * 12.9898) * 43758.5453
        return value - floor(value)
    }
}
