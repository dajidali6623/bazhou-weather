import SwiftUI

/// 动态天气背景：渐变底 + Canvas 粒子动画，随天气代码与昼夜自动切换。
/// - 晴天：阳光光晕缓慢呼吸 + 云朵飘移
/// - 多云：蓝天底 + 分散云朵；阴天：整片灰白云层缓慢流动、无阳光
/// - 雾/雾霾：多层雾带横向漂移，灰黄朦胧、远景被雾吞没
/// - 雨：远近两层斜雨丝，按天气代码分小雨/中雨/大雨强度；雷雨再加闪电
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
            case .overcast:
                drawOvercast(context: &context, size: size, time: time)
            case .fog:
                drawFog(context: &context, size: size, time: time)
            case .rain(let intensity):
                // 厚重灰蓝云层压顶
                drawClouds(context: &context, size: size, time: time,
                           count: 6, opacity: 0.62, speed: 11,
                           body: Color(red: 0.62, green: 0.68, blue: 0.78),
                           shadow: Color(red: 0.28, green: 0.36, blue: 0.50))
                drawRain(context: &context, size: size, time: time,
                         intensity: intensity)
            case .thunder:
                drawClouds(context: &context, size: size, time: time,
                           count: 6, opacity: 0.66, speed: 13,
                           body: Color(red: 0.55, green: 0.62, blue: 0.74),
                           shadow: Color(red: 0.22, green: 0.30, blue: 0.44))
                drawRain(context: &context, size: size, time: time,
                         intensity: 1.15)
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

        var gradientColors: [Color] {
            switch self {
            case .clearDay:
                return [Color(red: 0.18, green: 0.45, blue: 0.85),
                        Color(red: 0.45, green: 0.75, blue: 0.95)]
            case .cloudy:
                return [Color(red: 0.35, green: 0.48, blue: 0.65),
                        Color(red: 0.62, green: 0.72, blue: 0.82)]
            case .overcast:
                // 灰白均匀、无蓝天
                return [Color(red: 0.52, green: 0.57, blue: 0.64),
                        Color(red: 0.72, green: 0.76, blue: 0.81)]
            case .fog:
                // 灰黄朦胧
                return [Color(red: 0.62, green: 0.62, blue: 0.58),
                        Color(red: 0.80, green: 0.79, blue: 0.73)]
            case .rain, .thunder:
                return [Color(red: 0.16, green: 0.25, blue: 0.42),
                        Color(red: 0.33, green: 0.44, blue: 0.62)]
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

    /// 阴天：整片灰白云层铺满上部、缓慢流动，光线均匀、无阳光光晕。
    private func drawOvercast(context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        // 大面积柔和云幕：多层宽椭圆径向渐变，横向慢移、互相叠压
        for index in 0..<7 {
            let seed = Particles.unit(index, salt: 71)
            let w = size.width * (1.1 + seed * 0.7)
            let h = size.height * (0.34 + Particles.unit(index, salt: 72) * 0.22)
            let travel = size.width + w
            let dir: Double = index % 2 == 0 ? 1 : -1
            let x = wrap(seed * travel + dir * time * (4 + seed * 4), modulus: travel) - w / 2
            let y = size.height * (0.02 + Double(index) * 0.085)
            let center = CGPoint(x: x, y: y)
            let tone = 0.78 + Particles.unit(index, salt: 73) * 0.16
            let color = Color(red: tone * 0.96, green: tone * 0.99, blue: tone * 1.04)
            context.fill(
                Path(ellipseIn: CGRect(x: center.x - w / 2, y: center.y - h / 2,
                                       width: w, height: h)),
                with: .radialGradient(
                    Gradient(colors: [color.opacity(0.50), color.opacity(0.28), color.opacity(0)]),
                    center: center, startRadius: 0, endRadius: w / 2))
        }
        // 云团细节（灰白、低对比），比多云更密更慢
        drawClouds(context: &context, size: size, time: time,
                   count: 8, opacity: 0.5, speed: 4.5,
                   body: Color(red: 0.88, green: 0.90, blue: 0.93),
                   shadow: Color(red: 0.55, green: 0.60, blue: 0.68))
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
            let speed = 6 + depth * 10
            for blob in 0..<4 {
                let seed = Particles.unit(layer * 10 + blob, salt: 81)
                let w = size.width * (0.75 + seed * 0.65)
                let h = size.height * (0.13 + depth * 0.10)
                let travel = size.width + w
                let x = wrap(seed * travel + dir * time * speed * (0.7 + seed * 0.6),
                             modulus: travel) - w / 2
                let center = CGPoint(x: x, y: y + sin(time * 0.18 + seed * 6.28) * 6)
                let alpha = 0.16 + depth * 0.26
                context.fill(
                    Path(ellipseIn: CGRect(x: center.x - w / 2, y: center.y - h / 2,
                                           width: w, height: h)),
                    with: .radialGradient(
                        Gradient(colors: [fogColor.opacity(alpha),
                                          fogColor.opacity(alpha * 0.55),
                                          fogColor.opacity(0)]),
                        center: center, startRadius: 0, endRadius: w / 2))
            }
        }
        // 整体雾幕：下半部更浓，能见度低的朦胧感
        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .linearGradient(
                Gradient(colors: [fogColor.opacity(0.10), fogColor.opacity(0.38)]),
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
                           with: .color(Color(red: 0.85, green: 0.92, blue: 1.0)
                               .opacity(layer.alpha)),
                           lineWidth: layer.width)
        }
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
