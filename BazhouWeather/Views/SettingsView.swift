import SwiftUI
import WidgetKit

/// 设置页：首页卡片自定义 + 国内数据源 API Key（用户自填，存 Keychain，代码不内置任何 Key）。
struct SettingsView: View {
    @ObservedObject var cardStore: HomeCardStore
    @Environment(\.dismiss) private var dismiss

    @State private var caiyunKey = ""
    @State private var tencentKey = ""
    @State private var amapKey = ""
    /// 数据源切换：彩云 / 腾讯 / 高德，选中后同步共享区，小组件跟随。
    @AppStorage(SettingsKeys.dataSource)
    private var dataSourceRaw = WeatherDataSource.caiyun.rawValue
    /// 外观模式：默认跟随 iOS 系统深色（夜晚模式），可手动始终浅/深。
    @AppStorage(SettingsKeys.appearanceMode)
    private var appearanceModeRaw = AppearanceMode.system.rawValue
    @State private var savedMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("外观") {
                    Picker("夜晚模式", selection: $appearanceModeRaw) {
                        ForEach(AppearanceMode.allCases) { mode in
                            Text(mode.title).tag(mode.rawValue)
                        }
                    }
                    Text("默认跟随 iOS 系统深色模式：系统切深色，App 自动进夜晚模式（夜空背景、更深的玻璃卡片、月亮图标），桌面图标也跟随系统切深色版。")
                        .font(.footnote)
                        .foregroundStyle(Color(white: 0.38))
                }

                Section("首页卡片") {
                    NavigationLink {
                        HomeCardSettingsView(store: cardStore)
                    } label: {
                        Label("自定义首页卡片", systemImage: "slider.horizontal.3")
                    }
                    Text("自由添加、删除（显示/隐藏）首页卡片，并拖动排序。也可以在首页长按卡片直接隐藏。")
                        .font(.footnote)
                        .foregroundStyle(Color(white: 0.38))
                }

                Section("数据源") {
                    Picker("数据源", selection: $dataSourceRaw) {
                        ForEach(WeatherDataSource.allCases) { source in
                            Text(source.shortTitle).tag(source.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: dataSourceRaw) { _, raw in
                        if let source = WeatherDataSource(rawValue: raw) {
                            SharedPlaceStore.saveDataSource(source)
                            // 拨动数据源立刻刷新小组件，不必等点保存。
                            WidgetCenter.shared.reloadAllTimelines()
                        }
                    }
                    Text("选哪个用哪个，不混源。切换后返回首页自动按新数据源刷新；小组件选「跟随 App」时跟随这里切换，编辑里明确选了某个源则以编辑选择为准。小组件里只填所选数据源的那一个 Key，不要三个都填。")
                        .font(.footnote)
                        .foregroundStyle(Color(white: 0.38))
                }

                if dataSourceRaw == WeatherDataSource.caiyun.rawValue {
                    Section("彩云天气") {
                        SecureField("彩云 Token（自己申请的）", text: $caiyunKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if let dailyCount = UserDefaults.standard.object(
                            forKey: SettingsKeys.lastCaiyunDailyCount) as? Int {
                            Text(dailyCount >= 10
                                 ? "上次彩云返回逐日 \(dailyCount) 天，正常。"
                                 : "上次彩云只返回逐日 \(dailyCount) 天。主 App 这里的 Token 和小组件里填的是分开的：如果买的是付费 key，请确认这里填的也是付费的那个，旧的免费 Token 只回 3 天。重新粘贴付费 key 保存后下拉刷新即可；不足的天数已自动补齐到 10 天。")
                                .font(.footnote)
                                .foregroundStyle(dailyCount >= 10
                                                 ? Color(white: 0.38) : Color.orange)
                        }
                        Text("Token 存在本机钥匙串并同步到 App Group 共享区供小组件读取，不写进代码、不会上传。如果小组件还是没数据（自签时 App Group 可能没带上），长按桌面小组件 →「编辑小组件」，把数据源明确选成彩云（不要选跟随 App），再把同一个 Token 粘贴到「当前数据源 Key」里（只填彩云这一个，Key 与所选源必须对应）。在彩云天气开放平台（open.caiyunapp.com）注册并创建应用后可拿到 Token，免费额度以官网为准。")
                            .font(.footnote)
                            .foregroundStyle(Color(white: 0.38))
                    }
                } else if dataSourceRaw == WeatherDataSource.tencent.rawValue {
                    Section("腾讯位置") {
                        SecureField("腾讯 Key（WebServiceAPI，自己申请的）", text: $tencentKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Text("填腾讯位置服务控制台里「巴中天气」应用的 Key，创建时只勾 WebServiceAPI、域名白名单留空。Key 存在本机钥匙串并同步到 App Group 共享区供小组件读取，不写进代码、不会上传。如果小组件还是没数据（自签时 App Group 可能没带上），长按桌面小组件 →「编辑小组件」，把数据源明确选成腾讯（不要选跟随 App），再把同一个 Key 粘贴到「当前数据源 Key」里（只填腾讯这一个，Key 与所选源必须对应）。腾讯预报 7 天、逐小时 24 小时，带空气质量；不足 10 天的逐日会自动补齐。注册申请在腾讯位置服务（lbs.qq.com）。")
                            .font(.footnote)
                            .foregroundStyle(Color(white: 0.38))
                    }
                } else {
                    Section("高德地图") {
                        SecureField("高德 Key（Web服务，自己申请的）", text: $amapKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Text("填高德开放平台里应用的 Key，创建时服务平台选「Web服务」。Key 存在本机钥匙串并同步到 App Group 共享区供小组件读取，不写进代码、不会上传。如果小组件还是没数据（自签时 App Group 可能没带上），长按桌面小组件 →「编辑小组件」，把数据源明确选成高德（不要选跟随 App），再把同一个 Key 粘贴到「当前数据源 Key」里（只填高德这一个，Key 与所选源必须对应）。高德只有实况和未来 4 天预报，没有逐小时和空气质量，逐小时卡会留空；不足 10 天的逐日会自动补齐。注册申请在高德开放平台（lbs.amap.com）。")
                            .font(.footnote)
                            .foregroundStyle(Color(white: 0.38))
                    }
                }

                Section {
                    Button("保存") { save() }
                    if let savedMessage {
                        Text(savedMessage)
                            .font(.footnote)
                            .foregroundStyle(.green)
                    }
                }

                Section("定位权限") {
                    Text("定位只用来显示你所在城市的天气：点定位按钮或首次启动时获取一次位置，不持续追踪。拒绝定位时自动显示默认地点巴州区，也可手动搜索任意城市。")
                        .font(.footnote)
                        .foregroundStyle(Color(white: 0.38))
                }

                Section("关于") {
                    LabeledContent("预报方式", value: WeatherDataSource(rawValue: dataSourceRaw)?.title ?? "彩云天气")
                    LabeledContent("版本", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1")
                    Text("开源项目，MIT 协议。预报仅供参考，重要出行请以当地气象部门发布为准。")
                        .font(.footnote)
                        .foregroundStyle(Color(white: 0.38))
                }
            }
            // 整页强制浅色底+深字，不跟随外观，避免白字浅底
            .foregroundStyle(Color.black)
            .tint(Color.blue)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear {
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
        }
        .environment(\.colorScheme, .light)
        .preferredColorScheme(.light)
    }

    private func save() {
        KeychainStore.save(caiyunKey, for: .caiyun)
        KeychainStore.save(tencentKey, for: .tencent)
        KeychainStore.save(amapKey, for: .amap)
        if let source = WeatherDataSource(rawValue: dataSourceRaw) {
            SharedPlaceStore.saveDataSource(source)
        }
        WidgetCenter.shared.reloadAllTimelines()
        savedMessage = "已保存，返回后会自动按选中的数据源刷新。小组件选「跟随 App」会跟随这里；编辑里明确选源的以编辑为准、Key 必须与所选源对应。清空输入框再保存即可删除对应的 Key（小组件编辑里残留的旧 Key 需长按编辑手动清空）。"
    }
}
