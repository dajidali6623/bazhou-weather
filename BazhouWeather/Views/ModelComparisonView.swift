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
                Text("未来几天各家最高 / 最低温")
                    .font(.subheadline.weight(.semibold))
                ForEach(Array(comparisons.dropFirst())) { day in
                    futureDayRow(day)
                    if day.id != comparisons.last?.id { Divider() }
                }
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

    // MARK: 未来几天

    private func futureDayRow(_ day: DayComparison) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(APIDate.weekdayLabel(day.date, timeZone: timeZone, isToday: false)) \(APIDate.dateLabel(day.date, timeZone: timeZone))")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text("综合 \(Format.temp(day.medianLow)) ~ \(Format.temp(day.medianHigh))")
                    .font(.subheadline)
                Text("温差 \(Format.spread(day.maxSpread))")
                    .font(.caption)
                    .foregroundStyle(spreadColor(day.maxSpread))
            }
            // 三个模型并排小格
            HStack(spacing: 8) {
                ForEach(day.entries) { entry in
                    VStack(spacing: 2) {
                        HStack(spacing: 4) {
                            SourceDot(color: entry.color)
                            Text(entry.name).font(.caption2).foregroundStyle(.secondary)
                        }
                        if entry.isAvailable {
                            Text("\(Format.temp(entry.low))~\(Format.temp(entry.high))")
                                .font(.caption.weight(.medium))
                            Text("雨 \(Format.percent(entry.precipitationProbability))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("暂无").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }
    }

    /// 温差越大颜色越警示：<2° 绿，2~4° 橙，>4° 红。
    private func spreadColor(_ spread: Double?) -> Color {
        guard let spread else { return .secondary }
        if spread < 2 { return .green }
        if spread <= 4 { return .orange }
        return .red
    }
}
