import Charts
import SwiftUI

private struct PrecipitationPoint: Identifiable {
    var id: Date { date }
    var date: Date
    var probability: Double
    /// 该小时降水量（mm），柱高与数字标注用这个。
    var amount: Double
    /// 该小时天气代码：毛毛雨等微量降水量可能为 0，仍要画矮柱。
    var weatherCode: Int?
    /// 当前正在降水（代码或降水量）时，首根柱也按微量降水画。
    var isCurrentPrecipitation: Bool = false

    var isWet: Bool {
        amount > 0 || isCurrentPrecipitation
            || WeatherSceneResolver.isPrecipitation(weatherCode)
    }
}

/// 24 小时预报：单线温度曲线 + 当前点标注，标题右侧区间摘要；
/// 下方保留逐小时降水量圆角柱（当前/未来为降水代码或降水量 >0 就显示，
/// 哪怕不足 0.1mm 也画矮柱，柱高=降水量 mm）。
struct HourlyChartView: View {
    var bundle: WeatherBundle
    @ObservedObject var viewModel: WeatherViewModel
    /// 手指按住/滑动选中的小时下标；默认 nil，只显示当前点小圆点。
    @State private var selectedIndex: Int?
    /// 选点气泡透明度：按住时显示，松手后淡出消失，不常驻界面。
    @State private var bubbleOpacity: Double = 0
    @State private var hideBubbleTask: Task<Void, Never>?

    var body: some View {
        let points = viewModel.hourlyPoints(for: bundle)
        let current = bundle.main.current
        let currentWet = WeatherSceneResolver.isPrecipitation(current?.weatherCode)
            || (current?.precipitation ?? 0) > 0
        let precipitation = viewModel.hourlyPrecipitation(for: bundle)
            .enumerated().map { index, item in
                PrecipitationPoint(date: item.date, probability: item.probability,
                                   amount: item.amount,
                                   weatherCode: points[safe: index]?.weatherCode,
                                   isCurrentPrecipitation: index == 0 && currentWet)
            }
        Card(title: "24 小时预报", systemImage: "clock",
             trailing: summaryText(points, precipitation: precipitation), tint: .indigo) {
            if points.isEmpty {
                Text("暂无逐小时数据").foregroundStyle(.secondary)
            } else {
                temperatureChart(points)
            }

            // 下拉刷新/切城市等数据更新后不自动显示气泡，清掉旧选中。
            // 只有手指触摸曲线时才由手势重新显示。
            Color.clear
                .frame(height: 0)
                .onChange(of: bundle.fetchedAt) { _, _ in
                    hideBubbleTask?.cancel()
                    hideBubbleTask = nil
                    bubbleOpacity = 0
                    selectedIndex = nil
                }

            if precipitation.contains(where: \.isWet) {
                Text("逐小时降水量")
                    .font(.subheadline.weight(.semibold))
                precipitationChart(precipitation)
            }
        }
    }

    /// 逐小时降水量柱：自绘等分列（不用 Chart annotation，避免数字与柱子错位）。
    /// 柱高=降水量 mm（按峰值取整档刻度），每列 mm 数字与柱子同列居中对齐柱顶。
    private func precipitationChart(_ precipitation: [PrecipitationPoint]) -> some View {
        let ceiling = Format.precipitationCeiling(
            maxAmount: precipitation.map(\.amount).max() ?? 0)
        let barMaxHeight: CGFloat = 118
        let plotHeight: CGFloat = 136 // 柱高 118 + 数字标注区 18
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
                        ForEach(Array(precipitation.enumerated()), id: \.offset) { index, item in
                            let barHeight = item.isWet ? max(8, CGFloat(item.amount / ceiling) * barMaxHeight) : 2
                            ZStack(alignment: .bottom) {
                                // 淡色轨道衬底，柱子更醒目、列宽更清楚。
                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                    .fill(AppTheme.accent.opacity(0.08))
                                    .frame(width: 9, height: barMaxHeight)
                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                    .fill(LinearGradient(
                                        colors: [Color(red: 0.35, green: 0.75, blue: 0.74),
                                                 Color(red: 0.20, green: 0.52, blue: 0.82)],
                                        startPoint: .bottom, endPoint: .top))
                                    .frame(width: 9, height: barHeight)
                                // 每 3 小时标降水量 mm：与柱子同列居中，紧贴柱顶上方。
                                if index % 3 == 0 {
                                    Text(amountLabel(item))
                                        .font(.system(size: 11, weight: .semibold)
                                            .monospacedDigit())
                                        .foregroundStyle(AppTheme.secondaryInk)
                                        .lineLimit(1)
                                        .fixedSize()
                                        .offset(y: -(barHeight + 3))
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
                    ForEach(Array(precipitation.enumerated()), id: \.offset) { index, item in
                        Group {
                            if index % 6 == 0 {
                                Text(APIDate.hourLabel(item.date,
                                                       timeZone: bundle.timeZone))
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(AppTheme.secondaryInk)
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .fixedSize()
                                    .offset(x: index == 0 ? 8
                                            : (index == precipitation.count - 1 ? -8 : 0))
                            } else {
                                Color.clear
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 16)
                    }
                }
            }
            // Y 轴刻度：与网格线同高对齐。
            ZStack(alignment: .topTrailing) {
                Text(Format.mm(ceiling)).offset(y: 11)
                Text(Format.mm(ceiling / 2)).offset(y: 70)
                Text("0mm").offset(y: 129)
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(AppTheme.secondaryInk)
            .monospacedDigit()
            .frame(width: 44, height: plotHeight, alignment: .topTrailing)
        }
    }

    /// 柱顶数字：微量降水也标清（0.03mm），
    /// 降水代码但量为 0 时标「<0.1mm」，不写成 0mm 误导。
    private func amountLabel(_ item: PrecipitationPoint) -> String {
        if item.amount <= 0, item.isWet { return "<0.1mm" }
        return Format.mm(item.amount)
    }

    /// 标题右侧摘要，如「5°~11° · 无雨雪」「3°~9° · 有雨」。
    private func summaryText(_ points: [HourlyPoint],
                             precipitation: [PrecipitationPoint]) -> String? {
        guard let low = points.map(\.temperature).min(),
              let high = points.map(\.temperature).max() else { return nil }
        let rainCodes: Set<Int> = [51, 53, 55, 56, 57, 61, 63, 65, 66, 67,
                                   80, 81, 82, 95, 96, 99]
        let snowCodes: Set<Int> = [71, 73, 75, 77, 85, 86]
        let codes = points.compactMap(\.weatherCode)
        let maxProbability = precipitation.map(\.probability).max() ?? 0
        let suffix: String
        if codes.contains(where: snowCodes.contains) {
            suffix = "有雪"
        } else if codes.contains(where: rainCodes.contains) || maxProbability >= 30 {
            suffix = "有雨"
        } else {
            suffix = "无雨雪"
        }
        return "\(Format.temp(low))~\(Format.temp(high)) · \(suffix)"
    }

    private func temperatureChart(_ points: [HourlyPoint]) -> some View {
        let temps = points.map(\.temperature)
        let low = (temps.min() ?? 0) - 2
        let high = (temps.max() ?? 10) + 2
        return VStack(spacing: 2) {
            iconStrip(points)
            temperatureCurve(points, low: low, high: high)
        }
    }

    /// 图标条：独立等分网格行，每 3 小时一格（共 8 格），格内图标+时刻居中。
    /// 不再用图表坐标定位，避免首格钳制/推开造成的错位重叠；
    /// 右侧留出与 Y 轴标签等宽的边距，使网格与绘图区左右对齐，
    /// 每格中心正对应其 3 小时时段在 24 小时时间轴上的位置。
    private func iconStrip(_ points: [HourlyPoint]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(stride(from: 0, to: points.count, by: 3)), id: \.self) { index in
                let point = points[index]
                VStack(spacing: 1) {
                    WeatherIcon(code: point.weatherCode,
                                isDay: point.isDay, size: 20)
                    Text(APIDate.hourLabel(point.date,
                                           timeZone: bundle.timeZone))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(AppTheme.secondaryInk)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.trailing, 34)
        .allowsHitTesting(false)
    }

    private func temperatureCurve(_ points: [HourlyPoint],
                                  low: Double, high: Double) -> some View {
        Chart {
            ForEach(points) { point in
                AreaMark(
                    x: .value("时间", point.date),
                    yStart: .value("底", low),
                    yEnd: .value("温度", point.temperature)
                )
                .foregroundStyle(LinearGradient(
                    colors: [AppTheme.accent.opacity(0.22),
                             AppTheme.accent.opacity(0.02)],
                    startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.catmullRom)
                LineMark(
                    x: .value("时间", point.date),
                    y: .value("温度", point.temperature)
                )
                .foregroundStyle(AppTheme.accent)
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
            // 当前点：只显示小圆点，不带常驻标注/气泡。
            if let now = points.first {
                PointMark(
                    x: .value("时间", now.date),
                    y: .value("温度", now.temperature)
                )
                .symbolSize(90)
                .foregroundStyle(AppTheme.accent)
            }
            // 滑动选中：竖线 + 圆点 + 气泡（时刻/温度/天气/降水概率）。
            if let selectedIndex, points.indices.contains(selectedIndex) {
                let point = points[selectedIndex]
                RuleMark(x: .value("时间", point.date))
                    .foregroundStyle(AppTheme.accent.opacity(0.45 * bubbleOpacity))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                PointMark(
                    x: .value("时间", point.date),
                    y: .value("温度", point.temperature)
                )
                .symbolSize(140)
                .foregroundStyle(AppTheme.accent.opacity(bubbleOpacity))
                .annotation(position: .top,
                            alignment: bubbleAlignment(index: selectedIndex,
                                                       count: points.count),
                            spacing: 6) {
                    selectionBubble(point)
                        .opacity(bubbleOpacity)
                }
            }
        }
        // 手指横向滑动选小时；同时手势不抢纵向滚动（竖滑仍滚页面）。
        .chartOverlay { proxy in
            GeometryReader { geometry in
                ZStack {
                    Rectangle()
                        .fill(Color.clear)
                        .contentShape(Rectangle())
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 4)
                                .onChanged { value in
                                    // 纵向位移占优是滚页面，不选小时也不弹气泡。
                                    guard abs(value.translation.width)
                                            >= abs(value.translation.height) else { return }
                                    showBubble()
                                    updateSelection(at: value.location, proxy: proxy,
                                                    geometry: geometry, points: points)
                                }
                                .onEnded { _ in
                                    // 松手后短暂停留再淡出，不常驻。
                                    scheduleHideBubble(after: 0.9)
                                }
                        )
                        .onTapGesture { location in
                            showBubble()
                            updateSelection(at: location, proxy: proxy,
                                            geometry: geometry, points: points)
                            scheduleHideBubble(after: 1.6)
                        }
                }
            }
        }
        .chartPlotStyle { plot in
            plot.padding(.top, 28)
        }
        .sensoryFeedback(.selection, trigger: selectedIndex)
        .chartYScale(domain: low...high)
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 6)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(axisLabel(date, first: points.first?.date))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let temp = value.as(Double.self) {
                        Text("\(Int(temp.rounded()))°")
                    }
                }
            }
        }
        .frame(height: 172)
    }

    /// 按住/滑动时显示气泡（取消待执行的淡出）。
    private func showBubble() {
        hideBubbleTask?.cancel()
        hideBubbleTask = nil
        if bubbleOpacity < 1 {
            withAnimation(.easeOut(duration: 0.15)) { bubbleOpacity = 1 }
        }
    }

    /// 松手后延迟淡出气泡并清除选中，界面回到只有当前点。
    private func scheduleHideBubble(after delay: Double) {
        hideBubbleTask?.cancel()
        hideBubbleTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.35)) { bubbleOpacity = 0 }
            try? await Task.sleep(for: .seconds(0.4))
            guard !Task.isCancelled else { return }
            selectedIndex = nil
        }
    }

    /// 把手指位置换算成最近的小时点并选中。
    private func updateSelection(at location: CGPoint, proxy: ChartProxy,
                                 geometry: GeometryProxy, points: [HourlyPoint]) {
        guard let plotFrame = proxy.plotFrame else { return }
        let origin = geometry[plotFrame].origin
        let x = location.x - origin.x
        guard let date = proxy.value(atX: x, as: Date.self) else { return }
        let nearest = points.indices.min {
            abs(points[$0].date.timeIntervalSince(date))
                < abs(points[$1].date.timeIntervalSince(date))
        }
        if let nearest, nearest != selectedIndex {
            selectedIndex = nearest
        }
    }

    /// 气泡对齐：靠左时向右展开、靠右时向左展开，避免出卡片。
    private func bubbleAlignment(index: Int, count: Int) -> Alignment {
        if index < count / 4 { return .leading }
        if index > count * 3 / 4 { return .trailing }
        return .center
    }

    private func selectionBubble(_ point: HourlyPoint) -> some View {
        VStack(spacing: 1) {
            Text("\(APIDate.hourLabel(point.date, timeZone: bundle.timeZone)) \(Format.temp(point.temperature))")
                .font(.caption.weight(.bold))
                .foregroundStyle(AppTheme.ink)
            Text(bubbleDetail(point))
                .font(.caption2.weight(.medium))
                .foregroundStyle(AppTheme.secondaryInk)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.92),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: Color.black.opacity(0.12), radius: 4, y: 2)
        .fixedSize()
    }

    private func bubbleDetail(_ point: HourlyPoint) -> String {
        var parts = [WeatherCodeInfo.text(point.weatherCode)]
        if let probability = point.precipitationProbability {
            parts.append("降水 \(Format.percent(probability))")
        }
        return parts.joined(separator: " · ")
    }

    private func axisLabel(_ date: Date, first: Date?) -> String {
        if let first, abs(date.timeIntervalSince(first)) < 1800 { return "现在" }
        return APIDate.hourLabel(date, timeZone: bundle.timeZone)
    }
}
