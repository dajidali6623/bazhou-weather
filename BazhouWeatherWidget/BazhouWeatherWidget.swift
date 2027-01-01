import AppIntents
import SwiftUI
import WidgetKit

/// 小组件配置：默认「跟随 App」，不用选数据源——跟随主 App 设置的源
/// （彩云/腾讯/高德）和同步过来的 Key/快照。编辑里以前明确选过源的
/// 仍尊重，但不要求选。
/// Key 框是给自签用户的兜底通道：签名工具剥离 entitlements、描述文件
/// 里没有 App Group 时，主 App 与小组件共享区互不可见，Key 同步不过来；
/// 这时只需把 App 里用的那个 Key 粘到这里（数据源不用选），小组件会
/// 自动识别这个 Key 对应哪个源。填在这里的 Key 由系统存在小组件配置
/// 里，不依赖 App Group，签名怎么签都能读到。App Group 通时不用填。
enum WidgetDataSourceOption: String, AppEnum {
    case followApp, caiyun, tencent, amap
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "数据源"
    static var caseDisplayRepresentations: [WidgetDataSourceOption: DisplayRepresentation] = [
        .followApp: "跟随 App（默认）",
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
    static var title: LocalizedStringResource = "知时天气"
    static var description = IntentDescription(
        "默认跟随 App 的数据源，不用选。没数据时把 App 设置里用的那个 Key 粘到下面即可，小组件会自动识别对应数据源。")

    // 属性名保留 caiyunToken：已填好的值升级后不丢、不用重粘，
    // 含义是「数据源 Key」，跟随模式下按自动识别的源使用。
    @Parameter(title: "数据源 Key（没数据时填）", default: "")
    var caiyunToken: String

    /// 默认跟随 App，不用改；明确选了某个源才以这里为准。
    @Parameter(title: "数据源", default: .followApp)
    var dataSource: WidgetDataSourceOption

    init() {}
}

/// 知时天气小组件：桌面 systemSmall / systemMedium / systemLarge（苹果天气式），
/// 锁屏 accessoryCircular / accessoryRectangular。
/// 数据源默认跟随主 App 设置（彩云/腾讯/高德切换），不用在编辑里选。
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
        .contentMarginsDisabled()
        .configurationDisplayName("知时天气")
        .description("当前温度、今日高低温与未来几小时预报。数据源默认跟随 App，不用选；没数据时点「编辑小组件」把 App 里的 Key 粘进去即可。")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryCircular,
            .accessoryRectangular
        ])
    }
}
