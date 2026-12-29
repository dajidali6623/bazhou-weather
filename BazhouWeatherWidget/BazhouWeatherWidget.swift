import AppIntents
import SwiftUI
import WidgetKit

/// 小组件配置：数据源选「跟随 App」时跟随主 App 设置（彩云/腾讯/高德）；
/// 明确选了某个源就以这里的选择为准，Key 只填所选源的那一个、
/// 必须与所选源对应，不要三个都填。
/// 这是给自签用户的兜底通道——签名工具剥离 entitlements、描述文件
/// 里没有 App Group 时，主 App 与小组件的共享区互不可见，Key
/// 同步不过来；填在这里的 Key 由系统存在小组件配置里，不依赖
/// App Group，签名怎么签都能读到。App Group 通时不用填，
/// 主 App 设置里保存的当前源 Key 会自动同步且优先，共享 Key
/// 失败时再试这里同源的 Key。跟随模式下无法确认这里的 Key
/// 属于哪个源，所以不会拿它去打 App 的源——要用编辑 Key，
/// 请在这里明确选源。
enum WidgetDataSourceOption: String, AppEnum {
    case followApp, caiyun, tencent, amap
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "数据源"
    static var caseDisplayRepresentations: [WidgetDataSourceOption: DisplayRepresentation] = [
        .followApp: "跟随 App",
        .caiyun: "彩云",
        .tencent: "腾讯",
        .amap: "高德"
    ]
    var source: WeatherDataSource? {
        switch self {
        case .followApp: return nil
        case .caiyun: return .caiyun
        case .tencent: return .tencent
        case .amap: return .amap
        }
    }
}

struct WeatherWidgetConfigurationIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "巴州天气"
    static var description = IntentDescription(
        "选「跟随 App」用 App 设置的数据源和同步的 Key；共享区不通时在这里明确选数据源，并只填该源的 Key（与所选源对应）。")

    // 属性名保留 caiyunToken：已填好的值升级后不丢、不用重粘，
    // 含义是「所选数据源 Key」，只在明确选源时按该源使用。
    @Parameter(title: "所选数据源 Key", default: "")
    var caiyunToken: String

    /// 跟随 App = 用主 App 设置的源；明确选源 = 以这里为准，
    /// 上面的 Key 必须与所选源对应。
    @Parameter(title: "数据源", default: .followApp)
    var dataSource: WidgetDataSourceOption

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
        .description("当前温度、今日高低温与未来几小时预报。数据源可跟随 App 设置；没数据时点「编辑小组件」明确选数据源并只填该源的 Key。")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryCircular,
            .accessoryRectangular
        ])
    }
}
