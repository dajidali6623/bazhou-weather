import SwiftUI

/// 降雨/降雪预报卡（参考天迹）：标题「降雪预报」+ 右侧「累计 6.7 mm」，
/// 一句话「19时起有雪 · 2时最强 · 10时前停」，下方逐小时降水量柱。
/// 逐小时降水量柱只画这一处，24 小时预报卡只留温度曲线，避免重复。
/// 配了彩云 Token 且拿到 minutely 数据时，分钟级降水图附在卡内下半部分。
struct MinuteRainView: View {
    var outlook: RainOutlook?
    var minutely: MinutePrecipitation?
    var timeZone: TimeZone
    @Environment(\.isNightAppearance) private var isNight
    @State private var sheet: MetricSheetData?

    private var isSnow: Bool { outlook?.isSnow ?? false }
    private var kind: String { isSnow ? "降雪" : "降雨" }
    /// 「雪」/「雨」单字，拼「19时起有雪」用。
    private var noun: String { isSnow ? "雪" : "雨" }

    /// 彩云分钟图是否值得附上：有降水才附；
    /// 正在下毛毛雨但分钟量低于门槛时分钟图会说「无明显降雨」，
    /// 与当前状况矛盾，这时只显示逐小时预报部分。
    private var showsMinutely: Bool {
        guard let minutely, minutely.hasPrecipitation else { return false }
        return !(outlook?.isCurrentlyPrecipitating == true
                 && !minutely.hasPrecipitation)
    }

    var body: some View {
        Group {
            if let outlook {
                forecastCard(outlook)
            } else if let minutely, showsMinutely {
                // 无逐小时数据时退回纯分钟级卡。
                Card(title: "分钟级降水",
                     systemImage: isSnow ? "cloud.snow.fill" : "cloud.rain.fill",
                     trailing: "详情",
                     trailingAction: { openDetail() },
                     tint: .blue) {
                    minuteSection(minutely)
                }
            }
        }
        // 整卡任意处可点进降水详情（数据/口径与原来一致，只换界面）。
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onTapGesture { openDetail() }
        .accessibilityAddTraits(.isButton)
        .metricSheet(item: $sheet, isNight: isNight)
    }

    private func openDetail() {
        let hours = outlook?.hours ?? []
        let peak = max(hours.map(\.amount).max() ?? 0, 0.1)
        var rows = hours.enumerated().map { index, hour in
            DetailRowData(
                id: "row-\(index)",
                label: index == 0 ? "现在" : hourText(hour.date),
                value: Format.mm(hour.amount),
                sub: "\(WeatherCodeInfo.text(hour.weatherCode)) · 概率 \(Format.percent(hour.probability))",
                weatherCode: hour.weatherCode)
        }
        if let minutely, showsMinutely {
            rows.append(DetailRowData(
                id: "minutely", label: "分钟级降水",
                value: minutely.headline(kind: kind),
                sub: minutely.description,
                systemImage: "cloud.rain.fill"))
        }
        sheet = MetricSheetData(
            id: "minute-rain", title: "\(kind)预报",
            systemImage: isSnow ? "snowflake" : "cloud.rain.fill",
            bigValue: outlook.map { String(format: "%.1f", $0.totalAmount) }
                ?? "—",
            bigUnit: "mm",
            subtitle: "未来 24 小时累计",
            explanation: outlook.map { headline($0) },
            barsTitle: "逐小时降水量",
            bars: hours.enumerated().map { index, hour in
                DetailBarData(
                    id: "bar-\(index)",
                    label: index == 0 ? "现在" : hourText(hour.date),
                    valueText: Format.mm(hour.amount),
                    fraction: hour.amount / peak)
            },
            rowsTitle: "逐小时降水",
            rows: rows,
            footerNote: "降水量为 mm 口径")
    }

    // MARK: 降雨/降雪预报（天迹式）

    private func forecastCard(_ outlook: RainOutlook) -> some View {
        Card(title: "\(kind)预报",
             systemImage: isSnow ? "snowflake" : "cloud.rain.fill",
             trailing: cumulativeText(outlook),
             tint: .blue) {
            Text(headline(outlook))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppTheme.accent)
                .fixedSize(horizontal: false, vertical: true)

            hourlyBars(outlook)

            if let minutely, showsMinutely {
                Divider().overlay(AppTheme.hairline)
                minuteSection(minutely)
            }
        }
    }

    /// 标题右侧累计量，如「累计 6.7 mm」；微量不写成 0mm。
    private func cumulativeText(_ outlook: RainOutlook) -> String {
        let total = outlook.totalAmount
        if total <= 0 { return "累计微量" }
        if total < 0.1 { return "累计 <0.1 mm" }
        return "累计 \(String(format: "%.1f", total)) mm"
    }

    /// 一句话：开始 · 最强 · 停止，如「19时起有雪 · 2时最强 · 10时前停」。
    /// 按下标算连续降水段：正在下时当前小时必算湿，停止时刻取降水段结束的
    /// 下一小时，且不早于最强小时之后，避免出现「正在下却 15 时前停」。
    private func headline(_ outlook: RainOutlook) -> String {
        let hours = outlook.hours
        let wetFlags = hours.indices.map { index in
            isWet(hours[index], index: index, outlook: outlook)
        }
        guard let firstIndex = wetFlags.firstIndex(of: true) else {
            return "未来 24 小时预计无明显\(kind)"
        }
        // 连续降水段：从首个湿小时起，中间允许 1 小时空档（毛毛雨时断时续）。
        var segmentEnd = firstIndex
        var gap = 0
        for index in (firstIndex + 1)..<hours.count {
            if wetFlags[index] {
                segmentEnd = index
                gap = 0
            } else {
                gap += 1
                if gap > 1 { break }
            }
        }
        var parts: [String] = []
        if outlook.isCurrentlyPrecipitating {
            parts.append("正在\(kind)")
        } else {
            parts.append("\(hourText(hours[firstIndex].date))起有\(noun)")
        }
        // 最强小时：降水段内量最大者；量全为微量时看概率。
        let segment = Array(hours[firstIndex...segmentEnd])
        let strongestOffset = segment.indices.max {
            (segment[$0].amount, segment[$0].probability)
                < (segment[$1].amount, segment[$1].probability)
        } ?? 0
        let strongestIndex = firstIndex + strongestOffset
        if segment.count > 1 {
            parts.append("\(hourText(hours[strongestIndex].date))最强")
        }
        let stopIndex = max(segmentEnd, strongestIndex) + 1
        if stopIndex < hours.count {
            parts.append("\(hourText(hours[stopIndex].date))前停")
        } else {
            parts.append("24 小时后仍有\(noun)")
        }
        return parts.joined(separator: " · ")
    }

    private func hourText(_ date: Date) -> String {
        var calendar = Calendar.current
        calendar.timeZone = timeZone
        return "\(calendar.component(.hour, from: date))时"
    }

    /// 逐小时降水量柱：自绘等分列（不用 Chart annotation，避免数字与柱子错位）。
    /// 柱高=降水量 mm（按峰值取整档刻度），只在峰值柱顶标一个 mm 数字；
    /// 峰值不足 0.1mm（微量）时不标，累计量在标题右侧已说明，
    /// 免得一排「<0.1mm」挤在一起重叠。
    /// 时间轴每 6 小时一个时刻（现在/22时/4时/10时），与柱子同一等分列。
    private func hourlyBars(_ outlook: RainOutlook) -> some View {
        let hours = outlook.hours
        let peakAmount = hours.map(\.amount).max() ?? 0
        let peakIndex: Int? = peakAmount >= 0.1
            ? hours.indices.max { hours[$0].amount < hours[$1].amount }
            : nil
        let ceiling = Format.precipitationCeiling(maxAmount: peakAmount)
        let barMaxHeight: CGFloat = 104
        let plotHeight: CGFloat = 122 // 柱高 104 + 数字标注区 18
        return HStack(alignment: .top, spacing: 4) {
            VStack(spacing: 2) {
                ZStack(alignment: .bottomLeading) {
                    // 0 / 半档 / 满档 mm 网格线，与柱高同一刻度。
                    ForEach([0.0, ceiling / 2, ceiling], id: \.self) { value in
                        Rectangle()
                            .fill(AppTheme.secondaryInk.opacity(0.18))
                            .frame(height: 1)
                            .offset(y: -CGFloat(value / ceiling) * barMaxHeight)
                    }
                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(Array(hours.enumerated()), id: \.offset) { index, hour in
                            let wet = isWet(hour, index: index, outlook: outlook)
                            // 微量也画矮柱（最低 16pt、宽 8pt），不再是圆点；
                            // 干小时不画填充，避免底部一条虚线。
                            // 量为 0 不画假柱（概率高≠下了）；微量最低 6pt。
                            let barHeight = hour.amount > 0
                                ? max(6, CGFloat(hour.amount / ceiling) * barMaxHeight)
                                : 0
                            ZStack(alignment: .bottom) {
                                // 淡色轨道衬底，柱子更醒目、列宽更清楚。
                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                    .fill(AppTheme.mutedFill)
                                    .frame(width: 8, height: barMaxHeight)
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(LinearGradient(
                                        colors: [Color(red: 0.30, green: 0.62, blue: 0.90),
                                                 Color(red: 0.15, green: 0.50, blue: 0.95)],
                                        startPoint: .bottom, endPoint: .top))
                                    .frame(width: 8, height: barHeight)
                                // 只标峰值柱：overlay 贴柱顶上方，
                                // 不参与列宽计算，免得把整卡撑出屏幕边；
                                // 峰值在首尾列时往里挪，不贴边溢出。
                                if index == peakIndex {
                                    Color.clear
                                        .overlay(alignment: .bottom) {
                                            Text(Format.mm(hour.amount))
                                                .font(.system(size: 11, weight: .semibold)
                                                    .monospacedDigit())
                                                .foregroundStyle(AppTheme.secondaryInk)
                                                .lineLimit(1)
                                                .fixedSize()
                                                .offset(x: index <= 1 ? 14
                                                        : (index >= hours.count - 2 ? -14 : 0),
                                                        y: -(barHeight + 3))
                                        }
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: plotHeight)
                        }
                    }
                }
                .frame(height: plotHeight)
                // 时间轴：与柱子同一等分列，每 6 小时标一个时刻居中对齐。
                HStack(spacing: 0) {
                    ForEach(Array(hours.enumerated()), id: \.offset) { index, hour in
                        Group {
                            if index % 6 == 0 {
                                Color.clear
                                    .overlay {
                                        Text(index == 0 ? "现在" : hourText(hour.date))
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(AppTheme.secondaryInk)
                                            .monospacedDigit()
                                            .lineLimit(1)
                                            .fixedSize()
                                            .offset(x: index == 0 ? 8
                                                    : (index == hours.count - 1 ? -8 : 0))
                                    }
                            } else {
                                Color.clear
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 16)
                    }
                }
            }
            // Y 轴刻度：与网格线同高对齐（满档/半档/0）。
            ZStack(alignment: .topTrailing) {
                Text(axisText(ceiling)).offset(y: 11)
                Text(axisText(ceiling / 2)).offset(y: 63)
                Text("0").offset(y: 115)
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(AppTheme.secondaryInk)
            .monospacedDigit()
            .frame(width: 34, height: plotHeight, alignment: .topTrailing)
        }
        .padding(.horizontal, 2)
    }

    private func isWet(_ hour: RainOutlook.Hour, index: Int,
                       outlook: RainOutlook) -> Bool {
        hour.amount > 0 || hour.probability >= 30
            || WeatherSceneResolver.isPrecipitation(hour.weatherCode)
            || (index == 0 && outlook.isCurrentlyPrecipitating)
    }

    /// Y 轴刻度数字（单位 mm 在标题累计里已标明，轴上只留数字更干净）。
    private func axisText(_ value: Double) -> String {
        value == value.rounded()
            ? "\(Int(value))"
            : String(format: "%.1f", value)
    }

    // MARK: 分钟级降水（彩云，附在卡内下半部分）

    @ViewBuilder
    private func minuteSection(_ data: MinutePrecipitation) -> some View {
        Text("分钟级降水 · \(data.headline(kind: kind))")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(AppTheme.accent)
            .fixedSize(horizontal: false, vertical: true)

        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("每 5 分钟雷达预报")
                .font(.caption)
                .foregroundStyle(AppTheme.secondaryInk)
            Spacer(minLength: 0)
            if data.peak > 0 {
                Text("峰值 \(peakText(data.peak)) mm/h")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .glassCapsule()
                    .fixedSize()
            }
        }

        minuteBars(data)

        // 时间轴：现在 / +30 / +60 / +90 / +120 分，与 24 档柱对齐
        HStack(spacing: 0) {
            axisLabel("现在", alignment: .leading)
            axisLabel("+30 分")
            axisLabel("+60 分")
            axisLabel("+90 分")
            axisLabel("+120 分", alignment: .trailing)
        }

        HStack(spacing: 14) {
            legend(color: Self.lightColor, text: isSnow ? "微雪" : "微雨")
            legend(color: Self.midColor, text: isSnow ? "小雪" : "小雨")
            legend(color: Self.heavyColor, text: isSnow ? "中到大雪" : "中到大雨")
            Spacer(minLength: 0)
            if let percent = data.maxProbabilityPercent {
                Text("最高概率 \(Format.percent(percent))")
                    .font(.caption2)
                    .foregroundStyle(AppTheme.tertiaryInk)
            }
        }

        if let description = data.description {
            Text(description)
                .font(.caption2)
                .foregroundStyle(AppTheme.tertiaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 24 根圆头柱：柱高按强度开方缩放（小雨也看得见），按强度染色；
    /// 无降水档留一根极淡的矮柱占位，时间轴不断。
    private func minuteBars(_ data: MinutePrecipitation) -> some View {
        let scale = max(data.peak, 2.5)
        return HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(data.buckets.enumerated()), id: \.offset) { _, value in
                Capsule(style: .continuous)
                    .fill(barColor(value))
                    .frame(maxWidth: .infinity)
                    .frame(height: barHeight(value, scale: scale))
            }
        }
        .frame(height: 72, alignment: .bottom)
    }

    private func barHeight(_ value: Double, scale: Double) -> CGFloat {
        guard value >= MinutePrecipitation.wetThreshold else { return 5 }
        return 12 + 60 * CGFloat(sqrt(min(value / scale, 1)))
    }

    // 强度染色（mm/h）：微 <1 青绿、小 1~2.5 浅蓝、中到大 ≥2.5 深蓝。
    private static let lightColor = Color(red: 0.45, green: 0.78, blue: 0.72)
    private static let midColor = Color(red: 0.55, green: 0.80, blue: 0.98)
    private static let heavyColor = Color(red: 0.35, green: 0.68, blue: 1.0)

    private func barColor(_ value: Double) -> Color {
        if value < MinutePrecipitation.wetThreshold {
            return AppTheme.paleBlue
        } else if value < 1 {
            return Self.lightColor
        } else if value < 2.5 {
            return Self.midColor
        }
        return Self.heavyColor
    }

    private func peakText(_ peak: Double) -> String {
        peak < 1 ? String(format: "%.2f", peak) : String(format: "%.1f", peak)
    }

    private func axisLabel(_ text: String,
                           alignment: Alignment = .center) -> some View {
        Text(text)
            .font(.caption2)
            .foregroundStyle(AppTheme.tertiaryInk)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: alignment)
    }

    private func legend(color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text)
                .font(.caption2)
                .foregroundStyle(AppTheme.secondaryInk)
        }
    }
}
