import SwiftUI

/// 设置页：首页卡片自定义 + 国内数据源 API Key（用户自填，存 Keychain，代码不内置任何 Key）。
struct SettingsView: View {
    @ObservedObject var cardStore: HomeCardStore
    @Environment(\.dismiss) private var dismiss

    @State private var qweatherKey = ""
    @State private var caiyunKey = ""
    @AppStorage(SettingsKeys.qweatherHost) private var qweatherHost = ""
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
                        .foregroundStyle(.secondary)
                }

                Section("首页卡片") {
                    NavigationLink {
                        HomeCardSettingsView(store: cardStore)
                    } label: {
                        Label("自定义首页卡片", systemImage: "slider.horizontal.3")
                    }
                    Text("自由添加、删除（显示/隐藏）首页卡片，并拖动排序。也可以在首页长按卡片直接隐藏。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Text("国内官方/商业气象没有免 Key 的公开接口，所以这里预留输入框：填上你自己申请的 Key 后，该数据源会参与内部共识计算，帮助自动选择最终预报；界面不会逐个列出数据源。不填也不影响使用。Key 只存在本机钥匙串里，不会上传。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("和风天气") {
                    SecureField("API Key（自己申请的）", text: $qweatherKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("API Host（可选，默认 devapi.qweather.com）", text: $qweatherHost)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    Text("在 dev.qweather.com 注册开发者账号、创建项目后可拿到 Key；新版控制台会分配专属 API Host，填到上面一行。免费额度以官网为准。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("彩云天气") {
                    SecureField("API Key / Token（自己申请的）", text: $caiyunKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Text("在彩云天气开放平台（open.caiyunapp.com）注册并创建应用后可拿到 Token。免费额度以官网为准。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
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
                        .foregroundStyle(.secondary)
                }

                Section("关于") {
                    LabeledContent("预报方式", value: "多数据源共识合成")
                    LabeledContent("版本", value: "1.0")
                    Text("开源项目，MIT 协议。预报仅供参考，重要出行请以当地气象部门发布为准。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear {
                qweatherKey = KeychainStore.read(.qweather) ?? ""
                caiyunKey = KeychainStore.read(.caiyun) ?? ""
            }
        }
    }

    private func save() {
        KeychainStore.save(qweatherKey, for: .qweather)
        KeychainStore.save(caiyunKey, for: .caiyun)
        savedMessage = "已保存，返回后会自动刷新智能预报。清空输入框再保存即可删除 Key。"
    }
}
