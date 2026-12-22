import Charts
import SwiftUI

private struct PrecipitationPoint: Identifiable {
    var id: Date { date }
    var date: Date
    var probability: Double
}

/// 24 小时预报：单线温度曲线 + 当前点标注，标题右侧区间摘要；
/// 下方保留逐小时降水概率圆角柱（有降水概率时才显示）。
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
        let precipitation = viewModel.hourlyPrecipitation(for: bundle)
            .map { PrecipitationPoint(date: $0.date, probability: $0.probability) }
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

            if precipitation.contains(where: { $0.probability >= 10 }) {
                Text("逐小时降水概率")
                    .font(.subheadline.weight(.semibold))
                Chart {
                    ForEach(Array(precipitation.enumerated()), id: \.offset) { index, item in
                        BarMark(
                            x: .value("时间", item.date),
                            y: .value("降水概率", item.probability)
                        )
                        .foregroundStyle(LinearGradient(
                            colors: [Color(red: 0.35, green: 0.75, blue: 0.74),
                                     Color(red: 0.20, green: 0.52, blue: 0.82)],
                            startPoint: .bottom, endPoint: .top))
                        .cornerRadius(5)
                        // 每 3 小时在柱顶标百分比数字，24 根柱全标会挤。
                        .annotation(position: .top,
                                    alignment: index == 0 ? .leading : .center,
                                    spacing: 2) {
                            if index % 3 == 0 {
                                Text(Format.percent(item.probability))
                                    .font(.system(size: 10, weight: .medium)
                                        .monospacedDigit())
                                    .foregroundStyle(AppTheme.secondaryInk)
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                        }
                    }
                }
                // 域顶留到 118，给 100% 柱顶的数字标注留位置不被裁。
                .chartYScale(domain: 0...118)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                        AxisValueLabel(format: .dateTime.hour())
                    }
                }
                .chartYAxis {
                    AxisMarks(values: [0, 50, 100]) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let v = value.as(Double.self) {
                                Text("\(Int(v))%")
                            }
                        }
                    }
                }
                .frame(height: 92)
            }
        }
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
        return Chart {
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
        // 曲线上方每 3 小时一个彩色天气图标 + 时刻，用图表坐标定位与时间轴对齐。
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
                    if let plotFrame = proxy.plotFrame {
                        let frame = geometry[plotFrame]
                        let centers = iconCenters(points: points, proxy: proxy,
                                                  frame: frame,
                                                  width: geometry.size.width)
                        ForEach(centers, id: \.index) { item in
                            let point = points[item.index]
                            VStack(spacing: 1) {
                                WeatherIcon(code: point.weatherCode,
                                            isDay: point.isDay, size: 19)
                                Text(APIDate.hourLabel(point.date,
                                                       timeZone: bundle.timeZone))
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(AppTheme.secondaryInk)
                                    .monospacedDigit()
                            }
                            .frame(width: 36)
                            .position(x: item.x, y: frame.minY - 24)
                            .allowsHitTesting(false)
                        }
                    }
                }
            }
        }
        .chartPlotStyle { plot in
            plot.padding(.top, 46)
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
        .frame(height: 216)
    }

    /// 图标条中心位置：先按时间轴坐标定位，再强制相邻间距不小于 38pt。
    /// 首个图标贴着绘图区左缘，若只做边界钳制会向右挤到第二个图标上重叠，
    /// 所以钳制后还要逐个推开，最后整体不超出右界。
    private func iconCenters(points: [HourlyPoint], proxy: ChartProxy,
                             frame: CGRect, width: CGFloat)
        -> [(index: Int, x: CGFloat)] {
        let minGap: CGFloat = 38
        let lower: CGFloat = 18
        let upper = max(lower, width - 18)
        var result: [(index: Int, x: CGFloat)] = []
        for index in stride(from: 0, to: points.count, by: 3) {
            guard let x = proxy.position(forX: points[index].date) else { continue }
            var center = min(max(frame.minX + x, lower), upper)
            if let previous = result.last {
                center = max(center, previous.x + minGap)
            }
            result.append((index: index, x: center))
        }
        // 推开后若超出右界，从右往左回压，保证不重叠且不出卡片。
        if let last = result.last, last.x > upper {
            result[result.count - 1].x = upper
            for i in stride(from: result.count - 2, through: 0, by: -1) {
                result[i].x = min(result[i].x, result[i + 1].x - minGap)
            }
        }
        return result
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
