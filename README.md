# 巴州天气（Bazhou Weather）

一个开源 iOS 天气 App（SwiftUI，iOS 17+），界面清爽、无广告，界面按苹果天气版式（自绘背景/图标，非苹果素材），数据源以**彩云天气**为主：用户在设置里填自己的彩云 Token 后，实时、逐小时、逐日、空气质量与分钟降水都以彩云为准；没填或请求失败时自动回退 Open-Meteo 多模型合成，首页会提示。

默认地点是巴中市巴州区，也可定位看当前位置、搜索任意城市；多城市列表页（定位置顶+收藏卡片，批量刷新温度/状况，左滑删除、拖动排序），主页边缘左右滑切换城市。

## 功能

- **智能预报（核心）**：内部请求多个数据源，先算共识（各数值字段中位数），再选与共识最接近的数据源承接天气代码等分类字段，数值以中位数合成最终预报。界面只显示今日温度区间、降水概率和一句一致程度提示，不逐个列数据源、不做对比表格。
- **国内数据源（可选）**：设置页可填自己的**和风天气**、**彩云天气** API Key，填了之后其今日高低温参与内部共识计算；界面不逐个列出，不填也不影响使用。
- **降雨/降雪预报**：参考天迹样式，标题右侧标未来 24 小时累计降水量，一句话「19时起有雪 · 2时最强 · 10时前停」，下方逐小时降水量柱（柱高为降水量 mm，数字标 mm）只画这一处；配了彩云 Token 且接口返回 minutely 时，分钟级降水图（未来 2 小时每 5 分钟一根圆头柱、峰值 mm/h、强度图例）附在卡内下半部分。有雨/雪时自动置顶到智能预报之前，无雨自动隐藏。
- 当前天气：城市·状况、一位小数大温度、体感与一句话描述、弧形刻度仪表、今日最高/最低。
- 未来 24 小时温度曲线（Swift Charts）：只画最终采用的智能预报单线；逐小时降水量柱在降雨/降雪预报卡里，不重复画。
- 未来 10 天预报：天气图标、降水概率、温度区间条。
- **空气质量卡片**：US AQI 数值与等级（优/良/轻度污染…）、颜色指示条、PM2.5 / PM10 / 臭氧 / 二氧化氮 / 二氧化硫 / 一氧化碳小项，另显示欧洲 AQI。数据来自 Open-Meteo Air Quality API（CAMS 模型估算，**非监测站实测**）；数值是 **US AQI 口径，与中国 AQI 计算口径不同**，等级文字按相同数值区间对应，不可直接等同当地发布的 AQI。接口失败时卡片显示「暂无空气质量数据」，不影响天气主体。
- **风卡片**：当前风速（km/h + 蒲福风力等级，如 3 级）、风向（中文方位 + 罗盘箭头，箭头指向风吹去的方向）、阵风（km/h + 等级）、未来 8 小时风速小走势柱状图。
- **日出日落卡片**：日出/日落时间、白昼时长、太阳轨迹弧线图（太阳点按当前时刻在白昼中的比例在弧线上移动，夜晚显示月亮并停在地平线端点）。
- 详情：体感温度（当前天气区与详情格均醒目展示）、湿度与露点、气压（地面 + 海平面）、能见度、UV、当前降水与今日降水概率。
- 定位天气（CoreLocation + 反向地理编码显示城市名）、中文城市搜索（Open-Meteo geocoding）、常用城市收藏（UserDefaults 持久化）。
- **首页卡片自定义**：设置 →「自定义首页卡片」可自由添加/删除（显示/隐藏）智能预报、降水预报、逐小时、7 天、空气质量、风、日出日落、详情等卡片，拖动排序，一键恢复默认；首页长按任意卡片也可直接隐藏。配置存 UserDefaults，当前天气头部固定显示。
- 透明玻璃 UI（参考天迹）：全屏天气场景背景（天空图铺满+场景渐变）、透明卡片透出背景、白字；卡片低透明白填充+亮边描边不用实时模糊，滚动不卡。SF Symbols、卡片入场与数字滚动动画、下拉刷新。
- **苹果式写实背景**：参考苹果天气，深蓝夜空+真实云层+月亮藏云后+稀疏星星；晴/多云/阴/雨/雷/雪/雾同为写实云层集中上半屏、下半屏深色渐变托住卡片。动态：云层视差飘移、太阳/月光呼吸、星星闪烁、雨丝/雪花/雾带/闪电，场景切换交叉淡入。减弱动态效果时静态。小组件静态渐变。
- **桌面/锁屏小组件（WidgetKit）**：桌面小尺寸（城市、当前温度、今日高低温；未来 12 小时有雨时显示降雨时段提示）、桌面中尺寸（当前温度 + 预报一致性提示 + 小时天气，见下）、锁屏圆形（温度）和锁屏矩形（温度、状况、降雨概率）。每 30 分钟刷新，跟随主 App 当前城市（需配置 App Group，见下文），未配置时显示默认巴州区。

## 智能预报如何选数据源

App 内部请求多个数据源：先算共识（每个数值字段取中位数，今日高低温把可选的国内数据源也纳入），再给每个完整模型打分——它与共识的距离（未来 7 天高低温、未来 24 小时温度与降水概率的平均绝对偏差）。距离最小者视为「最接近共识的数据源」，承接天气代码、日出日落、风向等分类/方向字段；温度等数值字段直接用中位数合成，通常比单选一家更稳。头部、逐小时、7 天、详情统一读合成结果，口径一致。

重要口径：这是**共识接近度**选择，**不是**拿历史实况回测出的准确率排名，所以界面只说「已自动选择最接近共识的数据源」，不宣称某家最准。合成预报也**不是官方预报**，重要出行请以当地气象部门发布为准。

## 数据源说明

| 数据源 | 接口 | 是否需要 Key |
| --- | --- | --- |
| 多个数值模型（内部共识合成，界面不逐个列出） | Open-Meteo Forecast API | 否，免费 |
| 城市搜索 | Open-Meteo Geocoding API | 否，免费 |
| 空气质量 | Open-Meteo Air Quality API（`air-quality-api.open-meteo.com`，CAMS 模型估算；US AQI 口径） | 否，免费 |
| 和风天气 | `v7/city/lookup` + `v7/weather/3d` | 是，用户自填 |
| 彩云天气 | `v2.6/{token}/{经度},{纬度}/weather` | 是，用户自填 |

现实约束：国内官方/商业气象（中国气象局、华风爱科、和风、彩云）没有免 Key 的公开 API，所以和风/彩云做成「自填 Key」：Key 只存在本机 Keychain，**代码里不内置任何 Key**，也不要把自己的 Key 提交到 GitHub。

Open-Meteo 数据遵循 CC BY 4.0，App 页脚已标注来源。

### 申请和风 / 彩云 Key（大致步骤，免费额度以官网为准）

- **和风天气**：到 dev.qweather.com 注册开发者账号 → 创建项目/应用 → 拿到 API Key。新版控制台会给账号分配专属 API Host，把 Host 填到 App 设置页对应一行（不填默认 `devapi.qweather.com`）。
- **彩云天气**：到彩云开放平台 open.caiyunapp.com 注册 → 创建应用 → 拿到 Token，填到 App 设置页。

## 小组件

小组件在小组件内直接请求 Open-Meteo（免费、无需 Key；空气质量走 Air Quality API，失败时中尺寸不显示该行），包含四种尺寸：

| 尺寸 | 内容 |
| --- | --- |
| 桌面小（systemSmall） | 城市、天气图标、当前温度、今日最高/最低；未来 12 小时有明显降水时，状况行换成「14时起降雨 · 概率 70%」提示 |
| 桌面中（systemMedium） | 当前温度、今日高低温、**预报一致性提示**、降雨概率、**空气质量（US AQI 数值 + 等级，模型估算）** + 小时天气区（条件切换，见下） |
| 锁屏圆形（accessoryCircular） | 天气图标 + 当前温度 |
| 锁屏矩形（accessoryRectangular） | 城市、温度、状况、今日高低温、降雨概率 |

**中尺寸小时天气区条件切换**：未来 12 小时内有明显降水（逐小时降水概率 ≥30% 或降水量 >0，数据来自 Open-Meteo hourly `precipitation` / `precipitation_probability`）时，显示**逐小时降水量圆角渐变柱状图**（12 根圆角柱，柱高为降水量 mm，与主 App 降雨/降雪预报卡同一口径，青绿→蓝色按降水量变色；标题标出降雨时段和最大降水量。逐小时预报，不是分钟级雷达实况）；无雨时显示正常小时天气（未来几小时温度/图标走势）。

刷新：Timeline 每 30 分钟刷新一次；主 App 切换城市/定位成功后也会主动刷新小组件。

### App Group 配置（让小组件跟随主 App 城市）

主 App 把当前城市写入 App Group 共享区，小组件从那里读。工程里是占位 ID `group.com.example.bazhouweather`，自签/上架前改成你自己的，三处必须一致：

1. `BazhouWeather/BazhouWeather.entitlements` 的 `com.apple.security.application-groups`；
2. `BazhouWeatherWidget/BazhouWeatherWidget.entitlements` 同上；
3. `BazhouWeather/Shared/SharedPlaceStore.swift` 的 `appGroupID`。

同时在 Apple Developer 后台注册该 App Group，并为**主 App 和小组件两个 App ID** 都勾选 App Groups capability、加入同一个 group，重新生成描述文件。未配置 App Group 时小组件读不到共享城市，会回退显示默认巴州区，主 App 不受影响。

### 小组件签名注意

- 小组件是独立的 App Extension（`BazhouWeatherWidget.appex`，嵌在主 App 的 `PlugIns/` 里），Bundle ID 必须是主 App 的加 `.widget` 后缀（如主 App `com.你的名字.bazhouweather`，小组件 `com.你的名字.bazhouweather.widget`），在 Xcode 里两个 target 分别改。
- **extension 也要用同一 Team 的证书签名**，且要有自己 Bundle ID 对应的描述文件（包含 App Group）。用第三方签名工具签未签名 IPA 时，确认工具会同时签 `PlugIns/*.appex` 并保留两个 entitlements，否则小组件可能不显示或读不到共享城市。

## 定位权限

定位只用来显示你所在城市的天气：首次启动或点定位按钮时获取一次位置（公里级精度），不持续追踪。拒绝或定位失败时自动回退默认地点巴州区并给出提示，也可手动搜索任意城市。权限说明文案在 `BazhouWeather/Info.plist` 的 `NSLocationWhenInUseUsageDescription`。

## 如何用 Xcode 编译

1. 用 Xcode 15+（建议 16）打开 `BazhouWeather.xcodeproj`。
2. 选中 BazhouWeather target → Signing & Capabilities：把 Bundle Identifier 改成你自己的（如 `com.你的名字.bazhouweather`），Team 选你自己的开发者账号。
3. 选中 BazhouWeatherWidget target：Bundle Identifier 改成主 App 的加 `.widget` 后缀，Team 选同一个账号；按上文配置 App Group（三处 ID 一致）。
4. 连接 iPhone 或选模拟器，Cmd+R 运行。最低系统 iOS 17。长按桌面/锁屏即可添加「巴州天气」小组件。

## 如何用自己的证书签名安装

仓库里不放、也不要索取任何人的证书私钥。两种方式：

- **Xcode 直装**：按上节选好自己的 Team 后直接运行到手机，Xcode 会自动签名。
- **未签名 IPA 自签**：用 GitHub Actions 产出的 `BazhouWeather-unsigned.ipa`（见下节），再用你自己的证书和惯用签名工具签名安装。注意：签名时要保留 entitlements；小组件 extension 也要用同一证书签名并保留其 App Group entitlement（见上文「小组件签名注意」）。

## GitHub Actions 打包未签名 IPA

把工程推到 GitHub 后，`.github/workflows/build.yml` 会在 macOS runner 上：

1. `xcodebuild` 以 `CODE_SIGNING_ALLOWED=NO` 编译 Release 版（主 App + 小组件 extension 一起编译，extension 经 Embed App Extensions 阶段嵌进 `.app/PlugIns/`）；
2. 校验 `PlugIns/BazhouWeatherWidget.appex` 存在，缺失直接报错；
3. 把 `.app` 放进 `Payload/` 文件夹，zip 后改名为 `BazhouWeather-unsigned.ipa`；
4. 作为 artifact 上传，在 Actions 运行页下载。

也可手动触发（workflow_dispatch）。

## Codemagic 打包未签名 IPA（替代编译机）

GitHub Actions 的 macOS runner 排队太久时，可用 Codemagic 的 Mac 编译，配置在仓库根目录 `codemagic.yaml`，流程与上面一致（不签名编译 → 校验小组件嵌入 → 打包 `BazhouWeather-unsigned.ipa`）。

首次使用需注册授权（只需一次）：

1. 打开 codemagic.io，用 GitHub 账号注册/登录（免费，不用绑卡；个人账号每月 500 分钟 Mac 编译额度）。
2. Applications 页点 **Add application**，选 **GitHub**。
3. 点 **Authorize Codemagic CI/CD** 授权，再 **Install GitHub App**：选自己的账号，仓库访问选 **Only select repositories** 并勾上本仓库，点 **Install & Authorize**。
4. 回到 Codemagic 选本仓库，项目类型选 **iOS App**（或 Native iOS），点 **Finish: Add application**。

之后 push 到 `main` 会自动编译（新 push 会取消旧的排队编译），也可在 Codemagic 网页手动 **Start new build**。编译完成后在该次 build 的 **Artifacts** 里下载 `BazhouWeather-unsigned.ipa`，再用自己的证书签名安装。Codemagic 里不需要填证书、不需要 Apple ID。

## 工程结构

```
BazhouWeather.xcodeproj        Xcode 工程（主 App + 小组件两个 target，含共享 Scheme）
BazhouWeather/
  App/                         App 入口
  Models/                      Place、响应结构、共识数据
  Services/                    Open-Meteo/国内数据源、定位、Keychain
  ViewModels/                  状态、收藏、最终预报组装
  Views/                       主界面、写实天空背景、智能预报卡、图表、搜索、设置、逐小时降水
  Utilities/                   天气代码/格式化
  Shared/                      主 App 与小组件共享（App Group 当前城市）
  Assets.xcassets              App 图标与强调色
  Info.plist                   定位权限说明等
  BazhouWeather.entitlements   App Group entitlement
BazhouWeatherWidget/           WidgetKit 小组件 extension
  BazhouWeatherWidgetBundle.swift  小组件入口
  BazhouWeatherWidget.swift        小组件配置（四种尺寸）
  WeatherWidgetProvider.swift      Timeline + Open-Meteo 取数（含逐小时降水）
  WeatherWidgetViews.swift         小/中/锁屏视图、降雨柱状图
  Info.plist / *.entitlements      extension 声明与 App Group
.github/workflows/build.yml    未签名 IPA 打包（含小组件嵌入校验）
codemagic.yaml                 Codemagic 未签名 IPA 打包（替代编译机）
```

共识合成在服务层完成（`synthesizeConsensus`），新增数据源只需让它参与中位数与距离打分，界面无需改动。

## 开源协议

MIT，见 [LICENSE](LICENSE)。

- 启动页实时天气：用上次缓存（城市/温度/状况/天空背景，居中排版）立即呈现，新数据回来平滑过渡到首页；首页头部居中，24 小时单线曲线、7 日区间渐变条、日出日落与生活指数半宽双卡、今日详情双列。
