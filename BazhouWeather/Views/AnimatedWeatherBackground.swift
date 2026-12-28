import SwiftUI

/// 动态天气背景：照苹果天气学——干净的场景渐变 + 太阳/月亮光晕 + 镜头光斑
/// + 柔和羽化云团，不用写实照片云（用户 2026-12-28 对比截图指出照片背景没学到）。
/// - 晴：蓝渐变（上深下浅）+ 左上角太阳光晕呼吸 + 沿对角线的 faint 光斑，画面干净无云
/// - 多云：灰蓝渐变 + 左上被云层柔化的太阳光 + 大团羽化云；阴：灰蓝渐变 + 层叠云带
/// - 雨/雷：深灰蓝渐变 + 顶部云团压顶，雨丝/闪电粒子照旧；雪：冷蓝灰渐变 + 雪花
/// - 雾：灰渐变 + 雾带漂移；夜：深蓝渐变 + 月光晕 + 星星闪烁 + faint 云团
/// - 云雾飘移层保留两层视差（晴天压到几乎看不见，保持干净）
///
/// 降水层可拆到前景（见 Mode）：雪花/雨丝飘在卡片上方才有临场感，
/// 雾带和闪电仍留在背景，避免糊住文字。前景层不挡触摸、整体略降透明度。
///
/// 性能：渐变/光晕/云团是静态层（drawingGroup 栅格化），动画只有变换与透明度
/// （合成器处理，零逐帧重绘），雨/雪/雾粒子走 Canvas TimelineView 且数量封顶。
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
    /// 日出/日落时段（按当地实际日出日落算，±45 分钟内）：晴/多云时切晨昏背景，
    /// 像苹果天气清晨粉橙、黄昏紫橙。系统深色夜晚模式下不启用。
    var sunPhase: SunPhase = .day
    /// 雾霾（US AQI ≥200）：与雾分开，灰黄暖调 + 雾带。
    var isHaze: Bool = false

    enum SunPhase { case day, dawn, dusk }
    /// 首页滚动中：暂停粒子 TimelineView（雨/雪/雾的逐帧 Canvas 重绘），
    /// 把帧预算全让给滚动；云层/光晕是合成器变换动画，继续跑不抢帧。
    var paused: Bool = false
    var mode: Mode = .full

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 太阳/月亮光晕呼吸开关。
    @State private var glowPulse = false

    private var scene: Scene {
        Scene(weatherCode: weatherCode, isDay: isDay, sunPhase: sunPhase, isHaze: isHaze)
    }

    /// 本模式下是否需要跑粒子 TimelineView：
    /// 背景层只画雾带/闪电，前景层只画雪/雨，避免空转逐帧重绘。
    private var needsParticleCanvas: Bool {
        switch mode {
        case .full:
            return scene.needsParticles
        case .backgroundOnly:
            return scene == .fog || scene == .haze || scene == .thunder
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
                skyLayer(size: geometry.size)

                if scene == .night && !reduceMotion {
                    StarTwinkleLayer(size: geometry.size)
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
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 5).repeatForever(autoreverses: true)) {
                glowPulse = true
            }
        }
    }

    /// 苹果式天空层：场景渐变打底 + 太阳/月亮光晕与光斑 + 羽化云团 + 可读性压暗。
    /// 全部静态绘制栅格化成一层纹理，只有光晕呼吸是透明度/缩放动画。
    private func skyLayer(size: CGSize) -> some View {
        ZStack {
            LinearGradient(stops: scene.gradientStops(isDay: isDay),
                           startPoint: .top, endPoint: .bottom)

            softClouds(size: size)

            if scene == .clearDay {
                sunGlow(size: size, strength: 1.0)
                lensFlare(size: size)
            } else if scene == .cloudy {
                // 多云的太阳被云层柔化：只剩一团 diffused 光，不出光斑。
                sunGlow(size: size, strength: 0.45)
            } else if scene == .dawn || scene == .dusk {
                horizonGlow(size: size)
            } else if scene == .night || (!isDay && scene == .overcast) {
                moonGlow(size: size)
            }

            // 可读性压暗：顶部与底部略深，中部透亮，卡片区白字清晰。
            LinearGradient(
                stops: [
                    .init(color: Color.black.opacity(0.10), location: 0),
                    .init(color: Color.black.opacity(0.0), location: 0.35),
                    .init(color: Color.black.opacity(0.06), location: 0.75),
                    .init(color: Color.black.opacity(0.18), location: 1)
                ],
                startPoint: .top, endPoint: .bottom)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    /// 一团羽化云：宽扁椭圆 + 大半径模糊，边缘完全化开，没有照片云的硬轮廓。
    private struct CloudBlob: Identifiable {
        var id: Int
        var x: CGFloat       // 相对宽度的中心位置
        var y: CGFloat       // 相对高度的中心位置
        var width: CGFloat   // 相对宽度的倍数
        var opacity: Double
        var tint: Color
    }

    /// 各场景的静态云团布局：晴天一团都没有（干净），多云大团白云压上半屏，
    /// 阴/雨/雷云带层叠压顶，雪/雾/夜只留 faint 云影。
    private func softClouds(size: CGSize) -> some View {
        let white = Color.white
        let blobs: [CloudBlob]
        switch scene {
        case .clearDay:
            blobs = []
        case .cloudy:
            blobs = [
                CloudBlob(id: 0, x: 0.18, y: 0.06, width: 1.15, opacity: 0.50, tint: white),
                CloudBlob(id: 1, x: 0.82, y: 0.13, width: 1.05, opacity: 0.44, tint: white),
                CloudBlob(id: 2, x: 0.45, y: 0.24, width: 1.25, opacity: 0.34, tint: white),
                CloudBlob(id: 3, x: 0.95, y: 0.34, width: 0.95, opacity: 0.26, tint: white),
                CloudBlob(id: 4, x: 0.05, y: 0.42, width: 0.90, opacity: 0.20, tint: white)
            ]
        case .overcast:
            let grey = isDay ? Color(red: 0.82, green: 0.86, blue: 0.90)
                             : Color(red: 0.35, green: 0.42, blue: 0.55)
            blobs = [
                CloudBlob(id: 0, x: 0.25, y: 0.05, width: 1.30, opacity: 0.55, tint: grey),
                CloudBlob(id: 1, x: 0.85, y: 0.16, width: 1.20, opacity: 0.48, tint: grey),
                CloudBlob(id: 2, x: 0.40, y: 0.28, width: 1.35, opacity: 0.40, tint: grey),
                CloudBlob(id: 3, x: 0.90, y: 0.42, width: 1.05, opacity: 0.30, tint: grey),
                CloudBlob(id: 4, x: 0.10, y: 0.55, width: 1.00, opacity: 0.22, tint: grey)
            ]
        case .rain, .thunder:
            let dark = scene == .thunder
                ? Color(red: 0.30, green: 0.36, blue: 0.46)
                : Color(red: 0.42, green: 0.50, blue: 0.60)
            blobs = [
                CloudBlob(id: 0, x: 0.30, y: 0.04, width: 1.35, opacity: 0.60, tint: dark),
                CloudBlob(id: 1, x: 0.88, y: 0.14, width: 1.20, opacity: 0.52, tint: dark),
                CloudBlob(id: 2, x: 0.45, y: 0.26, width: 1.30, opacity: 0.42, tint: dark),
                CloudBlob(id: 3, x: 0.95, y: 0.40, width: 1.00, opacity: 0.30, tint: dark)
            ]
        case .snow:
            blobs = [
                CloudBlob(id: 0, x: 0.25, y: 0.07, width: 1.20, opacity: 0.36, tint: white),
                CloudBlob(id: 1, x: 0.85, y: 0.18, width: 1.10, opacity: 0.30, tint: white),
                CloudBlob(id: 2, x: 0.45, y: 0.32, width: 1.20, opacity: 0.22, tint: white)
            ]
        case .fog:
            let fogTint = Color(red: 0.88, green: 0.88, blue: 0.84)
            blobs = [
                CloudBlob(id: 0, x: 0.30, y: 0.10, width: 1.30, opacity: 0.30, tint: fogTint),
                CloudBlob(id: 1, x: 0.85, y: 0.30, width: 1.20, opacity: 0.26, tint: fogTint),
                CloudBlob(id: 2, x: 0.40, y: 0.55, width: 1.35, opacity: 0.24, tint: fogTint)
            ]
        case .dawn, .dusk:
            let warmTint = Color(red: 1.0, green: 0.78, blue: 0.66)
            blobs = [
                CloudBlob(id: 0, x: 0.25, y: 0.12, width: 1.20, opacity: 0.30, tint: warmTint),
                CloudBlob(id: 1, x: 0.85, y: 0.24, width: 1.10, opacity: 0.26, tint: warmTint),
                CloudBlob(id: 2, x: 0.45, y: 0.40, width: 1.25, opacity: 0.20, tint: warmTint)
            ]
        case .haze:
            let hazeTint = Color(red: 0.90, green: 0.84, blue: 0.70)
            blobs = [
                CloudBlob(id: 0, x: 0.30, y: 0.10, width: 1.30, opacity: 0.34, tint: hazeTint),
                CloudBlob(id: 1, x: 0.85, y: 0.32, width: 1.20, opacity: 0.30, tint: hazeTint),
                CloudBlob(id: 2, x: 0.40, y: 0.58, width: 1.35, opacity: 0.28, tint: hazeTint)
            ]
        case .night:
            let nightTint = Color(red: 0.55, green: 0.65, blue: 0.85)
            blobs = [
                CloudBlob(id: 0, x: 0.80, y: 0.10, width: 1.10, opacity: 0.16, tint: nightTint),
                CloudBlob(id: 1, x: 0.25, y: 0.26, width: 1.20, opacity: 0.13, tint: nightTint),
                CloudBlob(id: 2, x: 0.85, y: 0.44, width: 1.00, opacity: 0.10, tint: nightTint)
            ]
        }
        return ZStack {
            ForEach(blobs) { blob in
                Ellipse()
                    .fill(blob.tint.opacity(blob.opacity))
                    .frame(width: size.width * blob.width,
                           height: size.width * blob.width * 0.42)
                    .blur(radius: 42)
                    .position(x: size.width * blob.x, y: size.height * blob.y)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        // 模糊云团栅格化成静态纹理，滚动时零重绘。
        .drawingGroup()
        .allowsHitTesting(false)
    }

    /// 晴天太阳光晕：左上角（苹果天气晴天太阳位），白芯 + 暖黄大光晕呼吸。
    private func sunGlow(size: CGSize, strength: Double) -> some View {
        ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [Color(red: 1.0, green: 0.92, blue: 0.72)
                                .opacity((glowPulse ? 0.62 : 0.48) * strength),
                             Color(red: 1.0, green: 0.88, blue: 0.60)
                                .opacity(0.22 * strength),
                             Color.clear],
                    center: .center, startRadius: 0, endRadius: 230))
                .frame(width: 460, height: 460)
                .scaleEffect(glowPulse ? 1.10 : 0.96)
            Circle()
                .fill(RadialGradient(
                    colors: [Color.white.opacity((glowPulse ? 0.95 : 0.85) * strength),
                             Color(red: 1.0, green: 0.95, blue: 0.82)
                                .opacity(0.45 * strength),
                             Color.clear],
                    center: .center, startRadius: 0, endRadius: 85))
                .frame(width: 170, height: 170)
                .scaleEffect(glowPulse ? 1.08 : 0.95)
        }
        .position(x: size.width * 0.04, y: size.height * 0.10)
        .allowsHitTesting(false)
    }

    /// 镜头光斑：沿太阳到画面中心偏下的对角线，几个 faint 光圈/光点，
    /// 像苹果天气晴天背景里的 lens flare，克制不抢字。
    private func lensFlare(size: CGSize) -> some View {
        // (沿对角线位置 0=太阳 1=对角远端, 直径, 透明度)
        let orbs: [(t: CGFloat, d: CGFloat, a: Double)] = [
            (0.30, 26, 0.16), (0.48, 64, 0.10), (0.62, 40, 0.12),
            (0.78, 88, 0.07), (0.94, 52, 0.09)
        ]
        let sun = CGPoint(x: size.width * 0.04, y: size.height * 0.10)
        let far = CGPoint(x: size.width * 0.96, y: size.height * 0.58)
        return ZStack {
            ForEach(Array(orbs.enumerated()), id: \.offset) { _, orb in
                Circle()
                    .fill(RadialGradient(
                        colors: [Color.white.opacity(orb.a),
                                 Color(red: 0.75, green: 0.85, blue: 1.0)
                                    .opacity(orb.a * 0.5),
                                 Color.clear],
                        center: .center, startRadius: 0, endRadius: orb.d / 2))
                    .frame(width: orb.d, height: orb.d)
                    .position(x: sun.x + (far.x - sun.x) * orb.t,
                              y: sun.y + (far.y - sun.y) * orb.t)
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }

    /// 晨昏地平线光晕：低位暖橙大光团贴近画面下部，呼吸缓慢。
    private func horizonGlow(size: CGSize) -> some View {
        ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [Color(red: 1.0, green: 0.62, blue: 0.32)
                                .opacity(glowPulse ? 0.55 : 0.42),
                             Color(red: 1.0, green: 0.55, blue: 0.38).opacity(0.20),
                             Color.clear],
                    center: .center, startRadius: 0, endRadius: 260))
                .frame(width: 520, height: 520)
                .scaleEffect(glowPulse ? 1.08 : 0.96)
            Circle()
                .fill(RadialGradient(
                    colors: [Color(red: 1.0, green: 0.85, blue: 0.60)
                                .opacity(glowPulse ? 0.80 : 0.66),
                             Color.clear],
                    center: .center, startRadius: 0, endRadius: 80))
                .frame(width: 160, height: 160)
        }
        .position(x: size.width * 0.50, y: size.height * 0.52)
        .allowsHitTesting(false)
    }

    /// 夜晚月光晕：左上清冷微光，呼吸比太阳更慢更淡。
    private func moonGlow(size: CGSize) -> some View {
        ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [Color(red: 0.85, green: 0.90, blue: 1.0)
                                .opacity(glowPulse ? 0.36 : 0.24),
                             Color(red: 0.75, green: 0.84, blue: 1.0).opacity(0.10),
                             Color.clear],
                    center: .center, startRadius: 0, endRadius: 160))
                .frame(width: 320, height: 320)
                .scaleEffect(glowPulse ? 1.10 : 0.96)
            Circle()
                .fill(RadialGradient(
                    colors: [Color.white.opacity(0.75), Color.clear],
                    center: .center, startRadius: 0, endRadius: 34))
                .frame(width: 68, height: 68)
        }
        .position(x: size.width * 0.16, y: size.height * 0.09)
        .allowsHitTesting(false)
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

    /// 晨昏地平线光晕：低位暖橙大光团贴近画面下部，呼吸缓慢。
    private func horizonGlow(size: CGSize) -> some View {
        ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [Color(red: 1.0, green: 0.62, blue: 0.32)
                                .opacity(glowPulse ? 0.55 : 0.42),
                             Color(red: 1.0, green: 0.55, blue: 0.38).opacity(0.20),
                             Color.clear],
                    center: .center, startRadius: 0, endRadius: 260))
                .frame(width: 520, height: 520)
                .scaleEffect(glowPulse ? 1.08 : 0.96)
            Circle()
                .fill(RadialGradient(
                    colors: [Color(red: 1.0, green: 0.85, blue: 0.60)
                                .opacity(glowPulse ? 0.80 : 0.66),
                             Color.clear],
                    center: .center, startRadius: 0, endRadius: 80))
                .frame(width: 160, height: 160)
        }
        .position(x: size.width * 0.50, y: size.height * 0.52)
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
            case .clearDay, .cloudy, .overcast, .night, .dawn, .dusk:
                // 渐变+光晕+云团承担画面，动态层保持克制、干净。
                break
            case .fog, .haze:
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
        case clearDay, cloudy, overcast, fog, haze, rain(intensity: Double), thunder, snow, night, dawn, dusk

        init(weatherCode: Int?, isDay: Bool,
             sunPhase: SunPhase = .day, isHaze: Bool = false) {
            // 晨昏优先于晴/多云（降水/雾/阴不切晨昏，画面以天气为准）。
            if isDay, sunPhase != .day,
               weatherCode == 0 || weatherCode == 1 || weatherCode == 2 {
                self = sunPhase == .dawn ? .dawn : .dusk
                return
            }
            // 雾霾与雾分开：AQI 重度污染且非降水时切灰黄雾霾场景。
            if isHaze, !WeatherSceneResolver.isPrecipitation(weatherCode) {
                self = .haze
                return
            }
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
            case .fog, .haze, .rain, .thunder, .snow: return true
            case .clearDay, .cloudy, .overcast, .night, .dawn, .dusk: return false
            }
        }

        /// 降水场景：雪/雨飘到卡片上方的前景层（雾不算，留在背景）。
        var isPrecipitation: Bool {
            switch self {
            case .rain, .thunder, .snow: return true
            case .clearDay, .cloudy, .overcast, .fog, .haze, .night, .dawn, .dusk: return false
            }
        }

        /// 雨丝需要 30fps 才顺，雪/雾 20fps 足够。
        var frameInterval: Double {
            switch self {
            case .rain, .thunder: return 1.0 / 30.0
            default: return 1.0 / 20.0
            }
        }

        /// 苹果式场景渐变（上深下浅三段）：晴蓝、多云灰蓝、阴灰、雨深灰蓝、
        /// 雪冷蓝灰、雾灰、夜深蓝；夜间降水/雾/阴整体压暗。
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
                    return stops((0.20, 0.18, 0.14), (0.30, 0.27, 0.20), (0.40, 0.36, 0.27))
                case .rain:
                    return stops((0.09, 0.14, 0.23), (0.16, 0.23, 0.34), (0.26, 0.35, 0.47))
                case .thunder:
                    return stops((0.06, 0.09, 0.17), (0.12, 0.17, 0.27), (0.20, 0.27, 0.39))
                default:
                    return stops((0.03, 0.07, 0.19), (0.07, 0.14, 0.33), (0.13, 0.23, 0.44))
                }
            }
            switch self {
            case .clearDay:
                // 苹果晴天：顶部深蓝、中部明蓝、底部浅蓝，干净通透。
                return stops((0.13, 0.38, 0.72), (0.27, 0.55, 0.85), (0.50, 0.72, 0.92))
            case .cloudy:
                return stops((0.20, 0.42, 0.66), (0.40, 0.60, 0.79), (0.62, 0.75, 0.86))
            case .overcast:
                return stops((0.33, 0.42, 0.52), (0.50, 0.59, 0.68), (0.66, 0.73, 0.80))
            case .fog:
                return stops((0.44, 0.46, 0.44), (0.58, 0.60, 0.56), (0.71, 0.72, 0.68))
            case .rain:
                return stops((0.18, 0.27, 0.39), (0.32, 0.42, 0.55), (0.46, 0.57, 0.69))
            case .thunder:
                return stops((0.12, 0.17, 0.28), (0.22, 0.30, 0.43), (0.34, 0.44, 0.57))
            case .snow:
                return stops((0.38, 0.50, 0.64), (0.55, 0.66, 0.78), (0.70, 0.79, 0.87))
            case .haze:
                // 雾霾：灰黄暖调，与雾的冷灰一眼分清。
                return stops((0.48, 0.44, 0.34), (0.62, 0.57, 0.44), (0.74, 0.69, 0.56))
            case .dawn:
                // 日出：顶部靛蓝、中部粉紫、底部暖橙。
                return stops((0.16, 0.24, 0.48), (0.52, 0.42, 0.58), (0.96, 0.60, 0.36))
            case .dusk:
                // 日落：顶部深蓝、中部紫红、底部橙红，比日出更深。
                return stops((0.10, 0.16, 0.38), (0.42, 0.30, 0.50), (0.92, 0.48, 0.28))
            case .night:
                return stops((0.03, 0.07, 0.19), (0.07, 0.14, 0.33), (0.13, 0.23, 0.44))
            }
        }

        /// 云雾飘移层样式：颜色/透明度/单程时长（秒，越小飘得越快）。
        /// 近层时长约远层的 0.65 倍，形成视差；雨/雷飘得更快，夜最慢。
        var cloudStyle: CloudStyle {
            switch self {
            case .clearDay:
                return CloudStyle(farColor: .white, nearColor: .white,
                                  farOpacity: 0.04, nearOpacity: 0.05,
                                  farDuration: 80, nearDuration: 52)
            case .cloudy:
                return CloudStyle(farColor: .white,
                                  nearColor: Color(red: 0.94, green: 0.96, blue: 0.98),
                                  farOpacity: 0.26, nearOpacity: 0.34,
                                  farDuration: 66, nearDuration: 42)
            case .overcast:
                return CloudStyle(farColor: Color(red: 0.90, green: 0.93, blue: 0.96),
                                  nearColor: Color(red: 0.76, green: 0.82, blue: 0.88),
                                  farOpacity: 0.30, nearOpacity: 0.36,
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
            case .haze:
                return CloudStyle(farColor: Color(red: 0.92, green: 0.87, blue: 0.72),
                                  nearColor: Color(red: 0.90, green: 0.84, blue: 0.68),
                                  farOpacity: 0.22, nearOpacity: 0.28,
                                  farDuration: 80, nearDuration: 55)
            case .dawn, .dusk:
                return CloudStyle(farColor: Color(red: 1.0, green: 0.82, blue: 0.70),
                                  nearColor: Color(red: 1.0, green: 0.74, blue: 0.60),
                                  farOpacity: 0.16, nearOpacity: 0.20,
                                  farDuration: 84, nearDuration: 56)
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
