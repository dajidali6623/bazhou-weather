import SwiftUI

/// 10 日预报（苹果天气式）：星期、多色图标、低温、温度区间渐变条、高温；
/// 今天的区间条上带当前温度圆点。
struct DailyForecastView: View {
    var bundle: WeatherBundle
    /// 点开的日详情（下标对应 daily 数组）；nil 不弹。
    @State private var selectedDay: DaySelection?
    @Environment(\.isNightAppearance) private var isNight

    struct DaySelection: Identifiable {
        var index: Int
        var id: Int { index }
    }

    var body: some View {
        Card(title: "\(min(bundle.main.daily?.time.count ?? 10, 10)) 日预报", systemImage: "calendar", tint: .indigo) {
            if let daily = bundle.main.daily {
                let weekLow = (daily.temperatureMin ?? []).compactMap { $0 }.min() ?? 0
                let weekHigh = (daily.temperatureMax ?? []).compactMap { $0 }.max() ?? 1
                let dates = daily.time.map { APIDate.parse($0, timeZone: bundle.timeZone) }
                VStack(spacing: 0) {
                    ForEach(Array(daily.time.prefix(10).enumerated()), id: \.offset) { index, _ in
                        if let date = dates[index] {
                            Button {
                                selectedDay = DaySelection(index: index)
                            } label: {
                                dayRow(daily: daily, index: index, date: date,
                                       weekLow: weekLow, weekHigh: weekHigh)
                                    .padding(.vertical, 7)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("查看\(APIDate.weekdayLabel(date, timeZone: bundle.timeZone, isToday: index == 0))详情")
                            if index < min(daily.time.count, 10) - 1 {
                                Divider().opacity(0.45)
                            }
                        }
                    }
                }
            } else {
                Text("暂无 10 日预报").foregroundStyle(AppTheme.secondaryInk)
            }
        }
        .sheet(item: $selectedDay) { selection in
            DayDetailView(bundle: bundle, index: selection.index)
                .environment(\.colorScheme, isNight ? .dark : .light)
                .environment(\.isNightAppearance, isNight)
                .preferredColorScheme(isNight ? .dark : .light)
        }
    }

    private func dayRow(daily: DailyWeather, index: Int, date: Date,
                        weekLow: Double, weekHigh: Double) -> some View {
        let low = daily.temperatureMin?[safe: index] ?? nil
        let high = daily.temperatureMax?[safe: index] ?? nil
        let code = daily.weatherCode?[safe: index] ?? nil
        let precip = daily.precipitationProbabilityMax?[safe: index] ?? nil

        return HStack(spacing: 12) {
            Text(APIDate.weekdayLabel(date, timeZone: bundle.timeZone, isToday: index == 0))
                .font(.body.weight(index == 0 ? .semibold : .regular))
                .frame(width: 46, alignment: .leading)
            VStack(spacing: 0) {
                WeatherIcon(code: code, size: 24)
                    .frame(height: 26)
                Text((precip ?? 0) >= 20 ? Format.percent(precip) : " ")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color(red: 0.55, green: 0.82, blue: 1.0))
                    .frame(height: 13)
            }
            .frame(width: 34, height: 39)
            Text(Format.temp(low))
                .foregroundStyle(AppTheme.secondaryInk)
                .frame(width: 36, alignment: .trailing)
            temperatureBar(low: low, high: high, weekLow: weekLow, weekHigh: weekHigh,
                           current: index == 0 ? bundle.main.current?.temperature : nil)
            Text(Format.temp(high))
                .fontWeight(.semibold)
                .frame(width: 36, alignment: .trailing)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(AppTheme.tertiaryInk)
        }
        .font(.subheadline)
        .monospacedDigit()
    }

    static func tempColor(_ temp: Double) -> Color {
        switch temp {
        case ..<0: return Color(red: 0.30, green: 0.55, blue: 0.95)
        case ..<10: return Color(red: 0.35, green: 0.75, blue: 0.85)
        case ..<20: return Color(red: 0.45, green: 0.85, blue: 0.55)
        case ..<28: return Color(red: 0.98, green: 0.75, blue: 0.30)
        default: return Color(red: 0.96, green: 0.45, blue: 0.25)
        }
    }

    /// 温度区间条：本周最低~最高为标尺，区间用蓝→橙渐变；
    /// 今天额外标一个当前温度圆点。
    private func temperatureBar(low: Double?, high: Double?,
                                weekLow: Double, weekHigh: Double,
                                current: Double?) -> some View {
        GeometryReader { geometry in
            let span = max(weekHigh - weekLow, 1)
            let start = ((low ?? weekLow) - weekLow) / span
            let end = ((high ?? weekHigh) - weekLow) / span
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.28))
                    .frame(height: 6)
                Capsule()
                    .fill(LinearGradient(
                        colors: [Self.tempColor(low ?? weekLow),
                                 Self.tempColor(high ?? weekHigh)],
                        startPoint: .leading, endPoint: .trailing))
                    .frame(width: min(max(geometry.size.width * (end - start), 8),
                                      max(geometry.size.width
                                          - geometry.size.width * start, 0)),
                           height: 6)
                    .offset(x: geometry.size.width * start)
                if let current {
                    let fraction = min(max((current - weekLow) / span, 0), 1)
                    Circle()
                        .fill(AppTheme.ink)
                        .overlay(Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 1.5))
                        .frame(width: 11, height: 11)
                        .offset(x: geometry.size.width * fraction - 5.5)
                }
            }
            .frame(height: 11)
        }
        .frame(height: 11)
    }
}

/// 详情网格（苹果天气式双列方块）：紫外线 / 日出日落 / 风 / 降水 /
/// 体感 / 湿度 / 能见度 / 气压 / 空气质量。无外层大卡，每块独立玻璃。
struct WeatherDetailsView: View {
    var bundle: WeatherBundle
    @ObservedObject var viewModel: WeatherViewModel

    var body: some View {
        let current = bundle.main.current
        let daily = bundle.main.daily
        let hourly = bundle.main.hourly
        let uv = viewModel.currentUV(for: bundle)
        let uvMax = daily?.uvIndexMax?[safe: 0] ?? nil
        let visibility = viewModel.currentHourlyValue(hourly?.visibility, for: bundle)
        let pressure = current?.surfacePressure
            ?? viewModel.currentHourlyValue(hourly?.surfacePressure, for: bundle)
        let sunrise = (daily?.sunrise?[safe: 0] ?? nil)
            .flatMap { APIDate.parse($0, timeZone: bundle.timeZone) }
        let sunset = (daily?.sunset?[safe: 0] ?? nil)
            .flatMap { APIDate.parse($0, timeZone: bundle.timeZone) }
        let now = Date()
        let isDaytime = sunrise != nil && sunset != nil && now >= sunrise! && now <= sunset!
        let outlook = viewModel.rainOutlook(for: bundle)
        let precipProbability = daily?.precipitationProbabilityMax?[safe: 0] ?? nil

        LazyVGrid(columns: [GridItem(.flexible(), alignment: .top),
                            GridItem(.flexible(), alignment: .top)],
                  alignment: .leading, spacing: 12) {
            DetailCell(systemImage: "sun.max.fill", label: "紫外线指数",
                       value: uv.map { "\(Int($0.rounded()))" } ?? "—",
                       subValue: uv.map { Format.uvLevel($0) }
                           ?? "今日最高 \(uvMax.map { "\(Int($0.rounded()))" } ?? "—")",
                       tint: .yellow)
            DetailCell(systemImage: isDaytime ? "sunset.fill" : "sunrise.fill",
                       label: isDaytime ? "日落" : "日出",
                       value: APIDate.timeLabel(isDaytime ? sunset : sunrise,
                                                timeZone: bundle.timeZone),
                       subValue: "日出 \(APIDate.timeLabel(sunrise, timeZone: bundle.timeZone)) · 日落 \(APIDate.timeLabel(sunset, timeZone: bundle.timeZone))",
                       tint: .orange)
            DetailCell(systemImage: "wind", label: "风",
                       value: current?.windSpeed.map { "\(Int($0.rounded())) km/h" } ?? "—",
                       subValue: "\(Format.windDirection(current?.windDirection)) \(Format.beaufortText(kmh: current?.windSpeed)) · 阵风 \(current?.windGusts.map { "\(Int($0.rounded())) km/h" } ?? "—")",
                       tint: .teal)
            DetailCell(systemImage: "drop.fill", label: "降水",
                       value: outlook.map { Format.mm($0.totalAmount) } ?? "—",
                       subValue: "未来 24 小时累计 · 概率 \(Format.percent(precipProbability))",
                       tint: .blue)
            DetailCell(systemImage: "thermometer.medium", label: "体感温度",
                       value: Format.temp(current?.apparentTemperature),
                       subValue: "实际 \(Format.temp(current?.temperature))",
                       tint: .orange)
            DetailCell(systemImage: "humidity.fill", label: "湿度",
                       value: Format.percent(current?.humidity),
                       subValue: dewPointText,
                       tint: .blue)
            DetailCell(systemImage: "eye.fill", label: "能见度",
                       value: visibility.map { "\(Int(($0 / 1000).rounded())) km" } ?? "—",
                       subValue: visibilityText(visibility),
                       tint: .green)
            DetailCell(systemImage: "gauge.medium", label: "气压",
                       value: pressure.map { "\(Int($0.rounded()))" } ?? "—",
                       subValue: "百帕 hPa",
                       tint: .purple)
            DetailCell(systemImage: "cloud.fill", label: "云量",
                       value: Format.percent(current?.cloudCover
                           ?? viewModel.currentHourlyValue(hourly?.cloudCover, for: bundle)),
                       subValue: WeatherCodeInfo.text(current?.weatherCode),
                       tint: .grayBlue)
        }
    }

    private var dewPointText: String {
        let dew = viewModel.currentHourlyValue(bundle.main.hourly?.dewPoint, for: bundle)
        return dew.map { "露点 \(Format.temp($0))" } ?? " "
    }

    private func visibilityText(_ meters: Double?) -> String {
        guard let meters else { return " " }
        switch meters {
        case ..<1000: return "能见度很低"
        case ..<5000: return "能见度较差"
        case ..<10000: return "能见度一般"
        default: return "能见度良好"
        }
    }
}

// MARK: - 空气质量卡片

/// 空气质量：US AQI 数值与等级、颜色指示条、主要污染物。
/// 数据为 Open-Meteo（CAMS）模型估算，非监测站实测；数值是 US AQI 口径，
/// 与中国 AQI 计算口径不同，等级文字按相同数值区间对应（优/良/轻度污染…）。
struct AirQualityView: View {
    var bundle: WeatherBundle
    /// 半宽双卡模式（与风并排）：只留 AQI 大字、等级、指示条与 PM2.5。
    var compact: Bool = false

    var body: some View {
        Card(title: "空气质量", systemImage: "leaf.fill", fillsHeight: compact, tint: .green) {
            if let air = bundle.airQuality, air.usAQI != nil {
                if compact {
                    compactContent(air)
                } else {
                    content(air)
                }
            } else {
                Text("暂无空气质量数据")
                    .foregroundStyle(AppTheme.secondaryInk)
                    .font(compact ? .caption : .body)
            }
        }
    }

    @ViewBuilder
    private func compactContent(_ air: AirQualityCurrent) -> some View {
        let aqi = air.usAQI ?? 0
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(Int(aqi.rounded()))")
                    .font(.system(size: 34, weight: .light))
                    .monospacedDigit()
                Text(Format.aqiLevel(aqi))
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Self.levelColor(aqi).opacity(0.85), in: Capsule())
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            aqiBar(aqi)
            Text("PM2.5 \(air.pm25.map { "\(Int($0.rounded()))" } ?? "—") µg/m³")
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Text("US AQI 口径 · 模型估算")
                .font(.caption)
                .foregroundStyle(AppTheme.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 苹果天气式紧凑全宽卡（da 2026-12-28：卡太大了改小点）：
    /// 等级词 + 彩色渐变条（圆点定位）+ 一句说明，就够；
    /// 污染物明细网格和长口径说明去掉。等级按 US AQI 国外标准。
    @ViewBuilder
    private func content(_ air: AirQualityCurrent) -> some View {
        let aqi = air.usAQI ?? 0
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(Format.aqiLevel(aqi))
                .font(.system(size: 26, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(Int(aqi.rounded()))")
                    .font(.system(size: 26, weight: .semibold))
                    .monospacedDigit()
                Text("US AQI")
                    .font(.caption2)
                    .foregroundStyle(AppTheme.secondaryInk)
            }
        }
        aqiBar(aqi)
        Text(airQualitySentence(air, aqi: aqi))
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// 一句说明：按 US AQI 等级给健康提示，带 PM2.5 数值。
    private func airQualitySentence(_ air: AirQualityCurrent, aqi: Double) -> String {
        let pm = air.pm25.map { "PM2.5 \(Int($0.rounded())) µg/m³。" } ?? ""
        switch aqi {
        case ..<51:
            return "空气清新，适合户外活动。\(pm)"
        case ..<101:
            return "空气质量可接受，极少数敏感人群留意。\(pm)"
        case ..<151:
            return "敏感人群减少长时间户外活动。\(pm)"
        case ..<201:
            return "建议减少户外活动，外出注意防护。\(pm)"
        case ..<301:
            return "避免户外活动，外出佩戴口罩。\(pm)"
        default:
            return "空气污染严重，尽量留在室内。\(pm)"
        }
    }

    /// 颜色指示条：绿→黄→橙→红→紫→褐，标记点按 AQI/300 定位（封顶）。
    private func aqiBar(_ aqi: Double) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(LinearGradient(stops: [
                        .init(color: .green, location: 0),
                        .init(color: .yellow, location: 50.0 / 300),
                        .init(color: .orange, location: 100.0 / 300),
                        .init(color: .red, location: 150.0 / 300),
                        .init(color: .purple, location: 200.0 / 300),
                        .init(color: Color(red: 0.45, green: 0.10, blue: 0.15),
                              location: 1)],
                        startPoint: .leading, endPoint: .trailing))
                    .frame(height: 8)
                Circle()
                    .fill(.white)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1))
                    .frame(width: 14, height: 14)
                    .offset(x: min(max(0, min(aqi, 300) / 300 * geometry.size.width - 7), max(geometry.size.width - 14, 0)))
            }
        }
        .frame(height: 14)
    }

    static func levelColor(_ aqi: Double) -> Color {
        switch aqi {
        case ..<51: return .green
        case ..<101: return Color(red: 0.92, green: 0.78, blue: 0.15)
        case ..<151: return .orange
        case ..<201: return .red
        case ..<301: return .purple
        default: return Color(red: 0.45, green: 0.10, blue: 0.15)
        }
    }
}

// MARK: - 风卡片

/// 风：当前风速（km/h + 蒲福风力等级）、风向罗盘、阵风、未来几小时风速走势。
struct WindCardView: View {
    var bundle: WeatherBundle
    /// 半宽双卡模式（与空气质量并排）：风速/等级/风向/阵风 + 迷你风速柱。
    var compact: Bool = false

    var body: some View {
        let current = bundle.main.current
        Card(title: "风", systemImage: "wind", fillsHeight: compact, tint: .teal) {
            if compact {
                compactContent(current: current)
            } else {
                fullContent(current: current)
            }
        }
    }

    @ViewBuilder
    private func compactContent(current: CurrentWeather?) -> some View {
        let windItems = hourlyWind
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(current?.windSpeed.map { "\(Int($0.rounded()))" } ?? "—")
                    .font(.system(size: 34, weight: .light))
                    .monospacedDigit()
                Text("km/h")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryInk)
                Text(Format.beaufortText(kmh: current?.windSpeed))
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .glassCapsule(tint: .teal)
                    .lineLimit(1)
            }
            HStack(spacing: 4) {
                if let direction = current?.windDirection {
                    Image(systemName: "arrow.up")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.cyan)
                        .rotationEffect(.degrees(direction + 180))
                }
                Text("\(Format.windDirection(current?.windDirection)) · 阵风 \(current?.windGusts.map { "\(Int($0.rounded())) km/h" } ?? "—")")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            if !windItems.isEmpty {
                let maxSpeed = windItems.map(\.speed).max() ?? 0
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(windItems) { item in
                        VStack(spacing: 2) {
                            RoundedRectangle(cornerRadius: 2.5)
                                .fill(Color.cyan.opacity(0.75))
                                .frame(width: 10,
                                       height: barHeight(item.speed, maxSpeed: maxSpeed) * 0.62)
                            Text(item.shortLabel)
                                .font(.system(size: 9))
                                .foregroundStyle(AppTheme.secondaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 46, alignment: .bottom)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func fullContent(current: CurrentWeather?) -> some View {
            let windItems = hourlyWind
            HStack(spacing: 16) {
                compass(direction: current?.windDirection)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(current?.windSpeed.map { "\(Int($0.rounded()))" } ?? "—")
                            .font(.system(size: 44, weight: .light))
                        Text("km/h")
                            .foregroundStyle(AppTheme.secondaryInk)
                        Text(Format.beaufortText(kmh: current?.windSpeed))
                            .font(.headline)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .glassCapsule(tint: .teal)
                    }
                    Text("\(Format.windDirection(current?.windDirection)) · 阵风 \(current?.windGusts.map { "\(Int($0.rounded())) km/h（\(Format.beaufortText(kmh: $0))）" } ?? "—")")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.secondaryInk)
                }
                Spacer(minLength: 0)
            }
            if !windItems.isEmpty {
                Divider()
                Text("未来几小时风速")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryInk)
                let maxSpeed = windItems.map(\.speed).max() ?? 0
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(windItems) { item in
                        VStack(spacing: 3) {
                            Text("\(Int(item.speed.rounded()))")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color.cyan.opacity(0.75))
                                .frame(width: 16,
                                       height: barHeight(item.speed, maxSpeed: maxSpeed))
                            Text(item.label)
                                .font(.caption2)
                                .foregroundStyle(AppTheme.secondaryInk)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 76, alignment: .bottom)
            }
    }

    /// 罗盘：N/E/S/W 固定，箭头指向风吹去的方向（风向角是风的来向，故 +180°）。
    private func compass(direction: Double?) -> some View {
        ZStack {
            Circle()
                .strokeBorder(AppTheme.hairline, lineWidth: 1.5)
                .frame(width: 86, height: 86)
            Text("北").font(.caption2.weight(.bold)).offset(y: -32)
            Text("南").font(.caption2).foregroundStyle(AppTheme.secondaryInk).offset(y: 32)
            Text("西").font(.caption2).foregroundStyle(AppTheme.secondaryInk).offset(x: -32)
            Text("东").font(.caption2).foregroundStyle(AppTheme.secondaryInk).offset(x: 32)
            if let direction {
                Image(systemName: "arrow.up")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.cyan)
                    .rotationEffect(.degrees(direction + 180))
            } else {
                Text("—").foregroundStyle(AppTheme.secondaryInk)
            }
        }
        .frame(width: 92, height: 92)
        .accessibilityLabel("风向 \(Format.windDirection(direction))")
    }

    private struct WindItem: Identifiable {
        var id: String { label }
        var label: String
        /// 半宽小卡迷你柱用短标签（「现」/小时数字），避免「16时」被截断。
        var shortLabel: String
        var speed: Double
    }

    private var hourlyWind: [WindItem] {
        guard let hourly = bundle.main.hourly,
              let currentTime = bundle.main.current?.time else { return [] }
        let start = hourly.time.firstIndex { $0 >= String(currentTime.prefix(13)) } ?? 0
        return (0..<8).compactMap { offset -> WindItem? in
            let index = start + offset
            guard let timeKey = hourly.time[safe: index],
                  let date = APIDate.parse(timeKey, timeZone: bundle.timeZone),
                  let speed = hourly.windSpeed?[safe: index] ?? nil else { return nil }
            return WindItem(
                label: offset == 0 ? "现在" : APIDate.hourLabel(date, timeZone: bundle.timeZone),
                shortLabel: offset == 0 ? "现"
                    : APIDate.hourNumber(date, timeZone: bundle.timeZone),
                speed: speed
            )
        }
    }

    private func barHeight(_ speed: Double, maxSpeed: Double) -> CGFloat {
        // 按本组最大风速相对缩放（下限 10 km/h 防止微风被夸张成大风），
        // 日常 2~6 km/h 的柱子也有明显高低，不再贴地一排小桩。
        let denominator = max(maxSpeed, 10)
        return 8 + min(speed / denominator, 1) * 34
    }
}

// MARK: - 日出日落卡片（半宽，与生活指数并排）

/// 日出日落半宽卡：大字显示下一个事件（白天看日落、夜里看日出），
/// 下方小字日出/日落时刻与白昼时长。
struct SunCardView: View {
    var bundle: WeatherBundle
    /// 半宽双卡并排时撑满同行高度，与生活指数等高对齐。
    var compact: Bool = false

    var body: some View {
        let daily = bundle.main.daily
        let sunrise = (daily?.sunrise?[safe: 0] ?? nil)
            .flatMap { APIDate.parse($0, timeZone: bundle.timeZone) }
        let sunset = (daily?.sunset?[safe: 0] ?? nil)
            .flatMap { APIDate.parse($0, timeZone: bundle.timeZone) }
        let now = Date()
        let isDaytime = sunrise != nil && sunset != nil && now >= sunrise! && now <= sunset!

        Card(title: "日出日落", systemImage: isDaytime ? "sunset.fill" : "sunrise.fill",
             fillsHeight: compact, tint: .orange) {
            if let sunrise, let sunset, sunset > sunrise {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(APIDate.timeLabel(isDaytime ? sunset : sunrise,
                                               timeZone: bundle.timeZone))
                            .font(.system(size: 30, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .layoutPriority(1)
                        Text(isDaytime ? "日落" : "日出")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.secondaryInk)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    Text("日出 \(APIDate.timeLabel(sunrise, timeZone: bundle.timeZone)) · 日落 \(APIDate.timeLabel(sunset, timeZone: bundle.timeZone))")
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text("白天 \(daylightText(sunrise: sunrise, sunset: sunset))")
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryInk)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("暂无日出日落数据")
                    .foregroundStyle(AppTheme.secondaryInk)
            }
        }
    }

    private func daylightText(sunrise: Date, sunset: Date) -> String {
        let minutes = Int(sunset.timeIntervalSince(sunrise) / 60)
        return "\(minutes / 60) 小时 \(minutes % 60) 分"
    }
}

// MARK: - 生活指数卡片（半宽，与日出日落并排）

/// 生活指数：基于体感温度、降水概率、昼夜温差与空气质量生成的提示。
/// 只是日常参考文案，不作医疗判断；感冒只说风险提示与保暖建议。
struct LifeIndexView: View {
    var bundle: WeatherBundle
    /// 半宽双卡并排时撑满同行高度，与日出日落等高对齐。
    var compact: Bool = false

    var body: some View {
        Card(title: "生活指数", systemImage: "heart", fillsHeight: compact, tint: .pink) {
            VStack(alignment: .leading, spacing: 6) {
                Text(comfortWord)
                    .font(.system(size: 38, weight: .semibold, design: .rounded))
                Text(clothingTip)
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryInk)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(carWashTip) · \(coldTip)")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryInk)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var feels: Double {
        bundle.main.current?.apparentTemperature
            ?? bundle.main.current?.temperature ?? 15
    }

    private var comfortWord: String {
        switch feels {
        case ..<0: return "严寒"
        case ..<6: return "冷"
        case ..<12: return "凉"
        case ..<18: return "凉爽"
        case ..<26: return "舒适"
        case ..<32: return "热"
        default: return "炎热"
        }
    }

    private var clothingTip: String {
        switch feels {
        case ..<0: return "穿衣 厚羽绒加保暖内衣"
        case ..<6: return "穿衣 羽绒服或厚棉服"
        case ..<12: return "穿衣 厚外套加毛衣"
        case ..<18: return "穿衣 薄外套或卫衣"
        case ..<26: return "穿衣 长袖或短袖加薄外套"
        case ..<32: return "穿衣 短袖，注意防晒"
        default: return "穿衣 轻薄透气，防暑补水"
        }
    }

    private var carWashTip: String {
        let probability = bundle.main.daily?.precipitationProbabilityMax?[safe: 0] ?? nil
        let code = bundle.main.current?.weatherCode
        let raining = [51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82, 95, 96, 99]
            .contains(code ?? -1)
        if raining || (probability ?? 0) >= 50 { return "洗车 不太适宜" }
        if (probability ?? 0) >= 25 { return "洗车 较适宜" }
        return "洗车 适宜"
    }

    private var coldTip: String {
        let daily = bundle.main.daily
        let high = daily?.temperatureMax?[safe: 0] ?? nil
        let low = daily?.temperatureMin?[safe: 0] ?? nil
        let swing = (high != nil && low != nil) ? high! - low! : 0
        if feels < 6 || swing >= 12 {
            return "感冒 注意保暖"
        }
        if feels < 12 || swing >= 9 {
            return "感冒 早晚添衣"
        }
        return "感冒 风险较低"
    }
}

// MARK: - 日详情（点 10 日预报某一行进入）

/// 某一天的详情，照苹果天气日详情感觉：日期星期、状况、高低温、
/// 逐小时一排、降水/风/湿度/UV/日出日落等格子。
/// 数据全部来自现有 bundle（彩云覆盖 + 多模型回退的合成结果），
/// 缺的字段不显示对应格子，不硬编；空气质量只有当前值，
/// 只在「今天」详情里显示，不冒充未来某天的预报。
struct DayDetailView: View {
    var bundle: WeatherBundle
    var index: Int
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isNightAppearance) private var isNight

    private struct HourItem: Identifiable {
        var id: String
        var date: Date
        var temperature: Double?
        var code: Int?
        var isDay: Bool
        var precipProbability: Double?
        var precipAmount: Double?
        var windSpeed: Double?
        var windDirection: Double?
        var humidity: Double?
        var apparent: Double?
        var uv: Double?
        var cloudCover: Double?
    }

    var body: some View {
        let daily = bundle.main.daily
        let date = (daily?.time[safe: index] ?? nil)
            .flatMap { APIDate.parse($0, timeZone: bundle.timeZone) }
        let code = daily?.weatherCode?[safe: index] ?? nil
        let low = daily?.temperatureMin?[safe: index] ?? nil
        let high = daily?.temperatureMax?[safe: index] ?? nil
        let hours = hourItems

        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    header(date: date, code: code, low: low, high: high)
                    if !hours.isEmpty {
                        hourlyStrip(hours)
                    }
                    detailGrid(daily: daily, hours: hours)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background {
                AnimatedWeatherBackground(weatherCode: code, isDay: !isNight,
                                          isHaze: index == 0 && bundle.isHaze)
            }
            .foregroundStyle(AppTheme.ink)
            .navigationTitle(titleText(date: date))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(AppTheme.secondaryInk)
                    }
                    .accessibilityLabel("关闭")
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func titleText(date: Date?) -> String {
        guard let date else { return "日详情" }
        let weekday = APIDate.weekdayLabel(date, timeZone: bundle.timeZone,
                                           isToday: index == 0)
        return "\(APIDate.dateLabel(date, timeZone: bundle.timeZone)) \(weekday)"
    }

    private func header(date: Date?, code: Int?, low: Double?, high: Double?) -> some View {
        VStack(spacing: 4) {
            Text(bundle.place.name)
                .font(.title3.weight(.medium))
                .foregroundStyle(AppTheme.secondaryInk)
            HStack(spacing: 10) {
                WeatherIcon(code: code, isDay: !isNight, size: 34)
                Text(WeatherCodeInfo.text(code))
                    .font(.system(size: 30, weight: .semibold))
            }
            Text("最高\(Format.temp(high))  最低\(Format.temp(low))")
                .font(.title3.weight(.medium))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
        .padding(.top, 10)
        .shadow(color: Color.black.opacity(0.22), radius: 6, y: 2)
    }

    /// 逐小时一排：时刻 / 图标 / 降水概率（≥20% 才标）/ 温度，横向滑动。
    private func hourlyStrip(_ hours: [HourItem]) -> some View {
        Card(title: "逐小时", systemImage: "clock", tint: .blue) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(hours) { hour in
                        VStack(spacing: 6) {
                            Text(APIDate.hourLabel(hour.date, timeZone: bundle.timeZone))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.secondaryInk)
                            WeatherIcon(code: hour.code, isDay: hour.isDay, size: 22)
                            Text((hour.precipAmount ?? 0) > 0
                                 ? Format.mm(hour.precipAmount ?? 0)
                                 : ((hour.precipProbability ?? 0) >= 20
                                    ? Format.percent(hour.precipProbability) : " "))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color(red: 0.55, green: 0.82, blue: 1.0))
                            Text(Format.temp(hour.temperature))
                                .font(.body.weight(.semibold))
                                .monospacedDigit()
                        }
                        .frame(width: 52)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    @ViewBuilder
    private func detailGrid(daily: DailyWeather?, hours: [HourItem]) -> some View {
        let precipTotal = hours.compactMap(\.precipAmount).reduce(0, +)
        let hasPrecipAmount = hours.contains { $0.precipAmount != nil }
        let precipProb = daily?.precipitationProbabilityMax?[safe: index] ?? nil
            ?? hours.compactMap(\.precipProbability).max()
        let windMax = daily?.windSpeedMax?[safe: index] ?? nil
            ?? hours.compactMap(\.windSpeed).max()
        let windDirection = daily?.windDirectionDominant?[safe: index] ?? nil
        let humidities = hours.compactMap(\.humidity)
        let apparents = hours.compactMap(\.apparent)
        let uvMax = daily?.uvIndexMax?[safe: index] ?? nil
            ?? hours.compactMap(\.uv).max()
        let sunrise = (daily?.sunrise?[safe: index] ?? nil)
            .flatMap { APIDate.parse($0, timeZone: bundle.timeZone) }
        let sunset = (daily?.sunset?[safe: index] ?? nil)
            .flatMap { APIDate.parse($0, timeZone: bundle.timeZone) }
        let clouds = hours.compactMap(\.cloudCover)

        LazyVGrid(columns: [GridItem(.flexible(), alignment: .top),
                            GridItem(.flexible(), alignment: .top)],
                  alignment: .leading, spacing: 12) {
            if hasPrecipAmount || precipProb != nil {
                DetailCell(systemImage: "drop.fill", label: "降水",
                           value: hasPrecipAmount ? Format.mm(precipTotal) : "—",
                           subValue: "已有时段累计 · 概率 \(Format.percent(precipProb))",
                           tint: .blue)
            }
            if let windMax {
                DetailCell(systemImage: "wind", label: "风",
                           value: "\(Int(windMax.rounded())) km/h",
                           subValue: "\(Format.windDirection(windDirection)) \(Format.beaufortText(kmh: windMax))（最大）",
                           tint: .teal)
            }
            if !humidities.isEmpty {
                DetailCell(systemImage: "humidity.fill", label: "湿度",
                           value: Format.percent(humidities.reduce(0, +) / Double(humidities.count)),
                           subValue: "全天 \(Format.percent(humidities.min()))~\(Format.percent(humidities.max()))",
                           tint: .blue)
            }
            if let uvMax {
                DetailCell(systemImage: "sun.max.fill", label: "紫外线指数",
                           value: "\(Int(uvMax.rounded()))",
                           subValue: "最高 \(Format.uvLevel(uvMax))",
                           tint: .yellow)
            }
            if sunrise != nil || sunset != nil {
                DetailCell(systemImage: "sunrise.fill", label: "日出日落",
                           value: APIDate.timeLabel(sunrise, timeZone: bundle.timeZone),
                           subValue: "日落 \(APIDate.timeLabel(sunset, timeZone: bundle.timeZone))",
                           tint: .orange)
            }
            if !apparents.isEmpty {
                DetailCell(systemImage: "thermometer.medium", label: "体感温度",
                           value: "\(Format.temp(apparents.min()))~\(Format.temp(apparents.max()))",
                           subValue: "全天体感范围",
                           tint: .orange)
            }
            if let aqi = index == 0 ? bundle.airQuality?.usAQI
                : (daily?.usAQI?[safe: index] ?? nil) {
                DetailCell(systemImage: "aqi.medium", label: "空气质量",
                           value: "\(Int(aqi.rounded()))",
                           subValue: "\(Format.aqiLevel(aqi)) · US AQI",
                           tint: .green)
            }
            if !clouds.isEmpty {
                DetailCell(systemImage: "cloud.fill", label: "云量",
                           value: Format.percent(clouds.reduce(0, +) / Double(clouds.count)),
                           subValue: "全天平均",
                           tint: .grayBlue)
            }
        }
    }

    /// 该日期的逐小时数据：按日期字符串前缀匹配（当地墙钟时间）。
    private var hourItems: [HourItem] {
        guard let hourly = bundle.main.hourly,
              let dayKey = bundle.main.daily?.time[safe: index] else { return [] }
        let prefix = String(dayKey.prefix(10))
        return hourly.time.enumerated().compactMap { offset, key -> HourItem? in
            guard key.hasPrefix(prefix),
                  let date = APIDate.parse(key, timeZone: bundle.timeZone)
            else { return nil }
            return HourItem(
                id: key,
                date: date,
                temperature: hourly.temperature?[safe: offset] ?? nil,
                code: hourly.weatherCode?[safe: offset] ?? nil,
                isDay: (hourly.isDay?[safe: offset] ?? nil) != 0,
                precipProbability: hourly.precipitationProbability?[safe: offset] ?? nil,
                precipAmount: hourly.precipitation?[safe: offset] ?? nil,
                windSpeed: hourly.windSpeed?[safe: offset] ?? nil,
                windDirection: hourly.windDirection?[safe: offset] ?? nil,
                humidity: hourly.humidity?[safe: offset] ?? nil,
                apparent: hourly.apparentTemperature?[safe: offset] ?? nil,
                uv: hourly.uvIndex?[safe: offset] ?? nil,
                cloudCover: hourly.cloudCover?[safe: offset] ?? nil
            )
        }
    }
}
