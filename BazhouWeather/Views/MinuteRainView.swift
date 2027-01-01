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
            if let minutely, minutely.hasBucketPrecipitation {
                // 未来 2 小时真有降水才画分钟图（照晚霞），
                // 不再叠 24 小时逐小时柱，跨度不再是 4/6 小时一格。
                twoHourCard(minutely)
            } else if let outlook, outlook.expectsRainWithinTwoHours {
                // 无分钟级降水、但当前/近 2 小时逐小时确有降水时，
                // 用逐小时量折算未来 2 小时；绝不再出现长跨度逐小时柱。
                twoHourCard(Self.twoHourFromHourly(outlook))
            }
            // 无降雨时整卡不显示，首页直接显示逐小时预报，
            // 不再摆「未来 2 小时无明显降雨」的空图。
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

    // MARK: 未来 2 小时分钟降水（晚霞式）

    /// 照晚霞：一句「约 10 分钟后开始降雨，40 分钟后渐停」+ 右 chevron，
    /// 下方 2 小时细柱图，右侧大/中/小刻度，轴「现在/1 小时后/2 小时后」。
    /// 强度用小中大表示，不标 mm。
    private func twoHourCard(_ data: MinutePrecipitation) -> some View {
        Card(tint: .blue) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(twoHourHeadline(data))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.tertiaryInk)
            }
            twoHourChart(data)
            HStack(spacing: 0) {
                Text("现在").frame(maxWidth: .infinity, alignment: .leading)
                Text("1 小时后").frame(maxWidth: .infinity, alignment: .center)
                Text("2 小时后").frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.system(size: 13))
            .foregroundStyle(AppTheme.secondaryInk)
            .padding(.trailing, 26)
        }
    }

    private func twoHourHeadline(_ data: MinutePrecipitation) -> String {
        let wet = data.buckets.map { $0 >= MinutePrecipitation.wetThreshold }
        guard let first = wet.firstIndex(of: true) else {
            return "未来 2 小时无明显\(kind)"
        }
        // 连续段结束档（允许中间一档短暂间断不算停）。
        var last = first
        var gap = 0
        for index in first..<wet.count {
            if wet[index] {
                last = index
                gap = 0
            } else {
                gap += 1
                if gap >= 2 { break }
            }
        }
        let stopMinute = (last + 1) * 5
        if first == 0 {
            return last >= wet.count - 1
                ? "正在\(kind)，2 小时内持续"
                : "正在\(kind)，约 \(stopMinute) 分钟后渐停"
        }
        return last >= wet.count - 1
            ? "约 \(first * 5) 分钟后开始\(kind)，2 小时内持续"
            : "约 \(first * 5) 分钟后开始\(kind)，\(stopMinute) 分钟后渐停"
    }

    /// 24 档细柱（每档 5 分钟）：柱高按强度开方缩放，
    /// 虚线网格对小（<2.5 mm/h）/中（2.5~8）/大（>8）三档。
    private func twoHourChart(_ data: MinutePrecipitation) -> some View {
        let chartHeight: CGFloat = 92
        return HStack(alignment: .top, spacing: 4) {
            Canvas { context, size in
                let baseline = size.height - 1
                // 网格：大档线近顶、中档线居中、底线为小档下限。
                for fraction in [0.894, 0.5] {
                    let y = baseline - CGFloat(fraction) * (chartHeight - 8)
                    var line = Path()
                    line.move(to: CGPoint(x: 0, y: y))
                    line.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(line,
                                   with: .color(AppTheme.secondaryInk.opacity(0.25)),
                                   style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                var base = Path()
                base.move(to: CGPoint(x: 0, y: baseline))
                base.addLine(to: CGPoint(x: size.width, y: baseline))
                context.stroke(base,
                               with: .color(AppTheme.secondaryInk.opacity(0.35)),
                               lineWidth: 1)
                let count = max(data.buckets.count, 1)
                let colW = size.width / CGFloat(count)
                for (index, value) in data.buckets.enumerated() {
                    guard value >= 0.05 else { continue }
                    let fraction = sqrt(min(value, 10) / 10)
                    let h = max(3, CGFloat(fraction) * (chartHeight - 8))
                    let cx = colW * (CGFloat(index) + 0.5)
                    let bar = Path(roundedRect: CGRect(
                        x: cx - 1.6, y: baseline - h, width: 3.2, height: h),
                        cornerRadius: 1.6)
                    context.fill(bar, with: .linearGradient(
                        Gradient(colors: [Color(red: 0.45, green: 0.66, blue: 0.85),
                                          Color(red: 0.30, green: 0.52, blue: 0.78)]),
                        startPoint: CGPoint(x: cx, y: baseline - h),
                        endPoint: CGPoint(x: cx, y: baseline)))
                }
            }
            .frame(height: chartHeight)
            .clipped()
            ZStack(alignment: .topTrailing) {
                Text("大").offset(y: 0)
                Text("中").offset(y: chartHeight * 0.42)
                Text("小").offset(y: chartHeight - 18)
            }
            .font(.system(size: 13))
            .foregroundStyle(AppTheme.secondaryInk)
            .frame(width: 22, height: chartHeight, alignment: .topTrailing)
        }
    }

    /// 无分钟数据时把未来 2 小时逐小时量折成 24 档（每档 5 分钟），
    /// 首页跨度恒为 2 小时。
    private static func twoHourFromHourly(_ outlook: RainOutlook) -> MinutePrecipitation {
        let hours = outlook.hours
        let now = Date()
        var buckets = (0..<24).map { index -> Double in
            // 按真实时刻落到对应整点时段：未来 2 小时可能跨到第三个整点，
            // 不能只取前两个小时，否则判定有雨、图却还是空的。
            let bucketDate = now.addingTimeInterval(TimeInterval(index * 5 * 60))
            guard let hour = hours.last(where: { $0.date <= bucketDate })
                    ?? hours.first else { return 0 }
            // 毛毛雨可能只有降水代码、量为 0，也要画得出柱，
            // 不能标题说有雨、图却是空的。
            if hour.amount <= 0,
               WeatherSceneResolver.isPrecipitation(hour.weatherCode) {
                return MinutePrecipitation.wetThreshold
            }
            return hour.amount
        }
        if outlook.isCurrentlyPrecipitating, !buckets.isEmpty {
            buckets[0] = max(buckets[0], outlook.currentAmount,
                             MinutePrecipitation.wetThreshold)
        }
        return MinutePrecipitation(buckets: buckets, probability: [],
                                   description: nil)
    }

    // MARK: 降雨/降雪预报（无分钟数据时逐小时）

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
                // Canvas 固定底线绘柱：柱底恒在 plotHeight，不穿底；整体裁剪。
                Canvas { context, size in
                    let baseline = size.height
                    let topPad = size.height - barMaxHeight
                    let count = max(hours.count, 1)
                    let colW = size.width / CGFloat(count)
                    // 网格线：半档/满档（0 刻度不画，底线即 0）。
                    for value in [ceiling / 2, ceiling] {
                        let y = baseline - CGFloat(value / ceiling) * barMaxHeight
                        var line = Path()
                        line.move(to: CGPoint(x: 0, y: y))
                        line.addLine(to: CGPoint(x: size.width, y: y))
                        context.stroke(line, with: .color(AppTheme.secondaryInk.opacity(0.18)), lineWidth: 1)
                    }
                    for (index, hour) in hours.enumerated() {
                        let cx = colW * (CGFloat(index) + 0.5)
                        let track = Path(roundedRect: CGRect(x: cx - 4, y: topPad, width: 8, height: barMaxHeight), cornerRadius: 4.5)
                        context.fill(track, with: .color(AppTheme.mutedFill))
                        let h = hour.amount > 0 ? max(6, CGFloat(hour.amount / ceiling) * barMaxHeight) : 0
                        if h > 0 {
                            let bar = Path(roundedRect: CGRect(x: cx - 4, y: baseline - h, width: 8, height: h), cornerRadius: 3)
                            context.fill(bar, with: .linearGradient(
                                Gradient(colors: [Color(red: 0.30, green: 0.62, blue: 0.90),
                                                  Color(red: 0.15, green: 0.50, blue: 0.95)]),
                                startPoint: CGPoint(x: cx, y: baseline),
                                endPoint: CGPoint(x: cx, y: baseline - h)))
                        }
                        if index == peakIndex {
                            let label = Text(Format.mm(hour.amount))
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .foregroundStyle(AppTheme.secondaryInk)
                            let resolved = context.resolve(label)
                            let labelSize = resolved.measure(in: CGSize(width: 80, height: 20))
                            // 标签完整夹在画布内，不截断。
                            let lx = min(max(cx, labelSize.width / 2 + 1), size.width - labelSize.width / 2 - 1)
                            let ly = max(labelSize.height / 2, baseline - h - 3 - labelSize.height / 2)
                            context.draw(resolved, at: CGPoint(x: lx, y: ly), anchor: .center)
                        }
                    }
                }
                .frame(height: plotHeight)
                .clipped()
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
            // Y 轴刻度：满档/半档，0 不标。
            ZStack(alignment: .topTrailing) {
                Text(axisText(ceiling)).offset(y: 11)
                Text(axisText(ceiling / 2)).offset(y: 63)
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

}
