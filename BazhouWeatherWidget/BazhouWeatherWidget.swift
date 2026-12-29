import AppIntents
import SwiftUI
import WidgetKit

/// 小组件配置：长按小组件 →「编辑小组件」里可直接填数据源 Key。
/// 这是给自签用户的兜底通道——签名工具剥离 entitlements、描述文件
/// 里没有 App Group 时，主 App 与小组件的共享区互不可见，Token
/// 同步不过来；填在这里的 Token 由系统存在小组件配置里，不依赖
/// App Group，签名怎么签都能读到。App Group 通时不用填，
/// 主 App 设置里保存的 Token 会自动同步。
struct WeatherWidgetConfigurationIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "巴州天气"
    static var description = IntentDescription(
        "小组件没数据时，把当前数据源的 Key 粘贴到这里（和 App 设置里填的同一个）。")

    @Parameter(title: "彩云 Token", default: "")
    var caiyunToken: String

    @Parameter(title: "腾讯 Key", default: "")
    var tencentKey: String

    @Parameter(title: "高德 Key", default: "")
    var amapKey: String

    init() {}
}

/// 巴州天气小组件：桌面 systemSmall / systemMedium / systemLarge（苹果天气式），
/// 锁屏 accessoryCircular / accessoryRectangular。
/// 数据源跟随主 App 设置（彩云/腾讯/高德切换），每 30 分钟刷新一次。
struct BazhouWeatherWidget: Widget {
    /// 与主 App 刷新时 reloadAllTimelines 对应；kind 不要随意改。
    let kind = "BazhouWeatherWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: WeatherWidgetConfigurationIntent.self,
            provider: WeatherWidgetProvider()
        ) { entry in
            WeatherWidgetView(entry: entry)
        }
        .configurationDisplayName("巴州天气")
        .description("当前温度、今日高低温与未来几小时预报。没数据时点「编辑小组件」填数据源 Key。")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryCircular,
            .accessoryRectangular
        ])
    }
}
