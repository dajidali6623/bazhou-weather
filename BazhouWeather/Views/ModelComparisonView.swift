import SwiftUI

/// 「多模型对比」简洁版：默认只看摘要——综合温度区间大字、一句人话、
/// 各家今日高低温小胶囊。未来几天默认折叠，展开后是温度区间条，
/// 点某一天再看各家数字。未配置/失败的数据源不在卡片里出现。
struct ModelComparisonView: View {
    var comparisons: [DayComparison]
    var timeZone: TimeZone
    var onOpenSettings: () -> Void

    @State private var showFuture = false
    @State private var expandedDayID: String?

    var body: some View {
        Card(title: "多模型对比", systemImage: "scale.3d") {
            if let today = comparisons.first {
                summary(today)
            }

            if comparisons.count > 1 {
                Divider().opacity(0.5)
                Button {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                        showFuture.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(showFuture ? "收起未来几天" : "展开未来几天")
                        Image(systemName: showFuture ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                        Spacer()
                    }
                    .font(.subheadline.weight(.medium))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showFuture {
                    futureBars(Array(comparisons.dropFirst()))
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    // MARK: 今日摘要

    @ViewBuilder
    private func summary(_ today: DayComparison) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(Format.temp(today.medianLow))~\(Format.temp(today.medianHigh))")
                    .font(.system(size: 40, weight: .semibold))
                    .monospacedDigit()
                VStack(alignment: .leading, spacing: 2) {
                    Text("综合参考")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(rainText(today.medianPrecipitation))
                        .font(.subheadline)
                }
                Spacer()
            }

            Text(spreadSentence(today.maxSpread))
                .font(.subheadline)
                .foregroundStyle(.secondary)

            // 各家今日高低温：一行小胶囊（只显示有数据的数据源）
            let available = today.entries.filter(\.isAvailable)
            if !available.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)],
                          alignment: .leading, spacing: 8) {
                    ForEach(available) { entry in
                        entryCapsule(entry)
                    }
                }
            }
        }
    }

    private func entryCapsule(_ entry: ComparisonEntry) -> some View {
        HStack(spacing: 5) {
            Circle().fill(entry.color).frame(width: 7, height: 7)
            Text(entry.name)
                .font(.caption.weight(.medium))
            Text("\(Format.temp(entry.low))~\(Format.temp(entry.high))")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            if let probability = entry.precipitationProbability, probability >= 20 {
                Text("💧\(Format.percent(probability))")
                    .font(.caption2)
                    .foregroundStyle(.blue.opacity(0.85))
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.10), in: Capsule())
    }

    private func rainText(_ probability: Double?) -> String {
        guard let probability else { return "降水概率 —" }
        if probability < 20 { return "基本不下雨 · \(Format.percent(probability))" }
        return "降水概率 \(Format.percent(probability))"
    }

    /// 温差一句话：接近=可信，分歧大=留余地。
    private func spreadSentence(_ spread: Double?) -> String {
        guard let spread else { return "各家预报对照中" }
        let value = Format.spread(spread)
        if spread < 2 { return "各家预报接近，温差 \(value)，比较可信" }
        if spread <= 4 { return "各家有点分歧，温差 \(value)" }
        return "各家分歧较大，温差 \(value)，穿衣留点余地"
    }

    // MARK: 未来几天（区间条，点行展开各家数字）

    @ViewBuilder
    private func futureBars(_ days: [DayComparison]) -> some View {
        // 区间条统一标尺：取所有天综合低/高极值
        let lows = days.compactMap(\.medianLow)
        let highs = days.compactMap(\.medianHigh)
        let scaleMin = lows.min() ?? 0
        let scaleMax = highs.max() ?? 1

        VStack(spacing: 2) {
            ForEach(days) { day in
                futureRow(day, scaleMin: scaleMin, scaleMax: scaleMax)
                if day.id != days.last?.id {
                    Divider().opacity(0.35)
                }
            }
            Text("条为综合温度区间 · 点某一天看各家数字")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
        }
    }

    @ViewBuilder
    private func futureRow(_ day: DayComparison, scaleMin: Double, scaleMax: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    expandedDayID = expandedDayID == day.id ? nil : day.id
                }
            } label: {
                HStack(spacing: 8) {
                    Text(APIDate.weekdayLabel(day.date, timeZone: timeZone, isToday: false))
                        .font(.subheadline.weight(.medium))
                        .frame(width: 36, alignment: .leading)
                    Text(Format.temp(day.medianLow))
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 34, alignment: .trailing)
                    rangeBar(low: day.medianLow, high: day.medianHigh,
                             scaleMin: scaleMin, scaleMax: scaleMax)
                    Text(Format.temp(day.medianHigh))
                        .font(.subheadline.weight(.medium))
                        .monospacedDigit()
                        .frame(width: 34, alignment: .leading)
                    if let probability = day.medianPrecipitation, probability >= 20 {
                        Text("💧\(Format.percent(probability))")
                            .font(.caption2)
                            .foregroundStyle(.blue.opacity(0.85))
                    }
                    Text("温差\(Format.spread(day.maxSpread))")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(spreadColor(day.maxSpread))
                    Image(systemName: expandedDayID == day.id ? "chevron.up" : "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expandedDayID == day.id {
                let available = day.entries.filter(\.isAvailable)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)],
                          alignment: .leading, spacing: 8) {
                    ForEach(available) { entry in
                        entryCapsule(entry)
                    }
                }
                .transition(.opacity)
            }
        }
        .padding(.vertical, 5)
    }

    /// 温度区间条：在统一标尺上画综合低~高的一段。
    private func rangeBar(low: Double?, high: Double?,
                          scaleMin: Double, scaleMax: Double) -> some View {
        GeometryReader { geo in
            let span = max(scaleMax - scaleMin, 1)
            let start = ((low ?? scaleMin) - scaleMin) / span
            let end = ((high ?? scaleMax) - scaleMin) / span
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.12))
                Capsule()
                    .fill(LinearGradient(colors: [.cyan, .orange],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(geo.size.width * CGFloat(end - start), 10))
                    .offset(x: geo.size.width * CGFloat(start))
            }
        }
        .frame(height: 6)
    }

    /// 温差越大颜色越警示：<2° 绿，2~4° 橙，>4° 红。
    private func spreadColor(_ spread: Double?) -> Color {
        guard let spread else { return .secondary }
        if spread < 2 { return .mint }
        if spread <= 4 { return .orange }
        return .pink
    }
}
