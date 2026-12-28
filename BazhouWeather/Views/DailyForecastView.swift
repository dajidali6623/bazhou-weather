import SwiftUI

/// 10 日预报（苹果天气式）：星期、多色图标、低温、温度区间渐变条、高温；
/// 今天的区间条上带当前温度圆点。
struct DailyForecastView: View {
    var bundle: WeatherBundle

    var body: some View {
        Card(title: "10 日预报", systemImage: "calendar", tint: .indigo) {
            if let daily = bundle.main.daily {
                let weekLow = (daily.temperatureMin ?? []).compactMap { $0 }.min() ?? 0
                let weekHigh = (daily.temperatureMax ?? []).compactMap { $0 }.max() ?? 1
                let dates = daily.time.map { APIDate.parse($0, timeZone: bundle.timeZone) }
                VStack(spacing: 0) {
                    ForEach(Array(daily.time.prefix(10).enumerated()), id: \.offset) { index, _ in
                        if let date = dates[index] {
                            dayRow(daily: daily, index: index, date: date,
                                   weekLow: weekLow, weekHigh: weekHigh)
                                .padding(.vertical, 7)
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
                if let precip, precip >= 20 {
                    Text(Format.percent(precip))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color(red: 0.55, green: 0.82, blue: 1.0))
                }
            }
            .frame(width: 34)
            Text(Format.temp(low))
                .foregroundStyle(AppTheme.secondaryInk)
                .frame(width: 36, alignment: .trailing)
            temperatureBar(low: low, high: high, weekLow: weekLow, weekHigh: weekHigh,
                           current: index == 0 ? bundle.main.current?.temperature : nil)
            Text(Format.temp(high))
                .fontWeight(.semibold)
                .frame(width: 36, alignment: .trailing)
        }
        .font(.subheadline)
        .monospacedDigit()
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
                        colors: [Color(red: 0.35, green: 0.62, blue: 0.92),
                                 Color(red: 0.98, green: 0.72, blue: 0.35),
                                 Color(red: 0.96, green: 0.45, blue: 0.25)],
                        startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(geometry.size.width * (end - start), 8), height: 6)
                    .offset(x: geometry.size.width * start)
                if let current {
                    let fraction = min(max((current - weekLow) / span, 0), 1)
                    Circle()
                        .fill(AppTheme.ink)
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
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
            if let air = bundle.airQuality, let aqi = air.usAQI {
                DetailCell(systemImage: "aqi.medium", label: "空气质量",
                           value: "\(Int(aqi.rounded()))",
                           subValue: "\(Format.aqiLevel(aqi)) · PM2.5 \(air.pm25.map { "\(Int($0.rounded()))" } ?? "—") µg/m³",
                           tint: .green)
            }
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
                    .foregroundStyle(.secondary)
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
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func content(_ air: AirQualityCurrent) -> some View {
        let aqi = air.usAQI ?? 0
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(Int(aqi.rounded()))")
                .font(.system(size: 52, weight: .light))
            VStack(alignment: .leading, spacing: 2) {
                Text(Format.aqiLevel(aqi))
                    .font(.title3.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(Self.levelColor(aqi).opacity(0.85), in: Capsule())
                    .foregroundStyle(.white)
                Text("US AQI 口径")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let european = air.europeanAQI {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("欧洲 AQI")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(Int(european.rounded()))")
                        .font(.title3.weight(.semibold))
                }
            }
        }
        aqiBar(aqi)
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()),
                            GridItem(.flexible())], spacing: 10) {
            pollutant("PM2.5", air.pm25, unit: "µg/m³")
            pollutant("PM10", air.pm10, unit: "µg/m³")
            pollutant("臭氧 O₃", air.ozone, unit: "µg/m³")
            pollutant("二氧化氮", air.nitrogenDioxide, unit: "µg/m³")
            pollutant("二氧化硫", air.sulphurDioxide, unit: "µg/m³")
            // CO 接口单位 µg/m³，国内习惯用 mg/m³，换算后展示。
            pollutant("一氧化碳", air.carbonMonoxide.map { $0 / 1000 }, unit: "mg/m³", decimals: 2)
        }
        Text(aqi >= 200
             ? "数据源：Open-Meteo 空气质量模型估算（US AQI 口径），非监测站实测；模型数值偏高时可能高于当地发布值，出行防护请以当地气象/环保部门发布为准。"
             : "数据源：Open-Meteo 空气质量模型估算，非监测站实测；US AQI 与中国 AQI 口径不同，数值不可直接等同当地发布的 AQI。")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    /// 颜色指示条：绿→黄→橙→红→紫→褐，标记点按 AQI/300 定位（封顶）。
    private func aqiBar(_ aqi: Double) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(LinearGradient(
                        colors: [.green, .yellow, .orange, .red, .purple,
                                 Color(red: 0.45, green: 0.10, blue: 0.15)],
                        startPoint: .leading, endPoint: .trailing))
                    .frame(height: 8)
                Circle()
                    .fill(.white)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1))
                    .frame(width: 14, height: 14)
                    .offset(x: max(0, min(aqi, 300) / 300 * geometry.size.width - 7))
            }
        }
        .frame(height: 14)
    }

    private func pollutant(_ name: String, _ value: Double?,
                           unit: String, decimals: Int = 0) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value.map { String(format: "%.\(decimals)f", $0) } ?? "—")
                .font(.headline)
            Text(unit)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
                    .foregroundStyle(.secondary)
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
                    .foregroundStyle(.secondary)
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
                                .foregroundStyle(.secondary)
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
                            .foregroundStyle(.secondary)
                        Text(Format.beaufortText(kmh: current?.windSpeed))
                            .font(.headline)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .glassCapsule(tint: .teal)
                    }
                    Text("\(Format.windDirection(current?.windDirection)) · 阵风 \(current?.windGusts.map { "\(Int($0.rounded())) km/h（\(Format.beaufortText(kmh: $0))）" } ?? "—")")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            if !windItems.isEmpty {
                Divider()
                Text("未来几小时风速")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
                                .foregroundStyle(.secondary)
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
            Text("南").font(.caption2).foregroundStyle(.secondary).offset(y: 32)
            Text("西").font(.caption2).foregroundStyle(.secondary).offset(x: -32)
            Text("东").font(.caption2).foregroundStyle(.secondary).offset(x: 32)
            if let direction {
                Image(systemName: "arrow.up")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.cyan)
                    .rotationEffect(.degrees(direction + 180))
            } else {
                Text("—").foregroundStyle(.secondary)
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
                    .foregroundStyle(.secondary)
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
