import SwiftUI

// MARK: - 7 日预报（晚霞式）

/// 7 日预报卡：标题「7 日预报」+ 右「N 天详情 >」（N 为实际数据天数，
/// 不假造 15 天）；行：星期 / 图标+状况词 / 低温 / 温度条带当前点 / 高温。
/// 点任意行进日详情；点卡身任意处或「N 天详情」进全部天数详情页。
struct DailyForecastView: View {
    var bundle: WeatherBundle
    @State private var selectedDay: DaySelection?
    @State private var showAllDays = false
    @Environment(\.isNightAppearance) private var isNight

    struct DaySelection: Identifiable {
        var index: Int
        var id: Int { index }
    }

    private var dayCount: Int { bundle.main.daily?.time.count ?? 0 }

    var body: some View {
        Card(title: "7 日预报", systemImage: "calendar",
             trailing: dayCount > 0 ? "\(dayCount) 天详情" : nil,
             trailingAction: dayCount > 0 ? { showAllDays = true } : nil) {
            if let daily = bundle.main.daily, dayCount > 0 {
                dayRows(daily: daily, limit: 7)
            } else {
                Text("暂无逐日预报").foregroundStyle(AppTheme.secondaryInk)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onTapGesture { if dayCount > 0 { showAllDays = true } }
        .sheet(item: $selectedDay) { selection in
            DayDetailView(bundle: bundle, index: selection.index)
                .environment(\.colorScheme, isNight ? .dark : .light)
                .environment(\.isNightAppearance, isNight)
                .preferredColorScheme(isNight ? .dark : .light)
        }
        .sheet(isPresented: $showAllDays) {
            AllDaysView(bundle: bundle)
                .environment(\.colorScheme, isNight ? .dark : .light)
                .environment(\.isNightAppearance, isNight)
                .preferredColorScheme(isNight ? .dark : .light)
        }
    }

    /// 逐日行列表（卡内前 7 天 / 详情页全部天数共用），整行可点。
    func dayRows(daily: DailyWeather, limit: Int) -> some View {
        let weekLow = (daily.temperatureMin ?? []).compactMap { $0 }.min() ?? 0
        let weekHigh = (daily.temperatureMax ?? []).compactMap { $0 }.max() ?? 1
        let dates = daily.time.map { APIDate.parse($0, timeZone: bundle.timeZone) }
        let shown = min(daily.time.count, limit)
        return VStack(spacing: 0) {
            ForEach(Array(daily.time.prefix(shown).enumerated()),
                    id: \.offset) { index, _ in
                if let date = dates[index] {
                    dayRow(daily: daily, index: index, date: date,
                           weekLow: weekLow, weekHigh: weekHigh)
                        .padding(.vertical, 9)
                        .contentShape(Rectangle())
                        // 高优先级：点行进日详情，不触发整卡手势。
                        .highPriorityGesture(TapGesture().onEnded {
                            selectedDay = DaySelection(index: index)
                        })
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel("查看\(APIDate.weekdayLabel(date, timeZone: bundle.timeZone, isToday: index == 0))详情")
                    if index < shown - 1 {
                        Divider().overlay(AppTheme.hairline)
                    }
                }
            }
        }
    }

    private func dayRow(daily: DailyWeather, index: Int, date: Date,
                        weekLow: Double, weekHigh: Double) -> some View {
        let low = daily.temperatureMin?[safe: index] ?? nil
        let high = daily.temperatureMax?[safe: index] ?? nil
        let code = daily.weatherCode?[safe: index] ?? nil
        let condition = index == 0 && bundle.isHaze
            ? "雾霾" : WeatherCodeInfo.text(code)

        return HStack(spacing: 10) {
            Text(APIDate.weekdayLabel(date, timeZone: bundle.timeZone,
                                      isToday: index == 0))
                .font(.system(size: 16, weight: index == 0 ? .semibold : .regular))
                .frame(width: 44, alignment: .leading)
                .lineLimit(1)
            HStack(spacing: 6) {
                WeatherIcon(code: code, size: 24,
                            onLightBackground: !isNight)
                    .frame(width: 28)
                    .background(code == 49
                                ? AppTheme.secondaryInk.opacity(0.35)
                                : Color.clear, in: Circle())
                Text(condition)
                    .font(.system(size: 15))
                    .foregroundStyle(AppTheme.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(Format.temp(low))
                .foregroundStyle(AppTheme.secondaryInk)
                .frame(width: 40, alignment: .trailing)
            temperatureBar(low: low, high: high, weekLow: weekLow,
                           weekHigh: weekHigh,
                           current: index == 0
                               ? bundle.main.current?.temperature : nil)
                .frame(width: 62)
            Text(Format.temp(high))
                .fontWeight(.semibold)
                .frame(width: 40, alignment: .trailing)
        }
        .font(.system(size: 16))
        .monospacedDigit()
    }

    static func tempColor(_ temp: Double) -> Color {
        switch temp {
        case ..<0: return Color(red: 0.25, green: 0.50, blue: 0.95)
        case ..<10: return Color(red: 0.20, green: 0.68, blue: 0.80)
        case ..<20: return Color(red: 0.25, green: 0.75, blue: 0.50)
        case ..<28: return Color(red: 0.95, green: 0.68, blue: 0.20)
        default: return Color(red: 0.94, green: 0.40, blue: 0.22)
        }
    }

    /// 温度区间条：全部天数最低~最高为标尺，区间蓝→橙渐变；
    /// 今天带当前温度圆环点。
    private func temperatureBar(low: Double?, high: Double?,
                                weekLow: Double, weekHigh: Double,
                                current: Double?) -> some View {
        GeometryReader { geometry in
            let span = max(weekHigh - weekLow, 1)
            let start = ((low ?? weekLow) - weekLow) / span
            let end = ((high ?? weekHigh) - weekLow) / span
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(AppTheme.paleBlue)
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
                        .fill(AppTheme.cardFill)
                        .overlay(Circle().strokeBorder(
                            AppTheme.secondaryInk, lineWidth: 2))
                        .frame(width: 11, height: 11)
                        .offset(x: geometry.size.width * fraction - 5.5)
                }
            }
            .frame(height: 11)
        }
        .frame(height: 11)
    }
}

/// 全部天数详情页（数据有多少天显示多少，不假造 15 天）：
/// 大数值今日高低温 + 全部逐日行，点任意行进日详情。
struct AllDaysView: View {
    var bundle: WeatherBundle
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isNightAppearance) private var isNight
    @State private var selectedDay: DailyForecastView.DaySelection?

    var body: some View {
        let daily = bundle.main.daily
        let count = daily?.time.count ?? 0
        let low = daily?.temperatureMin?[safe: 0] ?? nil
        let high = daily?.temperatureMax?[safe: 0] ?? nil
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: "calendar")
                            Text("\(count) 天预报")
                        }
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(AppTheme.secondaryInk)
                        Text("\(Format.temp(low))~\(Format.temp(high))")
                            .font(.system(size: 52, weight: .medium))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text("今天 · \(bundle.conditionText)")
                            .font(.system(size: 16))
                            .foregroundStyle(AppTheme.secondaryInk)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    Card(title: "逐日详情", systemImage: "list.bullet") {
                        if let daily, count > 0 {
                            // 复用行渲染但点击在本页内弹日详情：
                            // 用 DailyForecastView 的行需其 selectedDay，
                            // 这里独立渲染同版式行。
                            AllDayRows(bundle: bundle, daily: daily,
                                       isNight: isNight) { index in
                                selectedDay = .init(index: index)
                            }
                        } else {
                            Text("暂无逐日数据")
                                .foregroundStyle(AppTheme.secondaryInk)
                        }
                    }
                    Text("数据来源：\(bundle.dataSourceName)")
                        .font(.caption)
                        .foregroundStyle(AppTheme.tertiaryInk)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background {
                LinearGradient(colors: [AppTheme.pageTop, AppTheme.pageBottom],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            }
            .foregroundStyle(AppTheme.ink)
            .navigationTitle("\(count) 天预报")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(AppTheme.secondaryInk)
                            .frame(width: 32, height: 32)
                            .background(AppTheme.mutedFill, in: Circle())
                    }
                    .accessibilityLabel("关闭")
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .sheet(item: $selectedDay) { selection in
            DayDetailView(bundle: bundle, index: selection.index)
                .environment(\.colorScheme, isNight ? .dark : .light)
                .environment(\.isNightAppearance, isNight)
                .preferredColorScheme(isNight ? .dark : .light)
        }
    }
}

/// 全部天数行（与 7 日卡同版式，日期带月日，整行可点）。
private struct AllDayRows: View {
    var bundle: WeatherBundle
    var daily: DailyWeather
    var isNight: Bool
    var onSelect: (Int) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(daily.time.enumerated()), id: \.offset) { index, key in
                if let date = APIDate.parse(key, timeZone: bundle.timeZone) {
                    let low = daily.temperatureMin?[safe: index] ?? nil
                    let high = daily.temperatureMax?[safe: index] ?? nil
                    let code = daily.weatherCode?[safe: index] ?? nil
                    let precip = daily.precipitationProbabilityMax?[safe: index] ?? nil
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(APIDate.weekdayLabel(
                                date, timeZone: bundle.timeZone,
                                isToday: index == 0))
                                .font(.system(size: 16,
                                              weight: index == 0 ? .semibold : .regular))
                            Text(APIDate.dateLabel(date, timeZone: bundle.timeZone))
                                .font(.caption)
                                .foregroundStyle(AppTheme.tertiaryInk)
                        }
                        .frame(width: 52, alignment: .leading)
                        HStack(spacing: 6) {
                            WeatherIcon(code: code, size: 24,
                                        onLightBackground: !isNight)
                                .frame(width: 28)
                                .background(code == 49
                                            ? AppTheme.secondaryInk.opacity(0.35)
                                            : Color.clear, in: Circle())
                            VStack(alignment: .leading, spacing: 1) {
                                Text(index == 0 && bundle.isHaze
                                     ? "雾霾" : WeatherCodeInfo.text(code))
                                    .font(.system(size: 15))
                                    .foregroundStyle(AppTheme.secondaryInk)
                                    .lineLimit(1)
                                if let precip, precip >= 20 {
                                    Text("降水 \(Format.percent(precip))")
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.accent)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(Format.temp(low))
                            .foregroundStyle(AppTheme.secondaryInk)
                            .frame(width: 40, alignment: .trailing)
                        Text(Format.temp(high))
                            .fontWeight(.semibold)
                            .frame(width: 40, alignment: .trailing)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(AppTheme.tertiaryInk)
                    }
                    .font(.system(size: 16))
                    .monospacedDigit()
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                    .onTapGesture { onSelect(index) }
                    .accessibilityAddTraits(.isButton)
                    if index < daily.time.count - 1 {
                        Divider().overlay(AppTheme.hairline)
                    }
                }
            }
        }
    }
}

// MARK: - 详情双列（晚霞式）

/// 详情双列白卡：小时降水 / 风速风向 / 云量 / 能见度 / 气压 /
/// 紫外线（无短波辐射数据，用 UV，不编造）/ 体感 / 湿度。
/// 每个小卡整卡可点，进对应详情页。
struct WeatherDetailsView: View {
    var bundle: WeatherBundle
    @ObservedObject var viewModel: WeatherViewModel
    @Environment(\.isNightAppearance) private var isNight
    @State private var sheet: MetricSheetData?

    var body: some View {
        let current = bundle.main.current
        let hourly = bundle.main.hourly
        let uv = viewModel.currentUV(for: bundle)
        let uvMax = bundle.main.daily?.uvIndexMax?[safe: 0] ?? nil
        let visibilityM = viewModel.currentHourlyValue(hourly?.visibility,
                                                       for: bundle)
        let visibilityKm = visibilityM.map { $0 / 1000 }
        let pressure = current?.surfacePressure
            ?? viewModel.currentHourlyValue(hourly?.surfacePressure, for: bundle)
        let cloud = current?.cloudCover
            ?? viewModel.currentHourlyValue(hourly?.cloudCover, for: bundle)
        let outlook = viewModel.rainOutlook(for: bundle)
        let precipNow = outlook?.hours.first?.amount ?? current?.precipitation ?? 0

        LazyVGrid(columns: [GridItem(.flexible(), alignment: .top),
                            GridItem(.flexible(), alignment: .top)],
                  alignment: .leading, spacing: 12) {
            cell(DetailCell(
                systemImage: "cloud.rain.fill", label: "小时降水",
                value: String(format: "%.1f", precipNow), unit: "mm",
                subValue: MetricSheetBuilder.precipWord(bundle: bundle,
                                                        outlook: outlook),
                footer: outlook.map {
                    "24h 累计 \(String(format: "%.1f", $0.totalAmount)) mm"
                },
                tint: .blue)) {
                sheet = MetricSheetBuilder.precip(bundle: bundle,
                                                  viewModel: viewModel)
            }
            cell(DetailCell(
                systemImage: "wind", label: "风速风向",
                value: current?.windSpeed.map {
                    String(format: "%.1f", $0)
                } ?? "—",
                unit: "km/h",
                subValue: "\(Format.windDirection(current?.windDirection)) · \(Format.beaufortText(kmh: current?.windSpeed))",
                footer: "阵风 \(current?.windGusts.map { String(format: "%.1f km/h", $0) } ?? "—")",
                tint: .teal)) {
                sheet = MetricSheetBuilder.wind(bundle: bundle)
            }
            cell(DetailCell(
                systemImage: "cloud.fill", label: "云量",
                value: Format.percent(cloud),
                subValue: WeatherWords.cloud(cloud),
                footer: visibilityKm.map {
                    "能见度 \(String(format: "%.1f", $0)) km"
                },
                tint: .grayBlue)) {
                sheet = MetricSheetBuilder.cloud(bundle: bundle,
                                                 viewModel: viewModel)
            }
            cell(DetailCell(
                systemImage: "eye.fill", label: "能见度",
                value: visibilityKm.map { String(format: "%.1f", $0) } ?? "—",
                unit: "km",
                subValue: WeatherWords.visibility(visibilityKm),
                footer: cloud.map { "云量 \(Format.percent($0))" },
                tint: .green)) {
                sheet = MetricSheetBuilder.visibility(bundle: bundle,
                                                      viewModel: viewModel)
            }
            cell(DetailCell(
                systemImage: "gauge.medium", label: "气压",
                value: pressure.map { "\(Int($0.rounded()))" } ?? "—",
                unit: "hPa",
                subValue: WeatherWords.pressure(pressure),
                footer: "标准气压 1013",
                tint: .purple)) {
                sheet = MetricSheetBuilder.pressure(bundle: bundle,
                                                    viewModel: viewModel)
            }
            cell(DetailCell(
                systemImage: "sun.max.fill", label: "紫外线指数",
                value: uv.map { "\(Int($0.rounded()))" } ?? "—",
                subValue: uv.map { Format.uvLevel($0) } ?? "暂无数据",
                footer: uvMax.map { "今日最高 \(Int($0.rounded()))" },
                tint: .yellow)) {
                sheet = MetricSheetBuilder.uv(bundle: bundle,
                                              viewModel: viewModel)
            }
            cell(DetailCell(
                systemImage: "thermometer.medium", label: "体感温度",
                value: Format.temp(current?.apparentTemperature),
                subValue: WeatherWords.feels(current?.apparentTemperature),
                footer: "实际 \(Format.temp(current?.temperature))",
                tint: .orange)) {
                sheet = MetricSheetBuilder.feels(bundle: bundle,
                                                 viewModel: viewModel)
            }
            cell(DetailCell(
                systemImage: "humidity.fill", label: "湿度",
                value: Format.percent(current?.humidity),
                subValue: dewPointText,
                footer: "相对湿度",
                tint: .blue)) {
                sheet = MetricSheetBuilder.humidity(bundle: bundle,
                                                    viewModel: viewModel)
            }
        }
        .metricSheet(item: $sheet, isNight: isNight)
    }

    private func cell(_ content: DetailCell,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) { content }
            .buttonStyle(.plain)
    }

    private var dewPointText: String {
        let dew = viewModel.currentHourlyValue(bundle.main.hourly?.dewPoint,
                                               for: bundle)
        return dew.map { "露点 \(Format.temp($0))" } ?? " "
    }
}

// MARK: - 空气质量（US AQI）

/// 空气质量卡：数值与等级词均为 US AQI 标准（良好/中等/对敏感人群
/// 不健康/不健康/非常不健康/危险），标注 US AQI，不用中国标准冒充。
/// 整卡可点进空气详情页。
struct AirQualityView: View {
    var bundle: WeatherBundle
    var compact: Bool = false
    @Environment(\.isNightAppearance) private var isNight
    @State private var sheet: MetricSheetData?

    var body: some View {
        Card(title: "空气质量", systemImage: "leaf.fill",
             trailing: "详情", trailingAction: { openDetail() },
             fillsHeight: compact, tint: .green) {
            if let air = bundle.airQuality, air.usAQI != nil {
                content(air)
            } else {
                Text("暂无空气质量数据")
                    .foregroundStyle(AppTheme.secondaryInk)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onTapGesture { openDetail() }
        .metricSheet(item: $sheet, isNight: isNight)
    }

    private func openDetail() {
        sheet = MetricSheetBuilder.air(bundle: bundle)
    }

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
        Text(MetricSheetBuilder.airSentence(air, aqi: aqi))
            .font(.subheadline)
            .foregroundStyle(AppTheme.secondaryInk)
            .fixedSize(horizontal: false, vertical: true)
    }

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
                    .fill(AppTheme.cardFill)
                    .overlay(Circle().strokeBorder(AppTheme.secondaryInk,
                                                   lineWidth: 1.5))
                    .frame(width: 14, height: 14)
                    .offset(x: min(max(0, min(aqi, 300) / 300
                                       * geometry.size.width - 7),
                                   max(geometry.size.width - 14, 0)))
            }
        }
        .frame(height: 14)
    }

    static func levelColor(_ aqi: Double) -> Color {
        switch aqi {
        case ..<51: return .green
        case ..<101: return Color(red: 0.85, green: 0.72, blue: 0.10)
        case ..<151: return .orange
        case ..<201: return .red
        case ..<301: return .purple
        default: return Color(red: 0.45, green: 0.10, blue: 0.15)
        }
    }
}

// MARK: - 风速风向卡

/// 风速风向卡（晚霞式）：大风速、风向·等级、罗盘、阵风脚注。
/// 整卡可点进风速详情页（逐小时风速/风向/阵风）。
struct WindCardView: View {
    var bundle: WeatherBundle
    var compact: Bool = false
    @Environment(\.isNightAppearance) private var isNight
    @State private var sheet: MetricSheetData?

    var body: some View {
        let current = bundle.main.current
        Card(title: "风速风向", systemImage: "wind",
             trailing: "详情", trailingAction: { openDetail() },
             fillsHeight: compact, tint: .teal) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(current?.windSpeed.map {
                            String(format: "%.1f", $0)
                        } ?? "—")
                            .font(.system(size: 36, weight: .medium))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text("km/h")
                            .font(.system(size: 15))
                            .foregroundStyle(AppTheme.secondaryInk)
                    }
                    Text("\(Format.windDirection(current?.windDirection)) · \(Format.beaufortText(kmh: current?.windSpeed))")
                        .font(.system(size: 15))
                        .foregroundStyle(AppTheme.secondaryInk)
                        .lineLimit(1)
                    Text("阵风 \(current?.windGusts.map { String(format: "%.1f km/h", $0) } ?? "—")")
                        .font(.system(size: 13))
                        .foregroundStyle(AppTheme.tertiaryInk)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                compass(direction: current?.windDirection)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onTapGesture { openDetail() }
        .metricSheet(item: $sheet, isNight: isNight)
    }

    private func openDetail() {
        sheet = MetricSheetBuilder.wind(bundle: bundle)
    }

    /// 罗盘：刻度环 + 箭头指向风吹去的方向（风向角是来向，故 +180°）。
    private func compass(direction: Double?) -> some View {
        ZStack {
            Circle()
                .strokeBorder(AppTheme.hairline, lineWidth: 1.2)
                .frame(width: 72, height: 72)
            ForEach(0..<12, id: \.self) { tick in
                Capsule()
                    .fill(AppTheme.tertiaryInk.opacity(tick % 3 == 0 ? 0.9 : 0.45))
                    .frame(width: 1.6, height: tick % 3 == 0 ? 7 : 4.5)
                    .offset(y: -31)
                    .rotationEffect(.degrees(Double(tick) * 30))
            }
            Text("北").font(.system(size: 10, weight: .semibold))
                .foregroundStyle(AppTheme.secondaryInk)
                .offset(y: -22)
            if let direction {
                Image(systemName: "location.north.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppTheme.ink)
                    .rotationEffect(.degrees(direction + 180))
            } else {
                Text("—").foregroundStyle(AppTheme.secondaryInk)
            }
        }
        .frame(width: 76, height: 76)
        .accessibilityLabel("风向 \(Format.windDirection(direction))")
    }
}

// MARK: - 日出与光影（全宽）

/// 日出与光影卡（晚霞式）：标题 + 距日落/日出 + 详情，
/// 弧线太阳轨迹、日出/正午/日落、高度·方位。整卡可点进详情页。
struct SunCardView: View {
    var bundle: WeatherBundle
    var compact: Bool = false
    @Environment(\.isNightAppearance) private var isNight
    @State private var sheet: MetricSheetData?

    var body: some View {
        let daily = bundle.main.daily
        let sunrise = (daily?.sunrise?[safe: 0] ?? nil)
            .flatMap { APIDate.parse($0, timeZone: bundle.timeZone) }
        let sunset = (daily?.sunset?[safe: 0] ?? nil)
            .flatMap { APIDate.parse($0, timeZone: bundle.timeZone) }
        Card(title: "日出与光影", systemImage: "sun.max.fill",
             subtitle: subtitle(sunrise: sunrise, sunset: sunset),
             trailing: "详情", trailingAction: { openDetail() },
             fillsHeight: compact, tint: .orange) {
            if let sunrise, let sunset, sunset > sunrise {
                content(sunrise: sunrise, sunset: sunset)
            } else {
                Text("暂无日出日落数据")
                    .foregroundStyle(AppTheme.secondaryInk)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onTapGesture { openDetail() }
        .metricSheet(item: $sheet, isNight: isNight)
    }

    private func openDetail() {
        sheet = MetricSheetBuilder.sun(bundle: bundle)
    }

    private func subtitle(sunrise: Date?, sunset: Date?) -> String? {
        guard let sunrise, let sunset else { return nil }
        let now = Date()
        if now < sunrise {
            return "· 距日出 \(durationText(sunrise.timeIntervalSince(now)))"
        }
        if now <= sunset {
            return "· 距日落 \(durationText(sunset.timeIntervalSince(now)))"
        }
        return "· 已日落"
    }

    private func durationText(_ interval: TimeInterval) -> String {
        let minutes = max(Int(interval / 60), 0)
        return "\(minutes / 60) 小时 \(minutes % 60) 分"
    }

    @ViewBuilder
    private func content(sunrise: Date, sunset: Date) -> some View {
        let now = Date()
        let progress = min(max(now.timeIntervalSince(sunrise)
                               / sunset.timeIntervalSince(sunrise), 0), 1)
        let isDaytime = now >= sunrise && now <= sunset
        let noon = sunrise.addingTimeInterval(
            sunset.timeIntervalSince(sunrise) / 2)
        let position = SolarPosition.position(
            date: now, latitude: bundle.place.latitude,
            longitude: bundle.place.longitude)
        SunArcView(progress: progress, isDaytime: isDaytime)
            .frame(height: 84)
        HStack(alignment: .top, spacing: 0) {
            sunTime(label: "日出", icon: "sunrise.fill", date: sunrise,
                    alignment: .leading)
            sunTime(label: "正午", icon: "sun.max.fill", date: noon,
                    alignment: .center)
            sunTime(label: "日落", icon: "sunset.fill", date: sunset,
                    alignment: .trailing)
        }
        HStack(spacing: 8) {
            Image(systemName: "safari")
                .font(.system(size: 14))
                .foregroundStyle(AppTheme.secondaryInk)
            Text("高度 \(String(format: "%.1f", position.altitude))° · 方位 \(Int(position.azimuth.rounded()))° \(WeatherWords.compassPoint(position.azimuth))")
                .font(.system(size: 14))
                .foregroundStyle(AppTheme.secondaryInk)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 4)
            Text(isDaytime ? "日间晴光" : "夜间")
                .font(.system(size: 13))
                .foregroundStyle(AppTheme.secondaryInk)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(AppTheme.mutedFill, in: Capsule())
        }
    }

    private func sunTime(label: String, icon: String, date: Date,
                         alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                Text(label)
                    .font(.system(size: 14))
            }
            .foregroundStyle(AppTheme.secondaryInk)
            Text(APIDate.timeLabel(date, timeZone: bundle.timeZone))
                .font(.system(size: 24, weight: .semibold))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity,
               alignment: alignment == .leading ? .leading
                   : (alignment == .trailing ? .trailing : .center))
    }
}

/// 太阳弧线：虚线地平线 + 浅弧轨迹 + 太阳点（位置按日出→日落进度），
/// 左下到太阳点的光影线（晚霞式）。
struct SunArcView: View {
    var progress: Double
    var isDaytime: Bool

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            let start = CGPoint(x: 6, y: height - 8)
            let end = CGPoint(x: width - 6, y: height - 8)
            let control = CGPoint(x: width / 2, y: -height * 0.72)
            let t = min(max(progress, 0), 1)
            let sun = quadPoint(t: t, start: start, control: control, end: end)
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: height - 8))
                    path.addLine(to: CGPoint(x: width, y: height - 8))
                }
                .stroke(AppTheme.hairline,
                        style: StrokeStyle(lineWidth: 1, dash: [4, 5]))
                Path { path in
                    path.move(to: start)
                    path.addQuadCurve(to: end, control: control)
                }
                .stroke(AppTheme.tertiaryInk.opacity(0.45), lineWidth: 2)
                Path { path in
                    path.move(to: start)
                    path.addLine(to: sun)
                }
                .stroke(Color(red: 0.76, green: 0.60, blue: 0.38)
                            .opacity(isDaytime ? 0.9 : 0.35),
                        style: StrokeStyle(lineWidth: 3, lineCap: .round))
                Circle()
                    .fill(Color(red: 0.98, green: 0.80, blue: 0.45)
                              .opacity(isDaytime ? 0.35 : 0.15))
                    .frame(width: 30, height: 30)
                    .position(sun)
                Circle()
                    .fill(isDaytime
                          ? Color(red: 0.55, green: 0.42, blue: 0.25)
                          : AppTheme.tertiaryInk)
                    .frame(width: 14, height: 14)
                    .position(sun)
            }
        }
    }

    private func quadPoint(t: Double, start: CGPoint,
                           control: CGPoint, end: CGPoint) -> CGPoint {
        let mt = 1 - t
        return CGPoint(
            x: mt * mt * start.x + 2 * mt * t * control.x + t * t * end.x,
            y: mt * mt * start.y + 2 * mt * t * control.y + t * t * end.y)
    }
}

// MARK: - 生活指数

/// 生活指数卡（晚霞式）：标题 + 穿衣摘要 + 全部，
/// 横滚小卡（穿衣/舒适度/运动/洗车/感冒/紫外线）。
/// 点小卡进该指数详情，点卡身任意处或「全部」进全部指数详情。
struct LifeIndexView: View {
    var bundle: WeatherBundle
    var compact: Bool = false
    @Environment(\.isNightAppearance) private var isNight
    @State private var sheet: MetricSheetData?

    struct Item: Identifiable {
        var id: String
        var icon: String
        var label: String
        var value: String
        var detail: MetricSheetData
    }

    var body: some View {
        let items = makeItems()
        Card(title: "生活指数", systemImage: "leaf.fill",
             subtitle: items.first.map { "· 穿衣 \($0.value)" },
             trailing: "全部", trailingAction: { openAll(items) },
             fillsHeight: compact, tint: .pink) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 7) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(AppTheme.ink)
                                    .frame(width: 34, height: 34)
                                    .background(AppTheme.cardFill, in: Circle())
                                Text(item.label)
                                    .font(.system(size: 15))
                                    .foregroundStyle(AppTheme.secondaryInk)
                                    .lineLimit(1)
                            }
                            Text(item.value)
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(AppTheme.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(width: 132, alignment: .leading)
                        .padding(14)
                        .background(AppTheme.mutedFill,
                                    in: RoundedRectangle(cornerRadius: 18,
                                                         style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 18,
                                                       style: .continuous))
                        .highPriorityGesture(TapGesture().onEnded {
                            sheet = item.detail
                        })
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel("\(item.label) \(item.value)，查看详情")
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onTapGesture { openAll(items) }
        .metricSheet(item: $sheet, isNight: isNight)
    }

    private func openAll(_ items: [Item]) {
        sheet = MetricSheetData(
            id: "life-all", title: "生活指数", systemImage: "leaf.fill",
            bigValue: items.first?.value ?? "—",
            subtitle: "穿衣建议",
            explanation: "根据体感温度、降水概率、昼夜温差与空气质量生成，仅供日常参考。",
            rowsTitle: "全部指数",
            rows: items.map {
                DetailRowData(id: $0.id, label: $0.label, value: $0.value,
                              systemImage: $0.icon)
            },
            footerNote: "数据来源：\(bundle.dataSourceName)")
    }

    private var feels: Double {
        bundle.main.current?.apparentTemperature
            ?? bundle.main.current?.temperature ?? 15
    }

    private func makeItems() -> [Item] {
        let clothing: String
        switch feels {
        case ..<0: clothing = "厚羽绒服"
        case ..<6: clothing = "羽绒棉服"
        case ..<12: clothing = "厚外套"
        case ..<18: clothing = "薄外套"
        case ..<26: clothing = "长袖薄衫"
        case ..<32: clothing = "短袖"
        default: clothing = "轻薄透气"
        }
        let comfort: String
        switch feels {
        case ..<0: comfort = "严寒"
        case ..<6: comfort = "很冷"
        case ..<12: comfort = "偏冷"
        case ..<18: comfort = "凉爽"
        case ..<26: comfort = "舒适"
        case ..<32: comfort = "偏热"
        default: comfort = "炎热"
        }
        let probability = bundle.main.daily?
            .precipitationProbabilityMax?[safe: 0] ?? nil
        let code = bundle.main.current?.weatherCode
        let raining = WeatherSceneResolver.isPrecipitation(code)
        let aqi = bundle.airQuality?.usAQI
        let sport: String
        if raining || (probability ?? 0) >= 60 || (aqi ?? 0) >= 151 {
            sport = "不太适宜"
        } else if (probability ?? 0) >= 30 || (aqi ?? 0) >= 101
                    || feels < 0 || feels >= 32 {
            sport = "较适宜"
        } else {
            sport = "适宜"
        }
        let carWash: String
        if raining || (probability ?? 0) >= 50 {
            carWash = "不太适宜"
        } else if (probability ?? 0) >= 25 {
            carWash = "较适宜"
        } else {
            carWash = "适宜"
        }
        let daily = bundle.main.daily
        let high = daily?.temperatureMax?[safe: 0] ?? nil
        let low = daily?.temperatureMin?[safe: 0] ?? nil
        let swing = (high != nil && low != nil) ? high! - low! : 0
        let cold: String
        if feels < 6 || swing >= 12 {
            cold = "注意保暖"
        } else if feels < 12 || swing >= 9 {
            cold = "早晚添衣"
        } else {
            cold = "风险较低"
        }
        let uvMax = daily?.uvIndexMax?[safe: 0] ?? nil

        func detail(id: String, icon: String, label: String, value: String,
                    explanation: String,
                    rows: [DetailRowData]) -> MetricSheetData {
            MetricSheetData(id: "life-\(id)", title: label, systemImage: icon,
                            bigValue: value, subtitle: "生活指数",
                            explanation: explanation,
                            rowsTitle: "依据数据", rows: rows,
                            footerNote: "仅供日常参考 · 数据来源：\(bundle.dataSourceName)")
        }
        let feelsRows = [
            DetailRowData(id: "feels", label: "体感温度",
                          value: Format.temp(bundle.main.current?.apparentTemperature),
                          systemImage: "thermometer.medium"),
            DetailRowData(id: "temp", label: "实际温度",
                          value: Format.temp(bundle.main.current?.temperature),
                          systemImage: "thermometer.medium"),
            DetailRowData(id: "range", label: "今日温度",
                          value: "\(Format.temp(low))~\(Format.temp(high))",
                          systemImage: "calendar")
        ]
        var items: [Item] = [
            Item(id: "clothing", icon: "tshirt.fill", label: "穿衣",
                 value: clothing,
                 detail: detail(id: "clothing", icon: "tshirt.fill",
                                label: "穿衣", value: clothing,
                                explanation: "按当前体感温度 \(Format.temp(feels)) 给出的穿衣建议，早晚温差大时记得添衣。",
                                rows: feelsRows)),
            Item(id: "comfort", icon: "sparkles", label: "舒适度",
                 value: comfort,
                 detail: detail(id: "comfort", icon: "sparkles",
                                label: "舒适度", value: comfort,
                                explanation: "主要由体感温度决定，湿度与风也会影响实际感受。",
                                rows: feelsRows + [
                                    DetailRowData(
                                        id: "humidity", label: "湿度",
                                        value: Format.percent(bundle.main.current?.humidity),
                                        systemImage: "humidity.fill"),
                                    DetailRowData(
                                        id: "wind", label: "风速",
                                        value: bundle.main.current?.windSpeed.map {
                                            "\(Int($0.rounded())) km/h"
                                        } ?? "—",
                                        systemImage: "wind")
                                ])),
            Item(id: "sport", icon: "figure.run", label: "运动",
                 value: sport,
                 detail: detail(id: "sport", icon: "figure.run",
                                label: "运动", value: sport,
                                explanation: "综合降水概率、空气质量（US AQI）与体感温度判断。",
                                rows: [
                                    DetailRowData(
                                        id: "prob", label: "今日降水概率",
                                        value: Format.percent(probability),
                                        systemImage: "cloud.rain.fill"),
                                    DetailRowData(
                                        id: "aqi", label: "空气质量 US AQI",
                                        value: aqi.map {
                                            "\(Int($0.rounded())) · \(Format.aqiLevel($0))"
                                        } ?? "暂无数据",
                                        systemImage: "leaf.fill"),
                                    DetailRowData(
                                        id: "feels", label: "体感温度",
                                        value: Format.temp(feels),
                                        systemImage: "thermometer.medium")
                                ])),
            Item(id: "carwash", icon: "car.fill", label: "洗车",
                 value: carWash,
                 detail: detail(id: "carwash", icon: "car.fill",
                                label: "洗车", value: carWash,
                                explanation: "降水概率高时洗车容易白洗，建议等晴稳了再洗。",
                                rows: [
                                    DetailRowData(
                                        id: "prob", label: "今日降水概率",
                                        value: Format.percent(probability),
                                        systemImage: "cloud.rain.fill"),
                                    DetailRowData(
                                        id: "cond", label: "当前状况",
                                        value: bundle.conditionText,
                                        systemImage: "cloud.fill")
                                ])),
            Item(id: "cold", icon: "cross.case.fill", label: "感冒",
                 value: cold,
                 detail: detail(id: "cold", icon: "cross.case.fill",
                                label: "感冒", value: cold,
                                explanation: "昼夜温差大或体感偏低时注意保暖；这只是日常提示，不作医疗判断。",
                                rows: feelsRows + [
                                    DetailRowData(
                                        id: "swing", label: "昼夜温差",
                                        value: (high != nil && low != nil)
                                            ? Format.temp(swing).replacingOccurrences(of: "°", with: "°")
                                            : "—",
                                        systemImage: "arrow.up.arrow.down")
                                ]))
        ]
        if let uvMax {
            items.append(Item(
                id: "uv", icon: "sun.max.fill", label: "紫外线",
                value: Format.uvLevel(uvMax),
                detail: detail(id: "uv", icon: "sun.max.fill",
                               label: "紫外线", value: Format.uvLevel(uvMax),
                               explanation: "今日紫外线最高 \(Int(uvMax.rounded()))，\(Format.uvLevel(uvMax))；正午前后注意防晒。",
                               rows: [
                                   DetailRowData(
                                       id: "uvmax", label: "今日最高",
                                       value: "\(Int(uvMax.rounded())) · \(Format.uvLevel(uvMax))",
                                       systemImage: "sun.max.fill")
                               ])))
        }
        return items
    }
}

// MARK: - 指标详情数据组装（只读 bundle 现有字段）

@MainActor
enum MetricSheetBuilder {
    // 逐小时行/柱小工具
    static func hourRows(bundle: WeatherBundle,
                         series: [(date: Date, value: Double)],
                         format: (Double) -> String,
                         sub: ((Date, Double) -> String?)? = nil)
        -> [DetailRowData] {
        series.enumerated().map { index, item in
            DetailRowData(
                id: "row-\(index)",
                label: bundle.hourRowLabel(item.date, isFirst: index == 0),
                value: format(item.value),
                sub: sub?(item.date, item.value))
        }
    }

    static func hourBars(bundle: WeatherBundle,
                         series: [(date: Date, value: Double)],
                         format: (Double) -> String,
                         fraction: (Double) -> Double,
                         color: Color = AppTheme.accent) -> [DetailBarData] {
        series.enumerated().map { index, item in
            DetailBarData(
                id: "bar-\(index)",
                label: index == 0 ? "现在"
                    : APIDate.hourNumber(item.date, timeZone: bundle.timeZone),
                valueText: format(item.value),
                fraction: fraction(item.value),
                color: color)
        }
    }

    static func rangeFraction(_ series: [(date: Date, value: Double)])
        -> (Double) -> Double {
        let values = series.map(\.value)
        let low = values.min() ?? 0
        let span = max((values.max() ?? 1) - low, 0.001)
        return { ($0 - low) / span }
    }

    static func feels(bundle: WeatherBundle,
                      viewModel: WeatherViewModel) -> MetricSheetData {
        let current = bundle.main.current
        let series = bundle.hourlySeries(
            bundle.main.hourly?.apparentTemperature, limit: 24)
        let temps = bundle.hourlySeries(bundle.main.hourly?.temperature,
                                        limit: 24)
        let tempByDate = Dictionary(uniqueKeysWithValues:
            temps.map { ($0.date, $0.value) })
        return MetricSheetData(
            id: "feels", title: "体感温度", systemImage: "thermometer.medium",
            bigValue: Format.temp(current?.apparentTemperature),
            subtitle: WeatherWords.feels(current?.apparentTemperature),
            explanation: "体感温度综合气温、湿度与风速，实际温度 \(Format.temp(current?.temperature))。风大或潮湿时体感会与实际差得更多。",
            barsTitle: "未来 24 小时体感",
            bars: hourBars(bundle: bundle, series: series,
                           format: { Format.temp($0) },
                           fraction: rangeFraction(series),
                           color: CardTint.orange.accent),
            rowsTitle: "逐小时体感",
            rows: hourRows(bundle: bundle, series: series,
                           format: { Format.temp($0) },
                           sub: { date, _ in
                               tempByDate[date].map { "实际 \(Format.temp($0))" }
                           }),
            footerNote: "数据来源：\(bundle.dataSourceName)")
    }

    static func airSentence(_ air: AirQualityCurrent, aqi: Double) -> String {
        let pm = air.pm25.map { "PM2.5 \(Int($0.rounded())) µg/m³。" } ?? ""
        switch aqi {
        case ..<51: return "空气清新，适合户外活动。\(pm)"
        case ..<101: return "空气质量可接受，极少数敏感人群留意。\(pm)"
        case ..<151: return "敏感人群减少长时间户外活动。\(pm)"
        case ..<201: return "建议减少户外活动，外出注意防护。\(pm)"
        case ..<301: return "避免户外活动，外出佩戴口罩。\(pm)"
        default: return "空气污染严重，尽量留在室内。\(pm)"
        }
    }

    /// 空气详情：US AQI 数值与 US 等级词，污染物与逐日 US AQI（有才显示）。
    static func air(bundle: WeatherBundle) -> MetricSheetData {
        let air = bundle.airQuality
        let aqi = air?.usAQI
        var rows: [DetailRowData] = []
        func add(_ id: String, _ label: String, _ value: Double?,
                 unit: String = "µg/m³") {
            guard let value else { return }
            rows.append(DetailRowData(
                id: id, label: label,
                value: "\(Int(value.rounded())) \(unit)",
                systemImage: "aqi.medium"))
        }
        add("pm25", "PM2.5", air?.pm25)
        add("pm10", "PM10", air?.pm10)
        add("o3", "臭氧 O₃", air?.ozone)
        add("no2", "二氧化氮 NO₂", air?.nitrogenDioxide)
        add("so2", "二氧化硫 SO₂", air?.sulphurDioxide)
        add("co", "一氧化碳 CO", air?.carbonMonoxide)
        // 逐日 US AQI（数据源给了才有，缺的跳过不编造）
        var dailyBars: [DetailBarData] = []
        if let daily = bundle.main.daily, let values = daily.usAQI {
            for (index, key) in daily.time.enumerated() {
                guard let value = values[safe: index] ?? nil,
                      let date = APIDate.parse(key, timeZone: bundle.timeZone)
                else { continue }
                rows.append(DetailRowData(
                    id: "day-aqi-\(index)",
                    label: "\(APIDate.weekdayLabel(date, timeZone: bundle.timeZone, isToday: index == 0)) \(APIDate.dateLabel(date, timeZone: bundle.timeZone))",
                    value: "\(Int(value.rounded()))",
                    sub: "US AQI · \(Format.aqiLevel(value))",
                    systemImage: "calendar"))
                dailyBars.append(DetailBarData(
                    id: "day-bar-\(index)",
                    label: APIDate.weekdayLabel(date, timeZone: bundle.timeZone,
                                                isToday: index == 0),
                    valueText: "\(Int(value.rounded()))",
                    fraction: min(value / 300, 1),
                    color: AirQualityView.levelColor(value)))
            }
        }
        return MetricSheetData(
            id: "air", title: "空气质量", systemImage: "leaf.fill",
            bigValue: aqi.map { "\(Int($0.rounded()))" } ?? "—",
            bigUnit: "US AQI",
            subtitle: aqi.map { Format.aqiLevel($0) } ?? "暂无数据",
            explanation: aqi.map {
                airSentence(air ?? AirQualityCurrent(), aqi: $0)
                    + "数值与等级均为 US AQI 标准，模型估算，非中国监测站 AQI。"
            } ?? "暂无空气质量数据。",
            barsTitle: dailyBars.isEmpty ? nil : "逐日 US AQI",
            bars: dailyBars,
            rowsTitle: "污染物与逐日",
            rows: rows,
            footerNote: "US AQI 口径 · 数据来源：\(bundle.dataSourceName)")
    }

    static func precipWord(bundle: WeatherBundle,
                           outlook: RainOutlook?) -> String {
        guard let outlook else { return "暂无数据" }
        if outlook.isCurrentlyPrecipitating { return "正在\(outlook.kindText)" }
        if outlook.expectsRain { return "稍后有降水" }
        return "无雨"
    }

    static func precip(bundle: WeatherBundle,
                       viewModel: WeatherViewModel) -> MetricSheetData {
        let outlook = viewModel.rainOutlook(for: bundle)
        let hours = outlook?.hours ?? []
        let peak = max(hours.map(\.amount).max() ?? 0, 0.1)
        var explanation = outlook?.summary ?? "暂无降水数据。"
        if let minutely = bundle.minutePrecipitation,
           let description = minutely.description, !description.isEmpty {
            explanation += description
        }
        return MetricSheetData(
            id: "precip", title: "降水", systemImage: "cloud.rain.fill",
            bigValue: outlook.map {
                String(format: "%.1f", $0.totalAmount)
            } ?? "—",
            bigUnit: "mm",
            subtitle: "未来 24 小时累计 · \(precipWord(bundle: bundle, outlook: outlook))",
            explanation: explanation,
            barsTitle: "逐小时降水量",
            bars: hours.enumerated().map { index, hour in
                DetailBarData(
                    id: "bar-\(index)",
                    label: index == 0 ? "现在"
                        : APIDate.hourNumber(hour.date, timeZone: bundle.timeZone),
                    valueText: Format.mm(hour.amount),
                    fraction: hour.amount / peak)
            },
            rowsTitle: "逐小时降水",
            rows: hours.enumerated().map { index, hour in
                DetailRowData(
                    id: "row-\(index)",
                    label: bundle.hourRowLabel(hour.date, isFirst: index == 0),
                    value: Format.mm(hour.amount),
                    sub: "\(WeatherCodeInfo.text(hour.weatherCode)) · 概率 \(Format.percent(hour.probability))",
                    weatherCode: hour.weatherCode)
            },
            footerNote: "降水量为 mm 口径 · 数据来源：\(bundle.dataSourceName)")
    }

    static func wind(bundle: WeatherBundle) -> MetricSheetData {
        let current = bundle.main.current
        let series = bundle.hourlySeries(bundle.main.hourly?.windSpeed,
                                         limit: 24)
        let directions = bundle.hourlySeries(
            bundle.main.hourly?.windDirection, limit: 24)
        let gusts = bundle.hourlySeries(bundle.main.hourly?.windGusts,
                                        limit: 24)
        let dirByDate = Dictionary(uniqueKeysWithValues:
            directions.map { ($0.date, $0.value) })
        let gustByDate = Dictionary(uniqueKeysWithValues:
            gusts.map { ($0.date, $0.value) })
        let peak = max(series.map(\.value).max() ?? 0, 10)
        return MetricSheetData(
            id: "wind", title: "风速风向", systemImage: "wind",
            bigValue: current?.windSpeed.map { String(format: "%.1f", $0) }
                ?? "—",
            bigUnit: "km/h",
            subtitle: "\(Format.windDirection(current?.windDirection)) · \(Format.beaufortText(kmh: current?.windSpeed)) · 阵风 \(current?.windGusts.map { String(format: "%.1f km/h", $0) } ?? "—")",
            explanation: "风向指风的来向。阵风是短时最大风速，出行骑行注意横风。",
            barsTitle: "未来 24 小时风速",
            bars: hourBars(bundle: bundle, series: series,
                           format: { "\(Int($0.rounded()))" },
                           fraction: { $0 / peak },
                           color: CardTint.teal.accent),
            rowsTitle: "逐小时风",
            rows: hourRows(bundle: bundle, series: series,
                           format: { String(format: "%.1f km/h", $0) },
                           sub: { date, _ in
                               var parts: [String] = []
                               if let dir = dirByDate[date] {
                                   parts.append(Format.windDirection(dir))
                               }
                               if let gust = gustByDate[date] {
                                   parts.append("阵风 \(String(format: "%.1f", gust)) km/h")
                               }
                               return parts.isEmpty ? nil
                                   : parts.joined(separator: " · ")
                           }),
            footerNote: "数据来源：\(bundle.dataSourceName)")
    }

    static func cloud(bundle: WeatherBundle,
                      viewModel: WeatherViewModel) -> MetricSheetData {
        let current = bundle.main.current
        let cloud = current?.cloudCover
            ?? viewModel.currentHourlyValue(bundle.main.hourly?.cloudCover,
                                            for: bundle)
        let series = bundle.hourlySeries(bundle.main.hourly?.cloudCover,
                                         limit: 24)
        return MetricSheetData(
            id: "cloud", title: "云量", systemImage: "cloud.fill",
            bigValue: Format.percent(cloud),
            subtitle: WeatherWords.cloud(cloud),
            explanation: "云量是天空被云遮盖的比例。云量高时阳光弱、昼夜温差小。",
            barsTitle: "未来 24 小时云量",
            bars: hourBars(bundle: bundle, series: series,
                           format: { Format.percent($0) },
                           fraction: { $0 / 100 },
                           color: CardTint.grayBlue.accent),
            rowsTitle: "逐小时云量",
            rows: hourRows(bundle: bundle, series: series,
                           format: { Format.percent($0) },
                           sub: { _, value in WeatherWords.cloud(value) }),
            footerNote: "数据来源：\(bundle.dataSourceName)")
    }

    static func visibility(bundle: WeatherBundle,
                           viewModel: WeatherViewModel) -> MetricSheetData {
        let meters = viewModel.currentHourlyValue(
            bundle.main.hourly?.visibility, for: bundle)
        let km = meters.map { $0 / 1000 }
        let series = bundle.hourlySeries(bundle.main.hourly?.visibility,
                                         limit: 24)
            .map { (date: $0.date, value: $0.value / 1000) }
        let peak = max(series.map(\.value).max() ?? 0, 10)
        return MetricSheetData(
            id: "visibility", title: "能见度", systemImage: "eye.fill",
            bigValue: km.map { String(format: "%.1f", $0) } ?? "—",
            bigUnit: "km",
            subtitle: WeatherWords.visibility(km),
            explanation: "能见度受雾、降水与空气质量影响，低时出行注意减速开雾灯。",
            barsTitle: "未来 24 小时能见度",
            bars: hourBars(bundle: bundle, series: series,
                           format: { String(format: "%.0f", $0) },
                           fraction: { $0 / peak },
                           color: CardTint.green.accent),
            rowsTitle: "逐小时能见度",
            rows: hourRows(bundle: bundle, series: series,
                           format: { String(format: "%.1f km", $0) },
                           sub: { _, value in WeatherWords.visibility(value) }),
            footerNote: "数据来源：\(bundle.dataSourceName)")
    }

    static func pressure(bundle: WeatherBundle,
                         viewModel: WeatherViewModel) -> MetricSheetData {
        let pressure = bundle.main.current?.surfacePressure
            ?? viewModel.currentHourlyValue(
                bundle.main.hourly?.surfacePressure, for: bundle)
        let series = bundle.hourlySeries(
            bundle.main.hourly?.surfacePressure, limit: 24)
        return MetricSheetData(
            id: "pressure", title: "气压", systemImage: "gauge.medium",
            bigValue: pressure.map { "\(Int($0.rounded()))" } ?? "—",
            bigUnit: "hPa",
            subtitle: WeatherWords.pressure(pressure),
            explanation: "标准气压 1013 hPa。气压持续下降常预示天气转差，上升则趋于晴稳。",
            barsTitle: "未来 24 小时气压",
            bars: hourBars(bundle: bundle, series: series,
                           format: { "\(Int($0.rounded()))" },
                           fraction: rangeFraction(series),
                           color: CardTint.purple.accent),
            rowsTitle: "逐小时气压",
            rows: hourRows(bundle: bundle, series: series,
                           format: { "\(Int($0.rounded())) hPa" },
                           sub: { _, value in WeatherWords.pressure(value) }),
            footerNote: "数据来源：\(bundle.dataSourceName)")
    }

    static func uv(bundle: WeatherBundle,
                   viewModel: WeatherViewModel) -> MetricSheetData {
        let current = viewModel.currentUV(for: bundle)
        let uvMax = bundle.main.daily?.uvIndexMax?[safe: 0] ?? nil
        let series = bundle.hourlySeries(bundle.main.hourly?.uvIndex,
                                         limit: 24)
        let peak = max(series.map(\.value).max() ?? 0, 8)
        return MetricSheetData(
            id: "uv", title: "紫外线指数", systemImage: "sun.max.fill",
            bigValue: current.map { "\(Int($0.rounded()))" } ?? "—",
            subtitle: current.map { Format.uvLevel($0) } ?? "暂无数据",
            explanation: "今日最高 \(uvMax.map { "\(Int($0.rounded())) · \(Format.uvLevel($0))" } ?? "暂无")。指数高时正午前后注意防晒、戴帽子。",
            barsTitle: "未来 24 小时紫外线",
            bars: hourBars(bundle: bundle, series: series,
                           format: { "\(Int($0.rounded()))" },
                           fraction: { $0 / peak },
                           color: CardTint.yellow.accent),
            rowsTitle: "逐小时紫外线",
            rows: hourRows(bundle: bundle, series: series,
                           format: { "\(Int($0.rounded()))" },
                           sub: { _, value in Format.uvLevel(value) }),
            footerNote: "数据来源：\(bundle.dataSourceName)")
    }

    static func humidity(bundle: WeatherBundle,
                         viewModel: WeatherViewModel) -> MetricSheetData {
        let current = bundle.main.current?.humidity
        let dew = viewModel.currentHourlyValue(bundle.main.hourly?.dewPoint,
                                               for: bundle)
        let series = bundle.hourlySeries(bundle.main.hourly?.humidity,
                                         limit: 24)
        return MetricSheetData(
            id: "humidity", title: "湿度", systemImage: "humidity.fill",
            bigValue: Format.percent(current),
            subtitle: dew.map { "露点 \(Format.temp($0))" } ?? "相对湿度",
            explanation: "相对湿度高时体感更闷热、衣物不易干；露点越接近气温越容易起雾结露。",
            barsTitle: "未来 24 小时湿度",
            bars: hourBars(bundle: bundle, series: series,
                           format: { Format.percent($0) },
                           fraction: { $0 / 100 }),
            rowsTitle: "逐小时湿度",
            rows: hourRows(bundle: bundle, series: series,
                           format: { Format.percent($0) }),
            footerNote: "数据来源：\(bundle.dataSourceName)")
    }

    static func sun(bundle: WeatherBundle) -> MetricSheetData {
        let daily = bundle.main.daily
        let sunrise = (daily?.sunrise?[safe: 0] ?? nil)
            .flatMap { APIDate.parse($0, timeZone: bundle.timeZone) }
        let sunset = (daily?.sunset?[safe: 0] ?? nil)
            .flatMap { APIDate.parse($0, timeZone: bundle.timeZone) }
        let now = Date()
        let position = SolarPosition.position(
            date: now, latitude: bundle.place.latitude,
            longitude: bundle.place.longitude)
        var rows: [DetailRowData] = []
        if let sunrise, let sunset, sunset > sunrise {
            let noon = sunrise.addingTimeInterval(
                sunset.timeIntervalSince(sunrise) / 2)
            let minutes = Int(sunset.timeIntervalSince(sunrise) / 60)
            rows.append(DetailRowData(
                id: "sunrise", label: "日出",
                value: APIDate.timeLabel(sunrise, timeZone: bundle.timeZone),
                systemImage: "sunrise.fill"))
            rows.append(DetailRowData(
                id: "noon", label: "正午",
                value: APIDate.timeLabel(noon, timeZone: bundle.timeZone),
                systemImage: "sun.max.fill"))
            rows.append(DetailRowData(
                id: "sunset", label: "日落",
                value: APIDate.timeLabel(sunset, timeZone: bundle.timeZone),
                systemImage: "sunset.fill"))
            rows.append(DetailRowData(
                id: "daylight", label: "白昼时长",
                value: "\(minutes / 60) 小时 \(minutes % 60) 分",
                systemImage: "clock"))
            rows.append(DetailRowData(
                id: "altitude", label: "太阳高度",
                value: String(format: "%.1f°", position.altitude),
                systemImage: "arrow.up.right"))
            rows.append(DetailRowData(
                id: "azimuth", label: "太阳方位",
                value: "\(Int(position.azimuth.rounded()))° \(WeatherWords.compassPoint(position.azimuth))",
                systemImage: "safari"))
        }
        // 未来几天日出日落（有数据才列）
        if let daily {
            for (index, key) in daily.time.enumerated() where index > 0 {
                guard let date = APIDate.parse(key, timeZone: bundle.timeZone),
                      let rise = (daily.sunrise?[safe: index] ?? nil)
                          .flatMap({ APIDate.parse($0, timeZone: bundle.timeZone) }),
                      let set = (daily.sunset?[safe: index] ?? nil)
                          .flatMap({ APIDate.parse($0, timeZone: bundle.timeZone) })
                else { continue }
                rows.append(DetailRowData(
                    id: "day-sun-\(index)",
                    label: "\(APIDate.weekdayLabel(date, timeZone: bundle.timeZone, isToday: false)) \(APIDate.dateLabel(date, timeZone: bundle.timeZone))",
                    value: "\(APIDate.timeLabel(rise, timeZone: bundle.timeZone)) ~ \(APIDate.timeLabel(set, timeZone: bundle.timeZone))",
                    sub: "日出 ~ 日落",
                    systemImage: "calendar"))
            }
        }
        let isDaytime = sunrise != nil && sunset != nil
            && now >= sunrise! && now <= sunset!
        return MetricSheetData(
            id: "sun", title: "日出与光影", systemImage: "sun.max.fill",
            bigValue: APIDate.timeLabel(isDaytime ? sunset : sunrise,
                                        timeZone: bundle.timeZone),
            subtitle: isDaytime ? "日落" : "日出",
            explanation: "太阳高度 \(String(format: "%.1f", position.altitude))° · 方位 \(Int(position.azimuth.rounded()))° \(WeatherWords.compassPoint(position.azimuth))（按经纬度与时刻计算）。",
            rowsTitle: "日出日落详情",
            rows: rows,
            footerNote: "数据来源：\(bundle.dataSourceName)")
    }
}

// MARK: - 日详情（点逐日行进入）

/// 某一天详情：日期星期、状况、高低温、逐小时、详情双列。
/// 逐小时卡与每个详情小卡都可点进对应详情页。
struct DayDetailView: View {
    var bundle: WeatherBundle
    var index: Int
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isNightAppearance) private var isNight
    @State private var sheet: MetricSheetData?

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
                AnimatedWeatherBackground(
                    weatherCode: code, isDay: !isNight,
                    isHaze: index == 0 && bundle.isHaze)
            }
            .foregroundStyle(AppTheme.ink)
            .navigationTitle(titleText(date: date))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(AppTheme.secondaryInk)
                            .frame(width: 32, height: 32)
                            .background(AppTheme.mutedFill, in: Circle())
                    }
                    .accessibilityLabel("关闭")
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .metricSheet(item: $sheet, isNight: isNight)
    }

    private func titleText(date: Date?) -> String {
        guard let date else { return "日详情" }
        let weekday = APIDate.weekdayLabel(date, timeZone: bundle.timeZone,
                                           isToday: index == 0)
        return "\(APIDate.dateLabel(date, timeZone: bundle.timeZone)) \(weekday)"
    }

    private func header(date: Date?, code: Int?, low: Double?,
                        high: Double?) -> some View {
        VStack(spacing: 5) {
            Text(bundle.place.name)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(AppTheme.secondaryInk)
                .lineLimit(1)
            HStack(spacing: 10) {
                WeatherIcon(code: code, isDay: !isNight, size: 34,
                            onLightBackground: !isNight)
                Text(index == 0 && bundle.isHaze
                     ? "雾霾" : WeatherCodeInfo.text(code))
                    .font(.system(size: 30, weight: .semibold))
            }
            Text("最高\(Format.temp(high))  最低\(Format.temp(low))")
                .font(.system(size: 19, weight: .medium))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
        .padding(.top, 10)
    }

    /// 逐小时一排：点小时进该小时详情，点卡身进全天逐小时详情。
    private func hourlyStrip(_ hours: [HourItem]) -> some View {
        Card(title: "逐小时", systemImage: "clock",
             trailing: "详情",
             trailingAction: { sheet = dayHoursSheet(hours) }) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(hours) { hour in
                        VStack(spacing: 6) {
                            Text(APIDate.hourLabel(hour.date,
                                                   timeZone: bundle.timeZone))
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(AppTheme.secondaryInk)
                            WeatherIcon(code: hour.code, isDay: hour.isDay,
                                        size: 24,
                                        onLightBackground: !isNight)
                                .frame(height: 28)
                            Text((hour.precipAmount ?? 0) > 0
                                 ? Format.mm(hour.precipAmount ?? 0)
                                 : ((hour.precipProbability ?? 0) >= 20
                                    ? Format.percent(hour.precipProbability)
                                    : " "))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(AppTheme.accent)
                                .frame(height: 15)
                            Text(Format.temp(hour.temperature))
                                .font(.system(size: 16, weight: .semibold))
                                .monospacedDigit()
                        }
                        .frame(width: 54)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                        .highPriorityGesture(TapGesture().onEnded {
                            sheet = hourSheet(hour)
                        })
                        .accessibilityAddTraits(.isButton)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onTapGesture { sheet = dayHoursSheet(hours) }
    }

    private func dayHoursSheet(_ hours: [HourItem]) -> MetricSheetData {
        let temps = hours.compactMap(\.temperature)
        let low = temps.min() ?? 0
        let span = max((temps.max() ?? 1) - low, 1)
        return MetricSheetData(
            id: "day-hours-\(index)", title: "逐小时",
            systemImage: "clock",
            bigValue: "\(Format.temp(temps.min()))~\(Format.temp(temps.max()))",
            subtitle: "全天温度范围",
            barsTitle: "逐小时温度",
            bars: hours.enumerated().compactMap { offset, hour in
                hour.temperature.map { temp in
                    DetailBarData(
                        id: "bar-\(offset)",
                        label: APIDate.hourNumber(hour.date,
                                                  timeZone: bundle.timeZone),
                        valueText: Format.temp(temp),
                        fraction: (temp - low) / span,
                        color: DailyForecastView.tempColor(temp))
                }
            },
            rowsTitle: "逐小时详情",
            rows: hours.enumerated().map { offset, hour in
                DetailRowData(
                    id: "row-\(offset)",
                    label: APIDate.hourLabel(hour.date,
                                             timeZone: bundle.timeZone),
                    value: Format.temp(hour.temperature),
                    sub: WeatherCodeInfo.text(hour.code),
                    weatherCode: hour.code, isDay: hour.isDay)
            },
            footerNote: "数据来源：\(bundle.dataSourceName)")
    }

    private func hourSheet(_ hour: HourItem) -> MetricSheetData {
        var rows: [DetailRowData] = []
        func add(_ id: String, _ label: String, _ value: String?,
                 icon: String) {
            guard let value else { return }
            rows.append(DetailRowData(id: id, label: label, value: value,
                                      systemImage: icon))
        }
        add("feels", "体感温度", hour.apparent.map { Format.temp($0) },
            icon: "thermometer.medium")
        add("precip", "降水量", hour.precipAmount.map { Format.mm($0) },
            icon: "cloud.rain.fill")
        add("prob", "降水概率",
            hour.precipProbability.map { Format.percent($0) },
            icon: "drop.fill")
        add("wind", "风", hour.windSpeed.map {
            "\(Int($0.rounded())) km/h · \(Format.windDirection(hour.windDirection))"
        }, icon: "wind")
        add("humidity", "湿度", hour.humidity.map { Format.percent($0) },
            icon: "humidity.fill")
        add("cloud", "云量", hour.cloudCover.map { Format.percent($0) },
            icon: "cloud.fill")
        add("uv", "紫外线指数",
            hour.uv.map { "\(Int($0.rounded())) · \(Format.uvLevel($0))" },
            icon: "sun.max.fill")
        return MetricSheetData(
            id: "day-hour-\(hour.id)",
            title: APIDate.hourLabel(hour.date, timeZone: bundle.timeZone),
            systemImage: "clock",
            bigValue: Format.temp(hour.temperature),
            subtitle: WeatherCodeInfo.text(hour.code),
            rowsTitle: "该小时详情", rows: rows,
            footerNote: "数据来源：\(bundle.dataSourceName)")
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
                gridCell(DetailCell(
                    systemImage: "cloud.rain.fill", label: "降水",
                    value: hasPrecipAmount
                        ? String(format: "%.1f", precipTotal) : "—",
                    unit: "mm",
                    subValue: "概率 \(Format.percent(precipProb))",
                    footer: "已有时段累计", tint: .blue),
                    sheet: dayMetricSheet(
                        id: "precip", title: "降水", icon: "cloud.rain.fill",
                        big: hasPrecipAmount
                            ? String(format: "%.1f", precipTotal) : "—",
                        unit: "mm",
                        subtitle: "降水概率 \(Format.percent(precipProb))",
                        rows: hours.enumerated().map { offset, hour in
                            DetailRowData(
                                id: "row-\(offset)",
                                label: APIDate.hourLabel(
                                    hour.date, timeZone: bundle.timeZone),
                                value: Format.mm(hour.precipAmount),
                                sub: "概率 \(Format.percent(hour.precipProbability))",
                                weatherCode: hour.code, isDay: hour.isDay)
                        }))
            }
            if let windMax {
                gridCell(DetailCell(
                    systemImage: "wind", label: "风速风向",
                    value: "\(Int(windMax.rounded()))", unit: "km/h",
                    subValue: "\(Format.windDirection(windDirection)) · \(Format.beaufortText(kmh: windMax))",
                    footer: "全天最大风速", tint: .teal),
                    sheet: dayMetricSheet(
                        id: "wind", title: "风速风向", icon: "wind",
                        big: "\(Int(windMax.rounded()))", unit: "km/h",
                        subtitle: "\(Format.windDirection(windDirection)) · 全天最大",
                        rows: hours.enumerated().compactMap { offset, hour in
                            hour.windSpeed.map { speed in
                                DetailRowData(
                                    id: "row-\(offset)",
                                    label: APIDate.hourLabel(
                                        hour.date, timeZone: bundle.timeZone),
                                    value: String(format: "%.1f km/h", speed),
                                    sub: Format.windDirection(hour.windDirection))
                            }
                        }))
            }
            if !humidities.isEmpty {
                let average = humidities.reduce(0, +) / Double(humidities.count)
                gridCell(DetailCell(
                    systemImage: "humidity.fill", label: "湿度",
                    value: Format.percent(average),
                    subValue: "全天平均",
                    footer: "\(Format.percent(humidities.min()))~\(Format.percent(humidities.max()))",
                    tint: .blue),
                    sheet: dayMetricSheet(
                        id: "humidity", title: "湿度", icon: "humidity.fill",
                        big: Format.percent(average), unit: nil,
                        subtitle: "全天平均",
                        rows: hours.enumerated().compactMap { offset, hour in
                            hour.humidity.map { value in
                                DetailRowData(
                                    id: "row-\(offset)",
                                    label: APIDate.hourLabel(
                                        hour.date, timeZone: bundle.timeZone),
                                    value: Format.percent(value))
                            }
                        }))
            }
            if let uvMax {
                gridCell(DetailCell(
                    systemImage: "sun.max.fill", label: "紫外线指数",
                    value: "\(Int(uvMax.rounded()))",
                    subValue: Format.uvLevel(uvMax),
                    footer: "全天最高", tint: .yellow),
                    sheet: dayMetricSheet(
                        id: "uv", title: "紫外线指数", icon: "sun.max.fill",
                        big: "\(Int(uvMax.rounded()))", unit: nil,
                        subtitle: "全天最高 · \(Format.uvLevel(uvMax))",
                        rows: hours.enumerated().compactMap { offset, hour in
                            hour.uv.map { value in
                                DetailRowData(
                                    id: "row-\(offset)",
                                    label: APIDate.hourLabel(
                                        hour.date, timeZone: bundle.timeZone),
                                    value: "\(Int(value.rounded()))",
                                    sub: Format.uvLevel(value))
                            }
                        }))
            }
            if sunrise != nil || sunset != nil {
                gridCell(DetailCell(
                    systemImage: "sunrise.fill", label: "日出日落",
                    value: APIDate.timeLabel(sunrise, timeZone: bundle.timeZone),
                    subValue: "日落 \(APIDate.timeLabel(sunset, timeZone: bundle.timeZone))",
                    footer: "日出时间", tint: .orange),
                    sheet: dayMetricSheet(
                        id: "sun", title: "日出日落", icon: "sunrise.fill",
                        big: APIDate.timeLabel(sunrise, timeZone: bundle.timeZone),
                        unit: nil, subtitle: "日出",
                        rows: [
                            DetailRowData(
                                id: "sunrise", label: "日出",
                                value: APIDate.timeLabel(
                                    sunrise, timeZone: bundle.timeZone),
                                systemImage: "sunrise.fill"),
                            DetailRowData(
                                id: "sunset", label: "日落",
                                value: APIDate.timeLabel(
                                    sunset, timeZone: bundle.timeZone),
                                systemImage: "sunset.fill")
                        ]))
            }
            if !apparents.isEmpty {
                gridCell(DetailCell(
                    systemImage: "thermometer.medium", label: "体感温度",
                    value: "\(Format.temp(apparents.min()))~\(Format.temp(apparents.max()))",
                    subValue: "全天体感范围",
                    footer: "逐小时体感", tint: .orange),
                    sheet: dayMetricSheet(
                        id: "feels", title: "体感温度",
                        icon: "thermometer.medium",
                        big: "\(Format.temp(apparents.min()))~\(Format.temp(apparents.max()))",
                        unit: nil, subtitle: "全天体感范围",
                        rows: hours.enumerated().compactMap { offset, hour in
                            hour.apparent.map { value in
                                DetailRowData(
                                    id: "row-\(offset)",
                                    label: APIDate.hourLabel(
                                        hour.date, timeZone: bundle.timeZone),
                                    value: Format.temp(value),
                                    sub: "实际 \(Format.temp(hour.temperature))")
                            }
                        }))
            }
            if let aqi = index == 0 ? bundle.airQuality?.usAQI
                : (daily?.usAQI?[safe: index] ?? nil) {
                gridCell(DetailCell(
                    systemImage: "leaf.fill", label: "空气质量",
                    value: "\(Int(aqi.rounded()))", unit: "US AQI",
                    subValue: Format.aqiLevel(aqi),
                    footer: "US AQI 标准", tint: .green),
                    sheet: index == 0
                        ? MetricSheetBuilder.air(bundle: bundle)
                        : MetricSheetData(
                            id: "day-aqi-\(index)", title: "空气质量",
                            systemImage: "leaf.fill",
                            bigValue: "\(Int(aqi.rounded()))",
                            bigUnit: "US AQI",
                            subtitle: Format.aqiLevel(aqi),
                            explanation: "该日 US AQI 预报，数值与等级均为 US AQI 标准，非中国监测站 AQI。",
                            rowsTitle: "详情",
                            rows: [DetailRowData(
                                id: "aqi", label: "US AQI",
                                value: "\(Int(aqi.rounded())) · \(Format.aqiLevel(aqi))",
                                systemImage: "leaf.fill")],
                            footerNote: "US AQI 口径 · 数据来源：\(bundle.dataSourceName)"))
            }
            if !clouds.isEmpty {
                let average = clouds.reduce(0, +) / Double(clouds.count)
                gridCell(DetailCell(
                    systemImage: "cloud.fill", label: "云量",
                    value: Format.percent(average),
                    subValue: WeatherWords.cloud(average),
                    footer: "全天平均", tint: .grayBlue),
                    sheet: dayMetricSheet(
                        id: "cloud", title: "云量", icon: "cloud.fill",
                        big: Format.percent(average), unit: nil,
                        subtitle: "全天平均 · \(WeatherWords.cloud(average))",
                        rows: hours.enumerated().compactMap { offset, hour in
                            hour.cloudCover.map { value in
                                DetailRowData(
                                    id: "row-\(offset)",
                                    label: APIDate.hourLabel(
                                        hour.date, timeZone: bundle.timeZone),
                                    value: Format.percent(value),
                                    sub: WeatherWords.cloud(value))
                            }
                        }))
            }
        }
    }

    private func gridCell(_ content: DetailCell,
                          sheet data: MetricSheetData) -> some View {
        Button { sheet = data } label: { content }
            .buttonStyle(.plain)
    }

    private func dayMetricSheet(id: String, title: String, icon: String,
                                big: String, unit: String?,
                                subtitle: String,
                                rows: [DetailRowData]) -> MetricSheetData {
        MetricSheetData(id: "day-\(index)-\(id)", title: title,
                        systemImage: icon, bigValue: big, bigUnit: unit,
                        subtitle: subtitle, rowsTitle: "逐小时详情",
                        rows: rows,
                        footerNote: "数据来源：\(bundle.dataSourceName)")
    }

    /// 该日期逐小时数据：按日期字符串前缀匹配（当地墙钟时间）。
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
