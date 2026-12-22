import SwiftUI

/// 动态天气背景：渐变底 + Canvas 粒子动画，随天气代码与昼夜自动切换。
/// - 晴天：阳光光晕缓慢呼吸 + 云朵飘移
/// - 多云/阴/雾：云层缓慢移动
/// - 雨：雨丝下落；雷雨：雨丝 + 偶尔闪电微光
/// - 雪：雪花飘落摇摆
/// - 夜晚（晴/少云）：星星闪烁 + 月亮
///
/// 性能：单个 Canvas、30fps、粒子数量封顶（雨 90 / 雪 70 / 星 90）。
/// 系统开启「减弱动态效果」时降级为静态画面（固定时刻的一帧，不跑动画）。
struct AnimatedWeatherBackground: View {
    var weatherCode: Int?
    var isDay: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var scene: Scene {
        Scene(weatherCode: weatherCode, isDay: isDay)
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: scene.gradientColors,
                           startPoint: .top, endPoint: .bottom)
            if reduceMotion {
                // 静态一帧：保留太阳/月亮/云等形状，但不动。
                canvas(time: 12)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    canvas(time: timeline.date.timeIntervalSinceReferenceDate)
                }
            }
            // 夜晚的雨/雪/阴场景压暗；系统深色模式下白天场景也略压暗，避免刺眼。
            if !isDay && scene != .night {
                Color.black.opacity(0.16)
            } else if colorScheme == .dark && isDay {
                Color.black.opacity(0.06)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func canvas(time: TimeInterval) -> some View {
        Canvas { context, size in
            switch scene {
            case .clearDay:
                drawSun(context: &context, size: size, time: time)
                drawClouds(context: &context, size: size, time: time,
                           count: 3, opacity: 0.5, speed: 5)
            case .cloudy:
                drawClouds(context: &context, size: size, time: time,
                           count: 6, opacity: isDay ? 0.55 : 0.3, speed: 7)
                if !isDay {
                    drawMoon(context: &context, size: size)
                }
            case .rain:
                drawClouds(context: &context, size: size, time: time,
                           count: 4, opacity: 0.38, speed: 10)
                drawRain(context: &context, size: size, time: time)
            case .thunder:
                drawClouds(context: &context, size: size, time: time,
                           count: 5, opacity: 0.42, speed: 12)
                drawRain(context: &context, size: size, time: time)
                drawLightning(context: &context, size: size, time: time)
            case .snow:
                drawClouds(context: &context, size: size, time: time,
                           count: 3, opacity: 0.4, speed: 6)
                drawSnow(context: &context, size: size, time: time)
            case .night:
                drawStars(context: &context, size: size, time: time)
                drawMoon(context: &context, size: size)
                drawClouds(context: &context, size: size, time: time,
                           count: 2, opacity: 0.2, speed: 4)
            }
        }
    }

    // MARK: 场景判定

    enum Scene {
        case clearDay, cloudy, rain, thunder, snow, night

        init(weatherCode: Int?, isDay: Bool) {
            switch weatherCode {
            case 95, 96, 99:
                self = .thunder
            case 71, 73, 75, 77, 85, 86:
                self = .snow
            case 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82:
                self = .rain
            case 0, 1:
                self = isDay ? .clearDay : .night
            case 2:
                self = isDay ? .cloudy : .night
            default: // 3 阴、45/48 雾、未知
                self = .cloudy
            }
            // 夜晚的雨/雪/雷/阴保留各自效果，靠渐变压暗（见 gradientColors 需 isDay）。
            _ = isDay
        }

        var gradientColors: [Color] {
            switch self {
            case .clearDay:
                return [Color(red: 0.18, green: 0.45, blue: 0.85),
                        Color(red: 0.45, green: 0.75, blue: 0.95)]
            case .cloudy:
                return [Color(red: 0.35, green: 0.48, blue: 0.65),
                        Color(red: 0.62, green: 0.72, blue: 0.82)]
            case .rain, .thunder:
                return [Color(red: 0.20, green: 0.30, blue: 0.48),
                        Color(red: 0.38, green: 0.50, blue: 0.68)]
            case .snow:
                return [Color(red: 0.50, green: 0.63, blue: 0.82),
                        Color(red: 0.78, green: 0.86, blue: 0.95)]
            case .night:
                return [Color(red: 0.03, green: 0.06, blue: 0.18),
                        Color(red: 0.10, green: 0.18, blue: 0.38)]
            }
        }
    }

    // MARK: 各元素绘制

    /// 太阳：右上光晕，半径与透明度缓慢呼吸。
    private func drawSun(context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let center = CGPoint(x: size.width * 0.82, y: size.height * 0.14)
        let breath = 1 + 0.06 * sin(time * 0.5)
        let glowRadius = min(size.width, size.height) * 0.42 * breath
        let glowRect = CGRect(x: center.x - glowRadius, y: center.y - glowRadius,
                              width: glowRadius * 2, height: glowRadius * 2)
        context.fill(
            Path(ellipseIn: glowRect),
            with: .radialGradient(
                Gradient(colors: [Color.yellow.opacity(0.55), Color.yellow.opacity(0)]),
                center: center, startRadius: 0, endRadius: glowRadius
            )
        )
        let coreRadius = 34 * breath
        let coreRect = CGRect(x: center.x - coreRadius, y: center.y - coreRadius,
                              width: coreRadius * 2, height: coreRadius * 2)
        context.fill(Path(ellipseIn: coreRect),
                     with: .color(Color(red: 1.0, green: 0.85, blue: 0.35).opacity(0.95)))
    }

    /// 月亮：右上弯月（两圆 even-odd 挖空）。
    private func drawMoon(context: inout GraphicsContext, size: CGSize) {
        let center = CGPoint(x: size.width * 0.82, y: size.height * 0.13)
        let radius: CGFloat = 30
        var path = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                          width: radius * 2, height: radius * 2))
        let cutCenter = CGPoint(x: center.x + radius * 0.55, y: center.y - radius * 0.35)
        let cutRadius = radius * 0.88
        path.addPath(Path(ellipseIn: CGRect(x: cutCenter.x - cutRadius,
                                            y: cutCenter.y - cutRadius,
                                            width: cutRadius * 2, height: cutRadius * 2)))
        // 光晕
        let glowRadius = radius * 2.6
        context.fill(
            Path(ellipseIn: CGRect(x: center.x - glowRadius, y: center.y - glowRadius,
                                   width: glowRadius * 2, height: glowRadius * 2)),
            with: .radialGradient(
                Gradient(colors: [Color.white.opacity(0.28), Color.white.opacity(0)]),
                center: center, startRadius: 0, endRadius: glowRadius
            )
        )
        context.fill(path, with: .color(Color(red: 0.96, green: 0.94, blue: 0.85)),
                     style: FillStyle(eoFill: true))
    }

    /// 云层：两层视差——远层小而淡、飘得慢；近层大而稍实、飘得快一点。
    /// 每朵云由多个大小不一的云团叠加，径向渐变羽化边缘，不再是硬边椭圆。
    private func drawClouds(context: inout GraphicsContext, size: CGSize,
                            time: TimeInterval, count: Int,
                            opacity: Double, speed: Double) {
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
                      variant: index)
        }
    }

    /// 一朵云：云底灰蓝阴影 + 主体云团 + 顶部受光，三层叠加营造体积感。
    /// 每个云团用径向渐变填充，中心实、边缘透明，天然羽化。
    private func drawCloud(context: inout GraphicsContext, origin: CGPoint,
                           scale: CGFloat, opacity: Double, variant: Int) {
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
        let shadow = Color(red: 0.42, green: 0.52, blue: 0.68)
        for puff in puffs {
            fillPuff(puff, dyOffset: 12, color: shadow, alpha: opacity * 0.38)
        }
        // 2) 主体：白色云团
        for puff in puffs {
            fillPuff(puff, dyOffset: 0, color: .white, alpha: opacity)
        }
        // 3) 顶部受光：只给隆起的几个云团加一层更白的高光
        for puff in puffs.prefix(5) {
            fillPuff((puff.dx, puff.dy, puff.r * 0.62),
                     dyOffset: -10, color: .white, alpha: opacity * 0.55)
        }
    }

    /// 雨丝：斜线下落，速度/长度各异，循环。
    private func drawRain(context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let count = 90
        var path = Path()
        for index in 0..<count {
            let seedX = Particles.unit(index, salt: 21)
            let seedY = Particles.unit(index, salt: 22)
            let speed = 520 + Particles.unit(index, salt: 23) * 380 // pt/s
            let length = 12 + Particles.unit(index, salt: 24) * 14
            let travel = size.height + 60
            let y = wrap(seedY * travel + time * speed, modulus: travel) - 30
            let x = seedX * (size.width + 80) - 40 + y * 0.08 // 轻微斜飘
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x - length * 0.18, y: y + length))
        }
        context.stroke(path, with: .color(Color.white.opacity(0.45)), lineWidth: 1.1)
    }

    /// 雪花：圆点飘落 + 左右摇摆。
    private func drawSnow(context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let count = 70
        for index in 0..<count {
            let seedX = Particles.unit(index, salt: 31)
            let seedY = Particles.unit(index, salt: 32)
            let speed = 34 + Particles.unit(index, salt: 33) * 46 // pt/s
            let radius = 1.6 + Particles.unit(index, salt: 34) * 2.6
            let travel = size.height + 40
            let y = wrap(seedY * travel + time * speed, modulus: travel) - 20
            let sway = sin(time * (0.7 + seedX) + seedY * 6.28) * 14
            let x = seedX * size.width + sway
            let rect = CGRect(x: x - radius, y: y - radius,
                              width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: rect),
                         with: .color(Color.white.opacity(0.85)))
        }
    }

    /// 星星：固定位置，透明度按各自相位闪烁。
    private func drawStars(context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let count = 90
        for index in 0..<count {
            let x = Particles.unit(index, salt: 41) * size.width
            let y = Particles.unit(index, salt: 42) * size.height * 0.75
            let radius = 0.8 + Particles.unit(index, salt: 43) * 1.4
            let phase = Particles.unit(index, salt: 44) * 6.28
            let twinkle = 0.35 + 0.65 * (0.5 + 0.5 * sin(time * 1.6 + phase))
            let rect = CGRect(x: x - radius, y: y - radius,
                              width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: rect),
                         with: .color(Color.white.opacity(twinkle)))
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

/// 确定性伪随机：同一粒子每帧位置一致，不用真随机（避免抖动）。
enum Particles {
    static func unit(_ index: Int, salt: Int) -> Double {
        let value = sin(Double(index * 127 + salt * 311) * 12.9898) * 43758.5453
        return value - floor(value)
    }
}
