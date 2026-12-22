import SwiftUI

/// 设置页：首页卡片自定义 + 国内数据源 API Key（用户自填，存 Keychain，代码不内置任何 Key）。
struct SettingsView: View {
    @ObservedObject var cardStore: HomeCardStore
    @Environment(\.dismiss) private var dismiss

    @State private var qweatherKey = ""
    @State private var caiyunKey = ""
    @AppStorage(SettingsKeys.qweatherHost) private var qweatherHost = ""
    @State private var savedMessage: String?

    var body: some View {
        NavigationStack {
            Form {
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
                    Text("国内官方/商业气象没有免 Key 的公开接口，所以这里预留输入框：填上你自己申请的 Key 后，多模型对比里会多出对应数据源参与对比。不填也不影响其他模型。Key 只存在本机钥匙串里，不会上传。")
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
                    LabeledContent("数据源", value: "Open-Meteo（ECMWF / GFS / ICON）")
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
        savedMessage = "已保存，返回后会自动刷新对比数据。清空输入框再保存即可删除 Key。"
    }
}
