import AppIntents
import SwiftUI
import WidgetKit

/// 小组件配置：数据源跟随主 App 设置（彩云/腾讯/高德），这里只填
/// 当前数据源的那一个 Key，不要三个都填（da 2026-12-29 纠正：
/// 三个字段逻辑不对）。在主 App 里切换数据源后，这里也要换成
/// 新数据源的 Key。
/// 这是给自签用户的兜底通道——签名工具剥离 entitlements、描述文件
/// 里没有 App Group 时，主 App 与小组件的共享区互不可见，Key
/// 同步不过来；填在这里的 Key 由系统存在小组件配置里，不依赖
/// App Group，签名怎么签都能读到。App Group 通时不用填，
/// 主 App 设置里保存的当前源 Key 会自动同步，且优先于这里填的，
/// 切换数据源时不会误用这里留着的旧源 Key。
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
        "数据源选与 App 设置相同的那个，只填当前数据源的 Key（和 App 设置里同一个）；切换数据源后这里也要同步改。")

    // 属性名保留 caiyunToken：已填好的值升级后不丢、不用重粘，
    // 含义已改为「当前数据源 Key」，按主 App 选中的源使用。
    @Parameter(title: "当前数据源 Key", default: "")
    var caiyunToken: String

    /// 共享区不通时小组件读不到主 App 选的源，必须在这里选同一个，
    /// 否则默认彩云会与主 App（腾讯/高德）数据对不上。
    @Parameter(title: "数据源（与 App 设置选同一个）", default: .followApp)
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
        .description("当前温度、今日高低温与未来几小时预报。数据源跟随 App 设置；没数据时点「编辑小组件」只填当前数据源的 Key。")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryCircular,
            .accessoryRectangular
        ])
    }
}
