import SwiftUI

/// 未来 7 天预报（基准预报）：天气图标、降水概率、温度区间条。
struct DailyForecastView: View {
    var bundle: WeatherBundle

    var body: some View {
        Card(title: "未来 7 天", systemImage: "calendar") {
            if let daily = bundle.main.daily {
                let weekLow = (daily.temperatureMin ?? []).compactMap { $0 }.min() ?? 0
                let weekHigh = (daily.temperatureMax ?? []).compactMap { $0 }.max() ?? 1
                ForEach(Array(daily.time.enumerated()), id: \.offset) { index, dateKey in
                    if let date = APIDate.parse(dateKey, timeZone: bundle.timeZone) {
                        dayRow(daily: daily, index: index, date: date,
                               weekLow: weekLow, weekHigh: weekHigh)
                        if index < daily.time.count - 1 { Divider() }
                    }
                }
            } else {
                Text("暂无 7 天预报").foregroundStyle(.secondary)
            }
        }
    }

    private func dayRow(daily: DailyWeather, index: Int, date: Date,
                        weekLow: Double, weekHigh: Double) -> some View {
        let low = daily.temperatureMin?[safe: index] ?? nil
        let high = daily.temperatureMax?[safe: index] ?? nil
        let code = daily.weatherCode?[safe: index] ?? nil
        let precip = daily.precipitationProbabilityMax?[safe: index] ?? nil

        return HStack(spacing: 10) {
            Text(APIDate.weekdayLabel(date, timeZone: bundle.timeZone, isToday: index == 0))
                .frame(width: 44, alignment: .leading)
            VStack(spacing: 1) {
                Image(systemName: WeatherCodeInfo.symbol(code))
                    .foregroundStyle(.orange)
                Text(WeatherCodeInfo.text(code))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(width: 52)
            Text(Format.percent(precip))
                .font(.caption)
                .foregroundStyle(.blue)
                .frame(width: 40)
            Text(Format.temp(low))
                .foregroundStyle(.secondary)
                .frame(width: 36, alignment: .trailing)
            temperatureBar(low: low, high: high, weekLow: weekLow, weekHigh: weekHigh)
            Text(Format.temp(high))
                .frame(width: 36, alignment: .leading)
        }
        .font(.subheadline)
    }

    /// 温度区间条：在本周最低~最高范围内定位今天的区间。
    private func temperatureBar(low: Double?, high: Double?,
                                weekLow: Double, weekHigh: Double) -> some View {
        GeometryReader { geometry in
            let span = max(weekHigh - weekLow, 1)
            let start = ((low ?? weekLow) - weekLow) / span
            let end = ((high ?? weekHigh) - weekLow) / span
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color(uiColor: .tertiarySystemFill))
                    .frame(height: 5)
                Capsule()
                    .fill(LinearGradient(colors: [.blue, .orange],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(geometry.size.width * (end - start), 6), height: 5)
                    .offset(x: geometry.size.width * start)
            }
        }
        .frame(height: 5)
    }
}

/// 详情网格：体感、湿度、露点、气压、能见度、UV、降水等。
/// 风与日出日落有各自的醒目卡片（WindCardView / SunCardView），这里不重复。
struct WeatherDetailsView: View {
    var bundle: WeatherBundle
    @ObservedObject var viewModel: WeatherViewModel

    var body: some View {
        let current = bundle.main.current
        let daily = bundle.main.daily
        let hourly = bundle.main.hourly
        let uv = viewModel.currentUV(for: bundle)
        let uvMax = daily?.uvIndexMax?[safe: 0] ?? nil
        let dewPoint = viewModel.currentHourlyValue(hourly?.dewPoint, for: bundle)
        let visibility = viewModel.currentHourlyValue(hourly?.visibility, for: bundle)
        let pressure = current?.surfacePressure
            ?? viewModel.currentHourlyValue(hourly?.surfacePressure, for: bundle)

        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            DetailCell(systemImage: "thermometer.medium", label: "体感温度",
                       value: Format.temp(current?.apparentTemperature),
                       subValue: "实际 \(Format.temp(current?.temperature))")
            DetailCell(systemImage: "humidity.fill", label: "湿度",
                       value: Format.percent(current?.humidity),
                       subValue: "露点 \(Format.temp(dewPoint))")
            DetailCell(systemImage: "gauge.medium", label: "气压",
                       value: pressure.map { "\(Int($0.rounded())) hPa" } ?? "—",
                       subValue: current?.pressureMSL.map { "海平面 \(Int($0.rounded())) hPa" })
            DetailCell(systemImage: "eye.fill", label: "能见度",
                       value: visibility.map { String(format: "%.1f km", $0 / 1000) } ?? "—")
            DetailCell(systemImage: "sun.max.fill", label: "紫外线 UV",
                       value: uv.map { "\(Int($0.rounded())) · \(Format.uvLevel($0))" } ?? "—",
                       subValue: "今日最高 \(uvMax.map { "\(Int($0.rounded()))" } ?? "—")")
            DetailCell(systemImage: "drop.fill", label: "当前降水",
                       value: current?.precipitation.map { String(format: "%.1f mm", $0) } ?? "—",
                       subValue: "今日降水概率 \(Format.percent(daily?.precipitationProbabilityMax?[safe: 0] ?? nil))")
        }
    }
}

// MARK: - 空气质量卡片

/// 空气质量：US AQI 数值与等级、颜色指示条、主要污染物。
/// 数据为 Open-Meteo（CAMS）模型估算，非监测站实测；数值是 US AQI 口径，
/// 与中国 AQI 计算口径不同，等级文字按相同数值区间对应（优/良/轻度污染…）。
struct AirQualityView: View {
    var bundle: WeatherBundle

    var body: some View {
        Card(title: "空气质量", systemImage: "leaf.fill") {
            if let air = bundle.airQuality, air.usAQI != nil {
                content(air)
            } else {
                Text("暂无空气质量数据")
                    .foregroundStyle(.secondary)
            }
        }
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
        Text("数据源：Open-Meteo 空气质量模型估算，非监测站实测；US AQI 与中国 AQI 口径不同，数值不可直接等同当地发布的 AQI。")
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
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.25), lineWidth: 1))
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
        case ..<101: return Color(red: 0.85, green: 0.75, blue: 0.10)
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

    var body: some View {
        let current = bundle.main.current
        Card(title: "风", systemImage: "wind") {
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
                            .background(Color.cyan.opacity(0.35), in: Capsule())
                    }
                    Text("\(Format.windDirection(current?.windDirection)) · 阵风 \(current?.windGusts.map { "\(Int($0.rounded())) km/h（\(Format.beaufortText(kmh: $0))）" } ?? "—")")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            if !hourlyWind.isEmpty {
                Divider()
                Text("未来几小时风速")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(hourlyWind) { item in
                        VStack(spacing: 3) {
                            Text("\(Int(item.speed.rounded()))")
                                .font(.caption.weight(.semibold))
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color.cyan.opacity(0.75))
                                .frame(width: 16, height: barHeight(item.speed))
                            Text(item.label)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 78, alignment: .bottom)
            }
        }
    }

    /// 罗盘：N/E/S/W 固定，箭头指向风吹去的方向（风向角是风的来向，故 +180°）。
    private func compass(direction: Double?) -> some View {
        ZStack {
            Circle()
                .strokeBorder(Color.white.opacity(0.35), lineWidth: 1.5)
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
        var speed: Double
    }

    private var hourlyWind: [WindItem] {
        guard let hourly = bundle.main.hourly,
              let currentTime = bundle.main.current?.time else { return [] }
        let start = hourly.time.firstIndex { $0 >= String(currentTime.prefix(13)) } ?? 0
        return (0..<8).compactMap { offset in
            let index = start + offset
            guard let timeKey = hourly.time[safe: index],
                  let date = APIDate.parse(timeKey, timeZone: bundle.timeZone),
                  let speed = hourly.windSpeed?[safe: index] ?? nil else { return nil }
            return WindItem(
                label: offset == 0 ? "现在" : APIDate.hourLabel(date, timeZone: bundle.timeZone),
                speed: speed
            )
        }
    }

    private func barHeight(_ speed: Double) -> CGFloat {
        // 40 km/h 满格（约 6 级），最小 4pt。
        max(4, min(speed / 40, 1) * 42)
    }
}

// MARK: - 日出日落卡片

/// 日出日落：时间、白昼时长、太阳轨迹弧线（当前太阳位置点）。
struct SunCardView: View {
    var bundle: WeatherBundle

    var body: some View {
        let daily = bundle.main.daily
        let sunrise = (daily?.sunrise?[safe: 0] ?? nil)
            .flatMap { APIDate.parse($0, timeZone: bundle.timeZone) }
        let sunset = (daily?.sunset?[safe: 0] ?? nil)
            .flatMap { APIDate.parse($0, timeZone: bundle.timeZone) }

        Card(title: "日出日落", systemImage: "sunrise.fill") {
            if let sunrise, let sunset, sunset > sunrise {
                sunArc(sunrise: sunrise, sunset: sunset)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("日出", systemImage: "sunrise.fill")
                            .font(.caption).foregroundStyle(.secondary)
                        Text(APIDate.timeLabel(sunrise, timeZone: bundle.timeZone))
                            .font(.title3.weight(.semibold))
                    }
                    Spacer()
                    VStack(spacing: 2) {
                        Text("白昼时长")
                            .font(.caption).foregroundStyle(.secondary)
                        Text(daylightText(sunrise: sunrise, sunset: sunset))
                            .font(.title3.weight(.semibold))
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Label("日落", systemImage: "sunset.fill")
                            .font(.caption).foregroundStyle(.secondary)
                        Text(APIDate.timeLabel(sunset, timeZone: bundle.timeZone))
                            .font(.title3.weight(.semibold))
                    }
                }
            } else {
                Text("暂无日出日落数据")
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// 太阳轨迹：半圆弧 + 地平线，太阳点按当前时刻在白昼中的比例移动；
    /// 日出前/日落后太阳点停在地平线端点并变暗。
    private func sunArc(sunrise: Date, sunset: Date) -> some View {
        let now = Date()
        let fraction = min(max(now.timeIntervalSince(sunrise)
                               / sunset.timeIntervalSince(sunrise), 0), 1)
        let isDaytime = now >= sunrise && now <= sunset

        return GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            let radius = min(width / 2 - 16, height - 18)
            let center = CGPoint(x: width / 2, y: height - 6)
            // 弧线从左（日出，π）到右（日落，0）
            let angle = Double.pi * (1 - fraction)
            let sunPoint = CGPoint(
                x: center.x + radius * CGFloat(cos(angle)),
                y: center.y - radius * CGFloat(sin(angle))
            )
            ZStack {
                Path { path in
                    path.addArc(center: center, radius: radius,
                                startAngle: .degrees(180), endAngle: .degrees(0),
                                clockwise: true) // y 轴向下：顺时针从 180° 到 0° 走上半圆
                }
                .stroke(Color.orange.opacity(0.55),
                        style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                // 地平线
                Path { path in
                    path.move(to: CGPoint(x: 8, y: center.y))
                    path.addLine(to: CGPoint(x: width - 8, y: center.y))
                }
                .stroke(Color.white.opacity(0.35), lineWidth: 1)
                Image(systemName: isDaytime ? "sun.max.fill" : "moon.stars.fill")
                    .font(.title3)
                    .foregroundStyle(isDaytime ? .orange : .secondary)
                    .position(sunPoint)
            }
        }
        .frame(height: 104)
        .accessibilityLabel(isDaytime ? "太阳在地平线以上" : "当前为夜晚")
    }

    private func daylightText(sunrise: Date, sunset: Date) -> String {
        let minutes = Int(sunset.timeIntervalSince(sunrise) / 60)
        return "\(minutes / 60)小时\(minutes % 60)分"
    }
}
