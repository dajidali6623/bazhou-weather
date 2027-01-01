import SwiftUI

/// 极简模式背景（晚霞天气式）：静态淡色渐变随天气微变，干净无云团/光斑。
/// - 晴：淡蓝 → 右上暖黄奶油；多云：淡蓝 → 淡青绿奶油；阴：淡蓝灰
/// - 雨/雷：灰蓝；雪：淡蓝白；雾：淡灰；雾霾：中灰（浅色黑字仍可读，
///   只在数据源真报霾时，见 isHaze）；晨昏：淡桃粉奶油
/// - 夜晚/系统深色：深海军蓝，晴夜带星星与小月亮
/// 降水粒子保留但克制（雨丝/雪花飘在卡片上方的前景层），滚动时暂停；
/// 无实时模糊、无大面积动画层，静态渐变保流畅。
struct AnimatedWeatherBackground: View {
    /// 绘制模式：启动页用 full；首页背景 backgroundOnly，
    /// 再叠 precipitationOnly 让雪/雨飘在卡片上方。
    enum Mode {
        case full
        case backgroundOnly
        case precipitationOnly
    }

    var weatherCode: Int?
    var isDay: Bool
    /// 日出/日落时段（当地实际日出日落 ±45 分钟）：晴/多云时背景微暖。
    var sunPhase: SunPhase = .day
    /// 雾霾（数据源真报霾、代码 49）。AQI 高本身不触发。
    var isHaze: Bool = false

    enum SunPhase { case day, dawn, dusk }
    /// 首页滚动中：暂停粒子 TimelineView，把帧预算让给滚动。
    var paused: Bool = false
    var mode: Mode = .full

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var scene: Scene {
        Scene(weatherCode: weatherCode, isDay: isDay, sunPhase: sunPhase, isHaze: isHaze)
    }

    private var needsParticleCanvas: Bool {
        switch mode {
        case .full: return scene.needsParticles
        case .backgroundOnly: return scene == .fog || scene == .haze || scene == .dust
        case .precipitationOnly: return scene.isPrecipitation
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
            if needsParticleCanvas {
                particleCanvas
                    .opacity(scene == .snow ? 0.8 : 0.7)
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
                if !isDay && (scene == .night || scene == .cloudy)
                    && !reduceMotion {
                    StarTwinkleLayer(size: geometry.size)
                }
                if needsParticleCanvas {
                    particleCanvas
                }
            }
            .id("\(scene)-\(isDay)")
            .transition(.opacity)
        }
        .animation(.easeInOut(duration: 0.7), value: scene)
        .animation(.easeInOut(duration: 0.7), value: isDay)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// 静态渐变层：对角三段渐变 + 右上极淡暖色晕（晴/多云/晨昏），
    /// 夜晴右上小月亮。全部静态填充，零逐帧成本。
    private func skyLayer(size: CGSize) -> some View {
        ZStack {
            LinearGradient(stops: scene.gradientStops(isDay: isDay),
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            if isDay, let warm = scene.warmGlow {
                RadialGradient(colors: [warm.opacity(0.55), warm.opacity(0)],
                               center: UnitPoint(x: 0.92, y: 0.02),
                               startRadius: 0, endRadius: size.width * 0.95)
            }
            if !isDay, scene == .night {
                // 小月亮：右上，淡蓝白圆 + 深色遮罩成弯月，克制不抢字。
                ZStack {
                    Circle()
                        .fill(Color(red: 0.92, green: 0.95, blue: 1.0).opacity(0.9))
                        .frame(width: 30, height: 30)
                    Circle()
                        .fill(Color(red: 0.05, green: 0.10, blue: 0.22))
                        .frame(width: 26, height: 26)
                        .offset(x: -9, y: -3)
                }
                .position(x: size.width * 0.80, y: size.height * 0.16)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    private func canvas(time: TimeInterval) -> some View {
        Canvas { context, size in
            switch scene {
            case .clearDay, .cloudy, .overcast, .night, .dawn, .dusk, .wind:
                break
            case .fog, .haze, .dust:
                if mode != .precipitationOnly {
                    drawFog(context: &context, size: size, time: time)
                }
            case .rain(let intensity):
                if mode != .backgroundOnly {
                    drawRain(context: &context, size: size, time: time,
                             intensity: intensity)
                }
            case .thunder:
                if mode != .backgroundOnly {
                    drawRain(context: &context, size: size, time: time,
                             intensity: 1.0)
                }
            case .snow:
                if mode != .backgroundOnly {
                    drawSnow(context: &context, size: size, time: time)
                }
            }
        }
    }

    // MARK: 场景判定（与旧版一致：背景只跟当前实际状况）

    enum Scene: Equatable {
        case clearDay, cloudy, overcast, fog, haze, dust, wind, rain(intensity: Double), thunder, snow, night, dawn, dusk

        init(weatherCode: Int?, isDay: Bool,
             sunPhase: SunPhase = .day, isHaze: Bool = false) {
            if isDay, sunPhase != .day,
               weatherCode == 0 || weatherCode == 1 || weatherCode == 2 {
                self = sunPhase == .dawn ? .dawn : .dusk
                return
            }
            // 雾霾只认数据源真报霾（代码 49 / isHaze），AQI 高不切。
            if isHaze, !WeatherSceneResolver.isPrecipitation(weatherCode) {
                self = .haze
                return
            }
            switch weatherCode {
            case 95, 96, 99:
                self = .thunder
            case 71, 73, 75, 77, 85, 86:
                self = .snow
            case 51, 53, 55, 56, 57:
                self = .rain(intensity: 0.45)
            case 61, 80:
                self = .rain(intensity: 0.65)
            case 63, 66, 67, 81:
                self = .rain(intensity: 0.9)
            case 65, 82:
                self = .rain(intensity: 1.25)
            case 45, 48:
                self = .fog
            case 49:
                self = .haze
            case 50, 101, 102, 104, 105:
                self = .dust
            case 103:
                self = isDay ? .wind : .night
            case 3:
                self = .overcast
            case 0, 1:
                self = isDay ? .clearDay : .night
            case 2:
                self = isDay ? .cloudy : .night
            default:
                self = isDay ? .cloudy : .night
            }
        }

        var needsParticles: Bool {
            switch self {
            case .fog, .haze, .dust, .rain, .thunder, .snow: return true
            case .clearDay, .cloudy, .overcast, .night, .dawn, .dusk, .wind: return false
            }
        }

        var isPrecipitation: Bool {
            switch self {
            case .rain, .thunder, .snow: return true
            case .clearDay, .cloudy, .overcast, .fog, .haze, .dust, .wind, .night, .dawn, .dusk: return false
            }
        }

        var frameInterval: Double {
            switch self {
            case .rain, .thunder: return 1.0 / 30.0
            default: return 1.0 / 20.0
            }
        }

        /// 右上暖色晕（仅浅色晴/多云/晨昏），其余场景无。
        var warmGlow: Color? {
            switch self {
            case .clearDay: return Color(red: 1.0, green: 0.90, blue: 0.66)
            case .cloudy, .wind: return Color(red: 0.88, green: 0.96, blue: 0.84)
            case .dawn: return Color(red: 1.0, green: 0.82, blue: 0.68)
            case .dusk: return Color(red: 1.0, green: 0.76, blue: 0.62)
            default: return nil
            }
        }

        /// 极简渐变：浅色全部淡色（黑字可读），深色深海军蓝系（白字可读）。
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
                    return stops((0.08, 0.14, 0.26), (0.11, 0.19, 0.33), (0.07, 0.12, 0.23))
                case .fog, .haze, .dust:
                    return stops((0.13, 0.16, 0.22), (0.16, 0.19, 0.26), (0.10, 0.13, 0.20))
                case .rain, .thunder:
                    return stops((0.05, 0.09, 0.18), (0.08, 0.13, 0.24), (0.05, 0.08, 0.16))
                case .overcast:
                    return stops((0.07, 0.12, 0.22), (0.10, 0.16, 0.28), (0.06, 0.10, 0.19))
                default:
                    return stops((0.04, 0.09, 0.20), (0.07, 0.14, 0.30), (0.04, 0.08, 0.18))
                }
            }
            switch self {
            case .clearDay:
                // 淡蓝（左上）→ 淡青奶油 → 近白（右下暖黄由 warmGlow 叠加）
                return stops((0.78, 0.88, 0.95), (0.87, 0.93, 0.94), (0.95, 0.96, 0.93))
            case .cloudy, .wind:
                // 淡蓝 → 淡青绿奶油
                return stops((0.79, 0.89, 0.94), (0.85, 0.93, 0.90), (0.93, 0.96, 0.93))
            case .overcast:
                return stops((0.78, 0.84, 0.90), (0.86, 0.90, 0.93), (0.93, 0.95, 0.96))
            case .fog:
                return stops((0.80, 0.83, 0.84), (0.87, 0.89, 0.89), (0.93, 0.94, 0.94))
            case .rain:
                return stops((0.70, 0.79, 0.88), (0.80, 0.86, 0.91), (0.90, 0.93, 0.95))
            case .thunder:
                return stops((0.64, 0.72, 0.83), (0.76, 0.82, 0.89), (0.88, 0.91, 0.94))
            case .snow:
                return stops((0.80, 0.87, 0.94), (0.89, 0.93, 0.97), (0.96, 0.97, 0.98))
            case .haze:
                // 中灰但偏浅：黑字/灰标签仍可读，白卡更立体。
                return stops((0.72, 0.73, 0.73), (0.79, 0.80, 0.80), (0.88, 0.88, 0.87))
            case .dust:
                return stops((0.84, 0.79, 0.70), (0.89, 0.85, 0.78), (0.94, 0.92, 0.88))
            case .dawn:
                return stops((0.82, 0.86, 0.94), (0.94, 0.90, 0.88), (0.98, 0.93, 0.87))
            case .dusk:
                return stops((0.78, 0.82, 0.92), (0.92, 0.86, 0.86), (0.97, 0.90, 0.84))
            case .night:
                return stops((0.04, 0.09, 0.20), (0.07, 0.14, 0.30), (0.04, 0.08, 0.18))
            }
        }
    }

    // MARK: 粒子（克制版）

    /// 雾/雾霾：极淡雾带慢漂，只在背景层，不糊文字。
    private func drawFog(context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let fogColor = isDay ? Color.white : Color(red: 0.75, green: 0.80, blue: 0.88)
        for layer in 0..<4 {
            let depth = Double(layer) / 3.0
            let y = size.height * (0.20 + depth * 0.65)
            let dir: Double = layer % 2 == 0 ? 1 : -1
            for blob in 0..<3 {
                let seed = Particles.unit(layer * 10 + blob, salt: 81)
                let w = size.width * (0.80 + seed * 0.60)
                let h = size.height * (0.12 + depth * 0.08)
                let travel = size.width + w
                let x = wrap(seed * travel + dir * time * (8 + depth * 10),
                             modulus: travel) - w / 2
                let center = CGPoint(x: x, y: y + sin(time * 0.18 + seed * 6.28) * 5)
                let alpha = (isDay ? 0.20 : 0.10) + depth * 0.12
                var blobContext = context
                blobContext.translateBy(x: center.x, y: center.y)
                blobContext.scaleBy(x: 1, y: h / w)
                blobContext.fill(
                    Path(ellipseIn: CGRect(x: -w / 2, y: -w / 2, width: w, height: w)),
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: fogColor.opacity(alpha), location: 0),
                            .init(color: fogColor.opacity(alpha * 0.4), location: 0.55),
                            .init(color: fogColor.opacity(0), location: 1)
                        ]),
                        center: .zero, startRadius: 0, endRadius: w / 2))
            }
        }
    }

    /// 雨丝：两层斜雨，浅底用蓝灰、深底用浅蓝，数量克制。
    private func drawRain(context: inout GraphicsContext, size: CGSize,
                          time: TimeInterval, intensity: Double) {
        let rainColor = isDay ? Color(red: 0.35, green: 0.52, blue: 0.72)
                              : Color(red: 0.75, green: 0.86, blue: 0.98)
        let layers: [(count: Int, width: CGFloat, alpha: Double,
                      speed: Double, len: ClosedRange<Double>, salt: Int)] = [
            (Int(55 * intensity), 0.7, 0.20, 460, 9...16, 21),
            (Int(34 * intensity), 1.3, 0.38, 740, 16...28, 91)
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
                let x = wrap(seedX * (size.width + 160) - y * 0.22,
                             modulus: size.width + 160) - 80
                path.move(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x - length * 0.22, y: y + length))
            }
            context.stroke(path, with: .color(rainColor.opacity(layer.alpha)),
                           lineWidth: layer.width)
        }
    }

    /// 雪花：小圆点 + 少量六角雪花，浅底蓝灰描边看得清。
    private func drawSnow(context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let dotColor = isDay ? Color(red: 0.45, green: 0.62, blue: 0.82)
                             : Color(red: 0.80, green: 0.88, blue: 0.98)
        for index in 0..<26 {
            let seedX = Particles.unit(index, salt: 31)
            let seedY = Particles.unit(index, salt: 32)
            let speed = 20 + Particles.unit(index, salt: 33) * 26
            let radius = 1.0 + Particles.unit(index, salt: 34) * 1.4
            let travel = size.height + 40
            let y = wrap(seedY * travel + time * speed, modulus: travel) - 20
            let sway = sin(time * (0.6 + seedX * 0.7) + seedY * 6.28) * 10
            let x = seedX * size.width + sway
            let rect = CGRect(x: x - radius, y: y - radius,
                              width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: rect),
                         with: .color(dotColor.opacity(0.5)))
        }
        drawSnowflakeLayer(context: &context, size: size, time: time,
                           count: 14, radiusRange: 3...6, speedRange: 34...58,
                           swayAmplitude: 12, lineWidth: 0.8, alpha: 0.5, salt: 41)
        drawSnowflakeLayer(context: &context, size: size, time: time,
                           count: 4, radiusRange: 9...11, speedRange: 52...76,
                           swayAmplitude: 18, lineWidth: 1.1, alpha: 0.38, salt: 61)
    }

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
            let sway = sin(time * (0.5 + seedX * 0.6) + seedY * 6.28)
                * swayAmplitude * (0.6 + seedR * 0.7)
            let driftTravel = size.width + 80
            let x = wrap(seedX * driftTravel + time * 7, modulus: driftTravel) - 40 + sway
            let rotation = seedSpin * 6.28 + time * (seedSpin - 0.5) * 1.1
            appendSnowflake(to: &path, center: CGPoint(x: x, y: y),
                            radius: radius, rotation: rotation)
        }
        let stroke = isDay ? Color(red: 0.42, green: 0.60, blue: 0.82)
                           : Color(red: 0.80, green: 0.88, blue: 0.98)
        context.stroke(path, with: .color(stroke.opacity(alpha)),
                       style: StrokeStyle(lineWidth: lineWidth * 1.4, lineCap: .round))
    }

    private func appendSnowflake(to path: inout Path, center: CGPoint,
                                 radius: Double, rotation: Double) {
        for arm in 0..<6 {
            let angle = rotation + Double(arm) * Double.pi / 3
            let dir = CGPoint(x: cos(angle), y: sin(angle))
            let tip = CGPoint(x: center.x + dir.x * radius,
                              y: center.y + dir.y * radius)
            path.move(to: center)
            path.addLine(to: tip)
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

    private func wrap(_ value: Double, modulus: Double) -> Double {
        guard modulus > 0 else { return 0 }
        let result = value.truncatingRemainder(dividingBy: modulus)
        return result >= 0 ? result : result + modulus
    }
}

/// 夜晚星星闪烁：三组静态星点，透明度不同周期呼吸。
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

/// 确定性伪随机：同一粒子每帧位置一致。
enum Particles {
    static func unit(_ index: Int, salt: Int) -> Double {
        let value = sin(Double(index * 127 + salt * 311) * 12.9898) * 43758.5453
        return value - floor(value)
    }
}
