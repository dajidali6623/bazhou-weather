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

/// 小组件视觉风格（照晚霞编辑页）：跟随应用模式 / 经典 / 极简 / 经典瓷白。
enum WidgetVisualStyleOption: String, AppEnum {
    case followApp, classic, minimal, classicPorcelain
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "视觉风格"
    static var caseDisplayRepresentations: [WidgetVisualStyleOption: DisplayRepresentation] = [
        .followApp: "跟随应用模式",
        .classic: "经典模式",
        .minimal: "极简模式",
        .classicPorcelain: "经典瓷白"
    ]
    /// 解析成实际样式 raw：跟随应用时读 App 设置的界面模式。
    var resolvedRaw: String {
        switch self {
        case .followApp: return SharedPlaceStore.loadInterfaceMode()
        case .classic: return "classic"
        case .minimal: return "minimal"
        case .classicPorcelain: return "classicPorcelain"
        }
    }
}

struct WeatherWidgetConfigurationIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "实况天气"
    static var description = IntentDescription(
        "同步经典模式、极简模式与经典瓷白三风格，实时呈现气温、逐时趋势与多日预报。")

    @Parameter(title: "自动跟随当前定位", default: true)
    var followLocation: Bool

    @Parameter(title: "视觉风格", default: .followApp)
    var visualStyle: WidgetVisualStyleOption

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
    // kind 必须保持原值：换 kind 会让桌面上已添加的小组件变成孤儿
    // （数据停更、长按没有「编辑小组件」、选不了视觉风格）。
    // 显示名靠 configurationDisplayName「知时天气」，不用换 kind。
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
        .description("同步经典模式、极简模式与经典瓷白三风格，实时呈现气温、逐时趋势与多日预报。")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryCircular,
            .accessoryRectangular
        ])
    }
}
