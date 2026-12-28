import SwiftUI
import WidgetKit

/// 巴州天气小组件：桌面 systemSmall / systemMedium / systemLarge（苹果天气式），
/// 锁屏 accessoryCircular / accessoryRectangular。
/// 数据在小组件内直接请求 Open-Meteo（免费、无需 Key），每 30 分钟刷新一次。
struct BazhouWeatherWidget: Widget {
    /// 与主 App 刷新时 reloadAllTimelines 对应；kind 不要随意改。
    let kind = "BazhouWeatherWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WeatherWidgetProvider()) { entry in
            WeatherWidgetView(entry: entry)
        }
        .configurationDisplayName("巴州天气")
        .description("当前温度、今日高低温、智能预报与降雨概率。")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryCircular,
            .accessoryRectangular
        ])
    }
}
