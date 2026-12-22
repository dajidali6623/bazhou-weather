import SwiftUI

/// 醒目的「多模型对比」模块：ECMWF / GFS / ICON（+ 已配置的国内数据源）
/// 并排对比最高/最低温与降水概率，标出最大温差和综合参考（中位数）。
struct ModelComparisonView: View {
    var comparisons: [DayComparison]
    var timeZone: TimeZone
    var onOpenSettings: () -> Void

    var body: some View {
        Card(title: "多模型对比", systemImage: "scale.3d") {
            Text("各家越接近越可信 · 综合取中位数")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let today = comparisons.first {
                todayTable(today)
            }

            if comparisons.count > 1 {
                Divider()
                futureTable(Array(comparisons.dropFirst()))
            }
        }
    }

    // MARK: 今天对比表

    @ViewBuilder
    private func todayTable(_ today: DayComparison) -> some View {
        VStack(spacing: 6) {
            // 表头
            HStack {
                Text("数据源").frame(maxWidth: .infinity, alignment: .leading)
                Text("最高").frame(width: 52)
                Text("最低").frame(width: 52)
                Text("降水概率").frame(width: 68)
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            ForEach(today.entries) { entry in
                entryRow(entry)
            }

            Divider()

            // 综合参考 + 最大温差
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("综合参考")
                        .font(.subheadline.weight(.semibold))
                    Text("\(Format.temp(today.medianLow)) ~ \(Format.temp(today.medianHigh)) · 雨 \(Format.percent(today.medianPrecipitation))")
                        .font(.subheadline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("最大温差 \(Format.spread(today.maxSpread))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(spreadColor(today.maxSpread))
                    Text("高差 \(Format.spread(today.highSpread)) · 低差 \(Format.spread(today.lowSpread))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .padding(12)
            .background(Color.white.opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 12))
        }
    }

    @ViewBuilder
    private func entryRow(_ entry: ComparisonEntry) -> some View {
        switch entry.status {
        case .available:
            HStack {
                HStack(spacing: 6) {
                    SourceDot(color: entry.color)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(entry.name).font(.subheadline.weight(.medium))
                        Text(entry.conditionText ?? entry.origin)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(Format.temp(entry.high)).frame(width: 52)
                Text(Format.temp(entry.low)).frame(width: 52)
                Text(Format.percent(entry.precipitationProbability)).frame(width: 68)
            }
            .font(.subheadline)
        case .notConfigured:
            HStack(spacing: 6) {
                SourceDot(color: entry.color.opacity(0.35))
                Text(entry.name).font(.caption).foregroundStyle(.secondary)
                Text("未配置").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("去设置填 Key") { onOpenSettings() }
                    .font(.caption2)
            }
        case .failed(let message):
            HStack(spacing: 6) {
                SourceDot(color: entry.color.opacity(0.35))
                Text(entry.name).font(.caption).foregroundStyle(.secondary)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
                Spacer()
            }
        }
    }

    // MARK: 未来几天（紧凑表格：一行一天）

    /// 列宽：日期 | 三模型 | 综合 | 温差，一屏看完 6 天。
    private var dateColumnWidth: CGFloat { 52 }
    private var modelColumnWidth: CGFloat { 52 }
    private var combinedColumnWidth: CGFloat { 54 }
    private var spreadColumnWidth: CGFloat { 38 }

    @ViewBuilder
    private func futureTable(_ days: [DayComparison]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("未来几天")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)

            // 表头：模型名带彩色圆点，只出现一次
            HStack(spacing: 4) {
                Text("日期")
                    .frame(width: dateColumnWidth, alignment: .leading)
                ForEach(Array((days.first?.entries ?? []).prefix(3))) { entry in
                    HStack(spacing: 3) {
                        Circle().fill(entry.color).frame(width: 6, height: 6)
                        Text(entry.name)
                    }
                    .frame(width: modelColumnWidth)
                }
                Text("综合").frame(width: combinedColumnWidth)
                Text("温差").frame(width: spreadColumnWidth)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)

            ForEach(days) { day in
                Divider().opacity(0.5)
                futureDayRow(day)
            }

            Text("温度为最低~最高 · 💧为降水概率 ≥20%")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private func futureDayRow(_ day: DayComparison) -> some View {
        HStack(spacing: 4) {
            // 日期：星期 + 月日，两行小字
            VStack(alignment: .leading, spacing: 0) {
                Text(APIDate.weekdayLabel(day.date, timeZone: timeZone, isToday: false))
                    .font(.footnote.weight(.medium))
                Text(APIDate.dateLabel(day.date, timeZone: timeZone))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(width: dateColumnWidth, alignment: .leading)

            ForEach(Array(day.entries.prefix(3))) { entry in
                modelCell(entry)
                    .frame(width: modelColumnWidth)
            }

            // 综合（中位数），加粗突出
            VStack(spacing: 0) {
                Text("\(Format.temp(day.medianLow))~\(Format.temp(day.medianHigh))")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                precipHint(day.medianPrecipitation)
            }
            .frame(width: combinedColumnWidth)

            // 温差：柔和色胶囊
            Text(Format.spread(day.maxSpread))
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(spreadColor(day.maxSpread))
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(spreadColor(day.maxSpread).opacity(0.14),
                            in: Capsule())
                .frame(width: spreadColumnWidth)
        }
        .lineLimit(1)
        .padding(.vertical, 2)
    }

    /// 单个模型格：低~高一行，降水概率 ≥20% 才在下方小字提示。
    @ViewBuilder
    private func modelCell(_ entry: ComparisonEntry) -> some View {
        if entry.isAvailable {
            VStack(spacing: 0) {
                Text("\(Format.temp(entry.low))~\(Format.temp(entry.high))")
                    .font(.footnote)
                    .monospacedDigit()
                precipHint(entry.precipitationProbability)
            }
        } else {
            Text("—")
                .font(.footnote)
                .foregroundStyle(.tertiary)
        }
    }

    /// 降水提示占位行：<20% 留空保持行高对齐，不写「雨 0%」。
    @ViewBuilder
    private func precipHint(_ probability: Double?) -> some View {
        if let probability, probability >= 20 {
            Text("💧\(Format.percent(probability))")
                .font(.system(size: 9))
                .foregroundStyle(.blue.opacity(0.85))
        } else {
            Text(" ")
                .font(.system(size: 9))
        }
    }

    /// 温差越大颜色越警示：<2° 绿，2~4° 橙，>4° 红。
    private func spreadColor(_ spread: Double?) -> Color {
        guard let spread else { return .secondary }
        if spread < 2 { return .mint }
        if spread <= 4 { return .orange }
        return .pink
    }
}
