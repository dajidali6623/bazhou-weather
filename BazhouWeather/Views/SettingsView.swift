import SwiftUI
import UIKit
import UserNotifications
import WidgetKit

/// 晚霞式设置新增项的 UserDefaults 键（主界面/详情页按这些 key 读取）。
/// 数据源与外观仍用既有 SettingsKeys.dataSource / .appearanceMode。
enum WanxiaSettingsKeys {
    /// 界面模式："minimal"（极简，默认）/ "classic"（经典）。
    static let interfaceMode = "settings.interfaceMode"
    /// 顶部速览小卡开关（Bool，默认开）。
    static let topQuickCardEnabled = "settings.topQuickCardEnabled"
    /// 顶部速览小卡内容：逗号分隔的 item id（见 QuickCardItem），2–4 项。
    static let topQuickCardItems = "settings.topQuickCardItems"
    /// 触屏震动（Bool，默认关）。
    static let hapticsEnabled = "settings.hapticsEnabled"
    /// 15 日预报显示天气变化（Bool，默认开）：逐日行显「阴转小雨」等昼夜转换。
    static let dailyShowWeatherChange = "settings.dailyShowWeatherChange"
    /// 温度单位："celsius"（默认）/ "fahrenheit"。
    static let temperatureUnit = "settings.temperatureUnit"
    /// 风速单位："kmh"（默认）/ "ms" / "mph"。
    static let windSpeedUnit = "settings.windSpeedUnit"
    /// 气压单位："hPa"（默认）/ "inHg" / "mmHg"。
    static let pressureUnit = "settings.pressureUnit"
    /// 语言："system"（跟随系统，当前唯一选项）。
    static let language = "settings.language"
    /// 天气预警提醒偏好（Bool，默认关；推送需系统通知权限）。
    static let weatherAlertEnabled = "settings.weatherAlertEnabled"
}

/// 顶部速览小卡可选项（id 存入 WanxiaSettingsKeys.topQuickCardItems）。
enum QuickCardItem: String, CaseIterable, Identifiable {
    case feels, air, precip, wind, humidity, uv, sun
    var id: String { rawValue }
    var title: String {
        switch self {
        case .feels: return "体感"
        case .air: return "空气"
        case .precip: return "降水"
        case .wind: return "风"
        case .humidity: return "湿度"
        case .uv: return "紫外线"
        case .sun: return "日出日落"
        }
    }
    var systemImage: String {
        switch self {
        case .feels: return "thermometer.medium"
        case .air: return "aqi.medium"
        case .precip: return "cloud.rain"
        case .wind: return "wind"
        case .humidity: return "humidity"
        case .uv: return "sun.max"
        case .sun: return "sunrise"
        }
    }
}

/// 设置页（照晚霞天气设置版式复刻）：顶部「设置」居中 + 右「完成」胶囊，
/// 分组白卡（深色时深灰卡）跟随系统深浅；数据源/Key 逻辑与旧版一致，
/// Key 用户自填存 Keychain，代码不内置任何 Key。
struct SettingsView: View {
    @ObservedObject var cardStore: HomeCardStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var caiyunKey = ""
    @State private var tencentKey = ""
    @State private var amapKey = ""
    @State private var savedMessage: String?
    @State private var alertPermissionNote: String?

    /// 数据源切换：彩云 / 腾讯 / 高德，选中后同步共享区，小组件跟随。
    @AppStorage(SettingsKeys.dataSource)
    private var dataSourceRaw = WeatherDataSource.caiyun.rawValue
    /// 外观模式：默认跟随 iOS 系统深色，可手动始终浅/深。
    @AppStorage(SettingsKeys.appearanceMode)
    private var appearanceModeRaw = AppearanceMode.system.rawValue
    @AppStorage(WanxiaSettingsKeys.interfaceMode)
    private var interfaceModeRaw = "minimal"
    @AppStorage(WanxiaSettingsKeys.topQuickCardEnabled)
    private var topQuickCardEnabled = true
    @AppStorage(WanxiaSettingsKeys.topQuickCardItems)
    private var topQuickCardItemsRaw = "feels,air,precip"
    @AppStorage(WanxiaSettingsKeys.hapticsEnabled)
    private var hapticsEnabled = false
    @AppStorage(WanxiaSettingsKeys.dailyShowWeatherChange)
    private var dailyShowWeatherChange = true
    @AppStorage(WanxiaSettingsKeys.temperatureUnit)
    private var temperatureUnitRaw = "celsius"
    @AppStorage(WanxiaSettingsKeys.windSpeedUnit)
    private var windSpeedUnitRaw = "kmh"
    @AppStorage(WanxiaSettingsKeys.pressureUnit)
    private var pressureUnitRaw = "hPa"
    @AppStorage(WanxiaSettingsKeys.language)
    private var languageRaw = "system"
    @AppStorage(WanxiaSettingsKeys.weatherAlertEnabled)
    private var weatherAlertEnabled = false

    private var palette: SettingsPalette { SettingsPalette(isDark: colorScheme == .dark) }

    private var selectedQuickItems: [QuickCardItem] {
        topQuickCardItemsRaw.split(separator: ",")
            .compactMap { QuickCardItem(rawValue: String($0)) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    interfaceSection
                    dataSourceSection
                    unitsSection
                    notificationSection
                    aboutSection
                    Text("知时天气 \(versionText)")
                        .font(.footnote)
                        .foregroundStyle(palette.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 2)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .background(palette.pageBackground.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("设置")
                        .font(.headline)
                        .foregroundStyle(palette.ink)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: {
                        Text("完成")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.ink)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 7)
                            .background(palette.card, in: Capsule())
                            .overlay(Capsule().strokeBorder(palette.hairline))
                    }
                    .buttonStyle(.plain)
                }
            }
            .toolbarBackground(palette.pageBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .onAppear(perform: loadKeys)
        }
        .tint(palette.accent)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
    }

    // MARK: - 界面模式 / 首页

    private var interfaceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("界面模式",
                          trailing: interfaceModeRaw == "classic" ? "经典模式" : "极简模式")
            SettingsCard(palette: palette) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("免费切换 · 同步桌面小组件")
                        .font(.subheadline)
                        .foregroundStyle(palette.secondary)
                        .padding(.bottom, 12)
                    HStack(spacing: 12) {
                        interfacePreview(mode: "classic", title: "经典模式")
                        interfacePreview(mode: "minimal", title: "极简模式")
                    }
                    if interfaceModeRaw == "classic" {
                        Text("经典模式已同步桌面小组件。")
                            .font(.footnote)
                            .foregroundStyle(palette.secondary)
                            .padding(.top, 10)
                    }
                    rowDivider
                    toggleRow(title: "顶部速览小卡",
                              subtitle: "在 24 小时预报上方展示 2–4 项核心速览",
                              isOn: $topQuickCardEnabled)
                    rowDivider
                    NavigationLink {
                        QuickCardContentView(palette: palette,
                                             itemsRaw: $topQuickCardItemsRaw)
                    } label: {
                        navRow(title: "顶部速览小卡内容",
                               subtitle: "已选 \(selectedQuickItems.count) / 4 项 · "
                                   + selectedQuickItems.map(\.title).joined(separator: "、"))
                    }
                    .buttonStyle(.plain)
                    .disabled(!topQuickCardEnabled)
                    .opacity(topQuickCardEnabled ? 1 : 0.45)
                    rowDivider
                    NavigationLink {
                        HomeCardSettingsView(store: cardStore)
                    } label: {
                        navRow(title: "首页卡片布局",
                               value: "\(cardStore.visibleCards.count) 项")
                    }
                    .buttonStyle(.plain)
                    rowDivider
                    toggleRow(title: "自动夜间模式",
                              subtitle: "跟随系统深色模式自动切换深色氛围",
                              isOn: autoNightBinding)
                    if appearanceModeRaw != AppearanceMode.system.rawValue {
                        segmentedRow(options: [("始终浅色", AppearanceMode.light.rawValue),
                                               ("始终深色", AppearanceMode.dark.rawValue)],
                                     selection: $appearanceModeRaw)
                            .padding(.bottom, 14)
                    }
                    rowDivider
                    toggleRow(title: "触屏震动",
                              subtitle: "点击卡片、切换城市与按钮时提供触觉反馈",
                              isOn: $hapticsEnabled)
                    rowDivider
                    toggleRow(title: "15 日预报显示天气变化",
                              subtitle: "开启后展示「阴转小雨」「晴转多云」等昼夜转换",
                              isOn: $dailyShowWeatherChange)
                    rowDivider
                    NavigationLink {
                        AppIconSettingsView(palette: palette)
                    } label: {
                        navRow(title: "应用图标") {
                            AppIconPreview(size: 34)
                        }
                    }
                    .buttonStyle(.plain)
                    rowDivider
                    NavigationLink {
                        WidgetSettingsView(palette: palette)
                    } label: {
                        navRow(title: "小组件", value: "桌面、锁屏与手表")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// 自动夜间 = 外观跟随系统；关掉时停在当前深浅，可再手动选浅/深。
    private var autoNightBinding: Binding<Bool> {
        Binding(
            get: { appearanceModeRaw == AppearanceMode.system.rawValue },
            set: { isOn in
                appearanceModeRaw = isOn
                    ? AppearanceMode.system.rawValue
                    : (colorScheme == .dark
                       ? AppearanceMode.dark.rawValue
                       : AppearanceMode.light.rawValue)
            })
    }

    private func interfacePreview(mode: String, title: String) -> some View {
        let selected = interfaceModeRaw == mode
        return Button {
            interfaceModeRaw = mode
            SharedPlaceStore.saveInterfaceMode(mode)
            WidgetCenter.shared.reloadAllTimelines()
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(mode == "classic"
                              ? LinearGradient(colors: [Color(red: 0.36, green: 0.52, blue: 0.72),
                                                        Color(red: 0.20, green: 0.36, blue: 0.58)],
                                               startPoint: .top, endPoint: .bottom)
                              : LinearGradient(colors: [Color(red: 0.90, green: 0.94, blue: 0.97),
                                                        Color(red: 0.80, green: 0.88, blue: 0.94)],
                                               startPoint: .top, endPoint: .bottom))
                    VStack(spacing: 6) {
                        Text("6°")
                            .font(.system(size: 26, weight: .medium, design: .rounded))
                            .foregroundStyle(mode == "classic" ? .white
                                             : Color(red: 0.07, green: 0.09, blue: 0.12))
                        if mode == "minimal" {
                            Capsule()
                                .fill(Color(red: 0.25, green: 0.55, blue: 0.75))
                                .frame(width: 34, height: 4)
                        }
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(mode == "classic"
                                  ? Color(red: 0.13, green: 0.28, blue: 0.48)
                                  : Color.white)
                            .frame(height: 20)
                            .padding(.horizontal, 12)
                    }
                    .padding(.vertical, 10)
                }
                .frame(height: 86)
                HStack {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.ink)
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20))
                        .foregroundStyle(selected ? palette.ink
                                         : palette.secondary.opacity(0.5))
                }
            }
            .padding(10)
            .background(palette.previewBackground,
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(selected ? palette.ink : palette.hairline,
                                  lineWidth: selected ? 1.6 : 1)
            }
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: interfaceModeRaw)
    }

    // MARK: - 数据源（逻辑与旧版一致）

    private var dataSourceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("数据源")
            SettingsCard(palette: palette) {
                VStack(alignment: .leading, spacing: 0) {
                    segmentedRow(options: WeatherDataSource.allCases.map {
                                     ($0.shortTitle, $0.rawValue)
                                 },
                                 selection: $dataSourceRaw)
                        .padding(.vertical, 14)
                        .onChange(of: dataSourceRaw) { _, raw in
                            if let source = WeatherDataSource(rawValue: raw) {
                                SharedPlaceStore.saveDataSource(source)
                                // 拨动数据源立刻刷新小组件，不必等点保存。
                                WidgetCenter.shared.reloadAllTimelines()
                            }
                        }
                    Text("选哪个用哪个，不混源。切换后返回首页自动按新数据源刷新；小组件默认跟随这里，不用在编辑里选数据源。")
                        .font(.footnote)
                        .foregroundStyle(palette.secondary)
                        .padding(.bottom, 6)
                    rowDivider
                    NavigationLink {
                        keyDetailPage
                    } label: {
                        HStack {
                            Text("数据源 Key")
                                .font(.body)
                                .foregroundStyle(palette.ink)
                            Spacer()
                            Text(keyStatusText)
                                .font(.subheadline)
                                .foregroundStyle(palette.secondary)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.secondary)
                        }
                        .padding(.vertical, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var keyStatusText: String {
        let filled = [caiyunKey, tencentKey, amapKey]
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
        return filled == 0 ? "未填写" : "已填 \(filled) 个"
    }

    /// Key 二级页：三家 Key 分开填，保存后同步共享区供小组件跟随。
    private var keyDetailPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                sectionHeader("数据源 Key")
                SettingsCard(palette: palette) {
                    VStack(alignment: .leading, spacing: 0) {
                        keyField
                        rowDivider
                    Button { save() } label: {
                        Text("保存")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(palette.accent,
                                        in: RoundedRectangle(cornerRadius: 14,
                                                             style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, 14)
                    if let savedMessage {
                        Text(savedMessage)
                            .font(.footnote)
                            .foregroundStyle(Color(red: 0.10, green: 0.60, blue: 0.34))
                            .padding(.bottom, 14)
                    }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .background(palette.pageBackground.ignoresSafeArea())
        .navigationTitle("数据源 Key")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var keyField: some View {
        if dataSourceRaw == WeatherDataSource.caiyun.rawValue {
            VStack(alignment: .leading, spacing: 8) {
                Text("彩云天气").font(.body.weight(.medium))
                    .foregroundStyle(palette.ink)
                secureField("彩云 Token（自己申请的）", text: $caiyunKey)
                if let dailyCount = UserDefaults.standard.object(
                    forKey: SettingsKeys.lastCaiyunDailyCount) as? Int {
                    Text(dailyCount >= 10
                         ? "上次彩云返回逐日 \(dailyCount) 天，正常。"
                         : "上次彩云只返回逐日 \(dailyCount) 天。主 App 这里的 Token 和小组件里填的是分开的：如果买的是付费 key，请确认这里填的也是付费的那个，旧的免费 Token 只回 3 天。重新粘贴付费 key 保存后下拉刷新即可；不足的天数已自动补齐到 10 天。")
                        .font(.footnote)
                        .foregroundStyle(dailyCount >= 10
                                         ? palette.secondary : Color.orange)
                }
                Text("Token 存在本机钥匙串并同步到 App Group 共享区供小组件读取，不写进代码、不会上传。如果小组件还是没数据（自签时 App Group 可能没带上），长按桌面小组件 →「编辑小组件」，数据源不用选（默认跟随 App），只把同一个 Token 粘贴到「数据源 Key」里，小组件会自动识别。在彩云天气开放平台（open.caiyunapp.com）注册并创建应用后可拿到 Token，免费额度以官网为准。")
                    .font(.footnote)
                    .foregroundStyle(palette.secondary)
            }
            .padding(.vertical, 14)
        } else if dataSourceRaw == WeatherDataSource.tencent.rawValue {
            VStack(alignment: .leading, spacing: 8) {
                Text("腾讯位置").font(.body.weight(.medium))
                    .foregroundStyle(palette.ink)
                secureField("腾讯 Key（WebServiceAPI，自己申请的）", text: $tencentKey)
                Text("填腾讯位置服务控制台里「巴中天气」应用的 Key，创建时只勾 WebServiceAPI、域名白名单留空。Key 存在本机钥匙串并同步到 App Group 共享区供小组件读取，不写进代码、不会上传。如果小组件还是没数据（自签时 App Group 可能没带上），长按桌面小组件 →「编辑小组件」，数据源不用选（默认跟随 App），只把同一个 Key 粘贴到「数据源 Key」里，小组件会自动识别。腾讯预报 7 天、逐小时 24 小时，带空气质量；不足 10 天的逐日会自动补齐。注册申请在腾讯位置服务（lbs.qq.com）。")
                    .font(.footnote)
                    .foregroundStyle(palette.secondary)
            }
            .padding(.vertical, 14)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("高德地图").font(.body.weight(.medium))
                    .foregroundStyle(palette.ink)
                secureField("高德 Key（Web服务，自己申请的）", text: $amapKey)
                Text("填高德开放平台里应用的 Key，创建时服务平台选「Web服务」。Key 存在本机钥匙串并同步到 App Group 共享区供小组件读取，不写进代码、不会上传。如果小组件还是没数据（自签时 App Group 可能没带上），长按桌面小组件 →「编辑小组件」，数据源不用选（默认跟随 App），只把同一个 Key 粘贴到「数据源 Key」里，小组件会自动识别。高德只有实况和未来 4 天预报，没有逐小时和空气质量，逐小时卡会留空；不足 10 天的逐日会自动补齐。注册申请在高德开放平台（lbs.amap.com）。")
                    .font(.footnote)
                    .foregroundStyle(palette.secondary)
            }
            .padding(.vertical, 14)
        }
    }

    private func secureField(_ prompt: String, text: Binding<String>) -> some View {
        SecureField(prompt, text: text)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .foregroundStyle(palette.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(palette.fieldBackground,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - 单位与语言

    private var unitsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("单位与语言")
            SettingsCard(palette: palette) {
                VStack(spacing: 0) {
                    unitRow(title: "温度单位",
                            options: [("°C", "celsius"), ("°F", "fahrenheit")],
                            selection: $temperatureUnitRaw)
                    rowDivider
                    unitRow(title: "风速单位",
                            options: [("km/h", "kmh"), ("m/s", "ms"), ("mph", "mph")],
                            selection: $windSpeedUnitRaw)
                    rowDivider
                    unitRow(title: "气压单位",
                            options: [("hPa", "hPa"), ("inHg", "inHg"), ("mmHg", "mmHg")],
                            selection: $pressureUnitRaw)
                    rowDivider
                    NavigationLink {
                        LanguageSettingsView(palette: palette, languageRaw: $languageRaw)
                    } label: {
                        navRow(title: "语言", value: "跟随系统")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 通知提醒

    private var notificationSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("通知提醒")
            SettingsCard(palette: palette) {
                VStack(alignment: .leading, spacing: 0) {
                    toggleRow(title: "天气预警提醒",
                              subtitle: "开启后将在刷新及后台监测到官方预警时推送提醒（需允许系统通知权限）",
                              isOn: $weatherAlertEnabled)
                    if let alertPermissionNote {
                        Text(alertPermissionNote)
                            .font(.footnote)
                            .foregroundStyle(Color.orange)
                            .padding(.bottom, 14)
                    }
                }
            }
        }
        .onChange(of: weatherAlertEnabled) { _, isOn in
            guard isOn else { alertPermissionNote = nil; return }
            // 真请求系统通知权限；被拒就如实提示，不假装已能推送。
            UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                    DispatchQueue.main.async {
                        alertPermissionNote = granted
                            ? nil
                            : "系统通知权限未开启，预警暂时推不过来。可到 iOS「设置 → 通知」里允许本 App 通知。"
                    }
                }
        }
    }

    // MARK: - 关于

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("关于")
            SettingsCard(palette: palette) {
                VStack(spacing: 0) {
                    NavigationLink {
                        SettingsTextPage(palette: palette, title: "定位权限", paragraphs: [
                            "定位只用来显示你所在城市的天气：点定位按钮或首次启动时获取一次位置，不持续追踪。",
                            "拒绝定位时自动显示默认地点巴州区，也可手动搜索任意城市。定位结果只用于向你选定的数据源请求该地天气，不上传到开发者服务器（本 App 没有自己的服务器）。"
                        ])
                    } label: { navRow(title: "定位权限") }
                    .buttonStyle(.plain)
                    rowDivider
                    NavigationLink {
                        SettingsTextPage(palette: palette, title: "隐私政策", paragraphs: [
                            "本 App 不收集、不上传你的个人信息，没有账号系统，也没有自己的服务器。",
                            "你填写的数据源 Key 只存在本机钥匙串与 App Group 共享区，供主 App 和小组件读取，不写进代码、不会发送给开发者。",
                            "天气请求直接发往你选择的数据源（彩云天气 / 腾讯位置 / 高德地图），请求中包含所查城市的经纬度；各数据源如何处理数据，以其各自的隐私政策为准。",
                            "定位仅在你点定位按钮或首次启动时获取一次，用于显示所在城市天气，不持续追踪、不建立位置轨迹。"
                        ])
                    } label: { navRow(title: "隐私政策") }
                    .buttonStyle(.plain)
                    rowDivider
                    NavigationLink {
                        SettingsTextPage(palette: palette, title: "使用条款", paragraphs: [
                            "本 App 为开源项目（MIT 协议），按「现状」提供，不对预报准确性作保证。",
                            "天气数据来自你自行申请 Key 的数据源，预报仅供参考；重要出行、防灾避险请以当地气象部门发布的官方信息为准。",
                            "数据源的免费额度、调用限制与计费以各平台官网为准，因 Key 额度耗尽或平台调整导致的数据中断与本 App 无关。"
                        ])
                    } label: { navRow(title: "使用条款") }
                    .buttonStyle(.plain)
                    rowDivider
                    NavigationLink {
                        FeedbackView(palette: palette, versionText: versionText,
                                     sourceTitle: currentSourceTitle)
                    } label: { navRow(title: "支持与反馈") }
                    .buttonStyle(.plain)
                    rowDivider
                    NavigationLink {
                        DataAlgorithmView(palette: palette,
                                          sourceTitle: currentSourceTitle)
                    } label: {
                        navRow(title: "数据与算法", value: currentSourceTitle)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var currentSourceTitle: String {
        WeatherDataSource(rawValue: dataSourceRaw)?.title ?? "彩云天气"
    }

    private var versionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"]
            as? String ?? "1.1"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        return build.map { "\(version) (\($0))" } ?? version
    }

    // MARK: - 行组件

    private func sectionHeader(_ title: String, trailing: String? = nil) -> some View {
        HStack {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(palette.secondary)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.subheadline)
                    .foregroundStyle(palette.secondary)
            }
        }
        .padding(.horizontal, 4)
    }

    private var rowDivider: some View {
        Divider().overlay(palette.hairline)
    }

    private func toggleRow(title: String, subtitle: String,
                           isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body).foregroundStyle(palette.ink)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(palette.accent)
        }
        .padding(.vertical, 14)
    }

    private func navRow(title: String, subtitle: String? = nil,
                        value: String? = nil) -> some View {
        navRow(title: title, subtitle: subtitle) {
            if let value {
                Text(value)
                    .font(.body)
                    .foregroundStyle(palette.secondary)
                    .lineLimit(1)
            }
        }
    }

    private func navRow<Trailing: View>(
        title: String, subtitle: String? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body).foregroundStyle(palette.ink)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(palette.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            trailing()
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.secondary.opacity(0.7))
        }
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }

    private func unitRow(title: String, options: [(String, String)],
                         selection: Binding<String>) -> some View {
        HStack(spacing: 12) {
            Text(title).font(.body).foregroundStyle(palette.ink)
            Spacer(minLength: 0)
            segmentedControl(options: options, selection: selection)
                .frame(width: options.count > 2 ? 196 : 150)
        }
        .padding(.vertical, 12)
    }

    private func segmentedRow(options: [(String, String)],
                              selection: Binding<String>) -> some View {
        segmentedControl(options: options, selection: selection)
    }

    /// 晚霞式分段选择：浅灰槽 + 白色选中块（深色时深槽 + 灰块）。
    private func segmentedControl(options: [(String, String)],
                                  selection: Binding<String>) -> some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let selected = selection.wrappedValue == option.1
                Button { selection.wrappedValue = option.1 } label: {
                    Text(option.0)
                        .font(.subheadline.weight(selected ? .semibold : .regular))
                        .foregroundStyle(selected ? palette.ink : palette.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(selected ? palette.segmentSelected : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 10,
                                                         style: .continuous))
                        .shadow(color: Color.black.opacity(selected ? 0.08 : 0),
                                radius: 3, y: 1)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(palette.fieldBackground,
                    in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    // MARK: - Key 读写（与旧版一致）

    private func loadKeys() {
        // 旧版选过心知（已去掉）：自动回彩云，避免切换器空白。
        if WeatherDataSource(rawValue: dataSourceRaw) == nil {
            dataSourceRaw = WeatherDataSource.caiyun.rawValue
            SharedPlaceStore.saveDataSource(.caiyun)
        }
        caiyunKey = KeychainStore.read(.caiyun)
            ?? SharedPlaceStore.loadCaiyunToken() ?? ""
        tencentKey = KeychainStore.read(.tencent)
            ?? SharedPlaceStore.loadTencentKey() ?? ""
        amapKey = KeychainStore.read(.amap)
            ?? SharedPlaceStore.loadAmapKey() ?? ""
    }

    private func save() {
        KeychainStore.save(caiyunKey, for: .caiyun)
        KeychainStore.save(tencentKey, for: .tencent)
        KeychainStore.save(amapKey, for: .amap)
        if let source = WeatherDataSource(rawValue: dataSourceRaw) {
            SharedPlaceStore.saveDataSource(source)
        }
        WidgetCenter.shared.reloadAllTimelines()
        savedMessage = "已保存，返回后会自动按选中的数据源刷新，小组件默认跟随这里、不用选源。清空输入框再保存即可删除对应的 Key（小组件编辑里残留的旧 Key 需长按编辑手动清空）。"
    }
}

// MARK: - 配色与卡片

struct SettingsPalette {
    var isDark: Bool
    var pageBackground: Color {
        isDark ? Color(red: 0.07, green: 0.09, blue: 0.13)
               : Color(red: 0.90, green: 0.93, blue: 0.96)
    }
    var card: Color {
        isDark ? Color(red: 0.15, green: 0.17, blue: 0.21) : .white
    }
    var ink: Color {
        isDark ? .white : Color(red: 0.07, green: 0.09, blue: 0.12)
    }
    var secondary: Color {
        isDark ? Color.white.opacity(0.62)
               : Color(red: 0.42, green: 0.47, blue: 0.53)
    }
    var hairline: Color {
        isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.07)
    }
    var fieldBackground: Color {
        isDark ? Color.white.opacity(0.08)
               : Color(red: 0.92, green: 0.94, blue: 0.96)
    }
    var segmentSelected: Color {
        isDark ? Color(red: 0.32, green: 0.35, blue: 0.40) : .white
    }
    var previewBackground: Color {
        isDark ? Color.white.opacity(0.05)
               : Color(red: 0.96, green: 0.97, blue: 0.98)
    }
    var accent: Color { Color(red: 0.10, green: 0.66, blue: 0.57) }
}

struct SettingsCard<Content: View>: View {
    var palette: SettingsPalette
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(.horizontal, 18)
            .background(palette.card,
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: Color.black.opacity(palette.isDark ? 0 : 0.04),
                    radius: 8, y: 2)
    }
}

/// 当前应用图标的近似预览（真实图标在资产目录，深色版随系统）。
struct AppIconPreview: View {
    var size: CGFloat = 34

    var body: some View {
        let name = UIApplication.shared.alternateIconName
            .map { "IconPreview-" + $0.replacingOccurrences(of: "AppIcon-", with: "") }
            ?? "IconPreview-ClearSky"
        Group {
            if let image = UIImage(named: name) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                    .fill(Color(red: 0.35, green: 0.62, blue: 0.92))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }
}

// MARK: - 子页

/// 顶部速览小卡内容选择：2–4 项，点按增减，顺序按 QuickCardItem 定义。
struct QuickCardContentView: View {
    var palette: SettingsPalette
    @Binding var itemsRaw: String

    private var selected: [QuickCardItem] {
        itemsRaw.split(separator: ",")
            .compactMap { QuickCardItem(rawValue: String($0)) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("已选 \(selected.count) / 4 项（最少 2 项）")
                    .font(.subheadline)
                    .foregroundStyle(palette.secondary)
                    .padding(.horizontal, 4)
                SettingsCard(palette: palette) {
                    VStack(spacing: 0) {
                        ForEach(Array(QuickCardItem.allCases.enumerated()),
                                id: \.element.id) { index, item in
                            if index > 0 {
                                Divider().overlay(palette.hairline)
                            }
                            Button { toggle(item) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: item.systemImage)
                                        .foregroundStyle(palette.accent)
                                        .frame(width: 26)
                                    Text(item.title)
                                        .foregroundStyle(palette.ink)
                                    Spacer()
                                    Image(systemName: selected.contains(item)
                                          ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 20))
                                        .foregroundStyle(selected.contains(item)
                                                         ? palette.accent
                                                         : palette.secondary.opacity(0.5))
                                }
                                .padding(.vertical, 14)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(!selected.contains(item) && selected.count >= 4)
                            .opacity(!selected.contains(item) && selected.count >= 4
                                     ? 0.4 : 1)
                        }
                    }
                }
                Text("速览小卡在 24 小时预报上方展示所选项；选满 4 项后需先取消一项才能换。")
                    .font(.footnote)
                    .foregroundStyle(palette.secondary)
                    .padding(.horizontal, 4)
            }
            .padding(16)
        }
        .background(palette.pageBackground.ignoresSafeArea())
        .navigationTitle("顶部速览小卡内容")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func toggle(_ item: QuickCardItem) {
        var items = selected
        if items.contains(item) {
            guard items.count > 2 else { return }
            items.removeAll { $0 == item }
        } else {
            guard items.count < 4 else { return }
            items.append(item)
            items.sort {
                (QuickCardItem.allCases.firstIndex(of: $0) ?? 0)
                    < (QuickCardItem.allCases.firstIndex(of: $1) ?? 0)
            }
        }
        itemsRaw = items.map(\.rawValue).joined(separator: ",")
    }
}

struct AppIconSettingsView: View {
    var palette: SettingsPalette
    @State private var current: String? = UIApplication.shared.alternateIconName
    @State private var notice: String?

    private struct IconOption: Identifiable {
        var id: String?  // nil = 默认图标
        var title: String
        var assetName: String
    }

    private static let v1: [IconOption] = [
        .init(id: "AppIcon-ClearSky", title: "澄澈晴空", assetName: "IconPreview-ClearSky"),
        .init(id: "AppIcon-Prism", title: "虹彩棱镜", assetName: "IconPreview-Prism"),
        .init(id: "AppIcon-ObsidianGold", title: "曜石暖金", assetName: "IconPreview-ObsidianGold"),
        .init(id: "AppIcon-Mint", title: "瓷白薄荷", assetName: "IconPreview-Mint"),
        .init(id: "AppIcon-ObsidianNight", title: "曜石星夜", assetName: "IconPreview-ObsidianNight"),
        .init(id: "AppIcon-Sunset", title: "暖阳落日", assetName: "IconPreview-Sunset"),
        .init(id: "AppIcon-Emerald", title: "翡翠极光", assetName: "IconPreview-Emerald"),
        .init(id: "AppIcon-Sticker", title: "萌趣贴纸", assetName: "IconPreview-Sticker"),
        .init(id: "AppIcon-MonoDark", title: "暗色单染", assetName: "IconPreview-MonoDark"),
    ]

    private static let v2: [IconOption] = [
        .init(id: "AppIcon-ClearSkyPure", title: "澄澈纯净", assetName: "IconPreview-ClearSkyPure"),
        .init(id: "AppIcon-PrismPure", title: "虹彩纯净", assetName: "IconPreview-PrismPure"),
        .init(id: "AppIcon-ObsidianGoldPure", title: "曜石纯净", assetName: "IconPreview-ObsidianGoldPure"),
        .init(id: "AppIcon-MintPure", title: "瓷白纯净", assetName: "IconPreview-MintPure"),
        .init(id: "AppIcon-ObsidianNightPure", title: "星夜纯净", assetName: "IconPreview-ObsidianNightPure"),
        .init(id: "AppIcon-SunsetPure", title: "落日纯净", assetName: "IconPreview-SunsetPure"),
        .init(id: "AppIcon-EmeraldPure", title: "极光纯净", assetName: "IconPreview-EmeraldPure"),
        .init(id: "AppIcon-StickerPure", title: "贴纸纯净", assetName: "IconPreview-StickerPure"),
        .init(id: "AppIcon-MonoDarkPure", title: "单染纯净", assetName: "IconPreview-MonoDarkPure"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                sectionTitle("默认")
                SettingsCard(palette: palette) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3),
                              spacing: 18) {
                        iconCell(.init(id: nil, title: "默认图标", assetName: "IconPreview-ClearSky"))
                    }
                    .padding(.vertical, 16)
                }
                sectionTitle("云朵精灵 · V1 系列")
                SettingsCard(palette: palette) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3),
                              spacing: 18) {
                        ForEach(Self.v1) { iconCell($0) }
                    }
                    .padding(.vertical, 16)
                }
                sectionTitle("纯净玻璃 · V2 系列")
                SettingsCard(palette: palette) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3),
                              spacing: 18) {
                        ForEach(Self.v2) { iconCell($0) }
                    }
                    .padding(.vertical, 16)
                }
                if let notice {
                    Text(notice)
                        .font(.footnote)
                        .foregroundStyle(palette.secondary)
                        .padding(.horizontal, 4)
                }
            }
            .padding(16)
        }
        .background(palette.pageBackground.ignoresSafeArea())
        .navigationTitle("应用图标")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { current = UIApplication.shared.alternateIconName }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(palette.secondary)
            .padding(.horizontal, 4)
            .padding(.top, 6)
    }

    private func iconCell(_ option: IconOption) -> some View {
        let selected = current == option.id
        return Button {
            guard UIApplication.shared.supportsAlternateIcons else {
                notice = "当前签名不支持切换图标，换签名方式后可切换。"
                return
            }
            UIApplication.shared.setAlternateIconName(option.id) { error in
                DispatchQueue.main.async {
                    if let error {
                        notice = "切换失败：\(error.localizedDescription)"
                    } else {
                        current = option.id
                        notice = nil
                    }
                }
            }
        } label: {
            VStack(spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    Group {
                        if let image = UIImage(named: option.assetName) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                        } else {
                            AppIconPreview(size: 76)
                        }
                    }
                    .frame(width: 76, height: 76)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(selected ? palette.accent : Color.clear, lineWidth: 2.5))
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(palette.accent)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(Color.white))
                            .offset(x: 7, y: -7)
                    }
                }
                Text(option.title)
                    .font(.footnote)
                    .foregroundStyle(selected ? palette.ink : palette.secondary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
    }
}

struct WidgetSettingsView: View {
    var palette: SettingsPalette

    var body: some View {
        SettingsTextPage(palette: palette, title: "小组件", paragraphs: [
            "桌面小组件：长按主屏幕空白处 → 左上角「+」→ 搜索本 App，选小号 / 中号 / 大号添加。中号为极简版式：左当前天气与空气质量，右弧形温度条与未来逐小时。",
            "数据源不用在小组件里选，默认跟随「设置 → 数据源」。如果小组件没数据（自签时 App Group 可能没带上），长按小组件 →「编辑小组件」，只把 App 里同一个 Key 粘贴到「数据源 Key」，小组件会自动识别是哪家——只填一个 Key 就够。",
            "锁屏小组件：长按锁屏 →「自定」→ 添加圆形或矩形小组件。城市跟随 App 当前城市，切换城市后小组件自动刷新。"
        ])
    }
}

struct LanguageSettingsView: View {
    var palette: SettingsPalette
    @Binding var languageRaw: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                SettingsCard(palette: palette) {
                    HStack {
                        Text("跟随系统").foregroundStyle(palette.ink)
                        Spacer()
                        Image(systemName: "checkmark")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(palette.accent)
                    }
                    .padding(.vertical, 14)
                }
                Text("当前界面语言跟随 iOS 系统语言，暂无其他可选语言。")
                    .font(.footnote)
                    .foregroundStyle(palette.secondary)
                    .padding(.horizontal, 4)
            }
            .padding(16)
        }
        .background(palette.pageBackground.ignoresSafeArea())
        .navigationTitle("语言")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { languageRaw = "system" }
    }
}

struct DataAlgorithmView: View {
    var palette: SettingsPalette
    var sourceTitle: String

    var body: some View {
        SettingsTextPage(palette: palette, title: "数据与算法", paragraphs: [
            "当前数据源：\(sourceTitle)。选哪个用哪个，不混源；切换在「设置 → 数据源」。",
            "彩云天气：实况、逐小时、逐日与分钟级降水；腾讯位置：7 天预报、24 小时逐小时与空气质量；高德地图：实况与未来 4 天预报（无逐小时和空气质量）。逐日不足 10 天时自动补齐，补齐部分会在界面注明来源。",
            "空气质量数值按 US AQI 口径展示（由 PM 浓度按 EPA 断点换算），等级词为国外标准口径，不等同中国监测 AQI。雾霾背景与图标只在数据源真报霾时出现，AQI 高本身不切雾霾。",
            "昼夜外观跟随系统深色模式（或设置里手动指定），不按当地日出日落切换。"
        ])
    }
}

struct FeedbackView: View {
    var palette: SettingsPalette
    var versionText: String
    var sourceTitle: String

    private var diagnostics: String {
        "知时天气 \(versionText)\n数据源：\(sourceTitle)\n系统：iOS \(UIDevice.current.systemVersion)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                SettingsCard(palette: palette) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("遇到数据不对、小组件没数据或界面问题，先确认：设置里数据源与 Key 是否填对、小组件编辑里是否只填了同一个 Key。")
                            .foregroundStyle(palette.ink)
                        Text(diagnostics)
                            .font(.subheadline.monospaced())
                            .foregroundStyle(palette.secondary)
                        ShareLink(item: diagnostics) {
                            Label("分享版本信息", systemImage: "square.and.arrow.up")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(palette.accent,
                                            in: RoundedRectangle(cornerRadius: 14,
                                                                 style: .continuous))
                        }
                    }
                    .padding(.vertical, 14)
                }
            }
            .padding(16)
        }
        .background(palette.pageBackground.ignoresSafeArea())
        .navigationTitle("支持与反馈")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 纯文本子页（隐私/条款/定位/小组件说明共用）。
struct SettingsTextPage: View {
    var palette: SettingsPalette
    var title: String
    var paragraphs: [String]

    var body: some View {
        ScrollView {
            SettingsCard(palette: palette) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, text in
                        Text(text)
                            .foregroundStyle(palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
        }
        .background(palette.pageBackground.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
