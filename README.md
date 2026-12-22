# 巴州天气（Bazhou Weather）

一个开源 iOS 天气 App（SwiftUI，iOS 17+），界面清爽、无广告，核心特色是**多方数据源对比**：同一地点、同一天，把几家预报并排摆出来，差多少一眼看清。

默认地点是巴中市巴州区，也可定位看当前位置、搜索任意城市、收藏常用城市。

## 功能

- **多模型对比（核心）**：ECMWF（欧洲）、GFS（美国 NOAA）、ICON（德国 DWD）三个数值模型并排对比今日及未来几天的最高/最低温、降水概率，标出**模型间最大温差**（温差越大预报越不确定）和**综合参考值（各家中位数）**。
- **国内数据源（可选）**：设置页可填自己的**和风天气**、**彩云天气** API Key，填了之后对比表里多出对应一行参与对比；不填显示「未配置」，不影响其他数据。
- **Apple 天气（WeatherKit）**：对比表含「Apple 天气」一行，并有**下一小时分钟级降雨**卡片（无数据时自动隐藏）。需开发者账号开通 WeatherKit，见下文。
- 当前天气：大温度数字、天气状况、今日最高/最低、体感温度。
- 未来 24 小时温度曲线（Swift Charts），可切换「三模型叠加 / 单线」，附逐小时降水概率柱状图。
- 未来 7 天预报：天气图标、降水概率、温度区间条。
- **空气质量卡片**：US AQI 数值与等级（优/良/轻度污染…）、颜色指示条、PM2.5 / PM10 / 臭氧 / 二氧化氮 / 二氧化硫 / 一氧化碳小项，另显示欧洲 AQI。数据来自 Open-Meteo Air Quality API（CAMS 模型估算，**非监测站实测**）；数值是 **US AQI 口径，与中国 AQI 计算口径不同**，等级文字按相同数值区间对应，不可直接等同当地发布的 AQI。接口失败时卡片显示「暂无空气质量数据」，不影响天气主体。
- **风卡片**：当前风速（km/h + 蒲福风力等级，如 3 级）、风向（中文方位 + 罗盘箭头，箭头指向风吹去的方向）、阵风（km/h + 等级）、未来 8 小时风速小走势柱状图。
- **日出日落卡片**：日出/日落时间、白昼时长、太阳轨迹弧线图（太阳点按当前时刻在白昼中的比例在弧线上移动，夜晚显示月亮并停在地平线端点）。
- 详情：体感温度（当前天气区与详情格均醒目展示）、湿度与露点、气压（地面 + 海平面）、能见度、UV、当前降水与今日降水概率。
- 定位天气（CoreLocation + 反向地理编码显示城市名）、中文城市搜索（Open-Meteo geocoding）、常用城市收藏（UserDefaults 持久化）。
- **首页卡片自定义**：设置 →「自定义首页卡片」可自由添加/删除（显示/隐藏）多模型对比、分钟降雨、逐小时、7 天、空气质量、风、日出日落、详情等卡片，拖动排序，一键恢复默认；首页长按任意卡片也可直接隐藏。配置存 UserDefaults，当前天气头部固定显示。
- 苹果天气风格 UI：毛玻璃卡片、SF Symbols、卡片入场与数字滚动动画、下拉刷新、深色模式适配。
- **动态天气背景**：主界面背景随当前天气代码和昼夜自动切换并动起来——晴天阳光光晕缓慢呼吸+云朵飘移、多云/阴云层缓慢移动、雨天雨丝下落、雪天雪花飘落摇摆、雷雨雨丝+偶尔闪电微光、夜晚星星闪烁+月亮。SwiftUI Canvas + TimelineView 实现（30fps、粒子数量封顶）；系统开启「减弱动态效果」（Reduce Motion）时自动降级为静态画面。小组件不支持动画，保持对应天气的静态渐变。
- **桌面/锁屏小组件（WidgetKit）**：桌面小尺寸（城市、当前温度、今日高低温；未来 12 小时有雨时显示降雨时段提示）、桌面中尺寸（当前温度 + 三模型温差 + 小时天气，见下）、锁屏圆形（温度）和锁屏矩形（温度、状况、降雨概率）。每 30 分钟刷新，跟随主 App 当前城市（需配置 App Group，见下文），未配置时显示默认巴州区。

## 为什么做多方对比

单看一家预报，你不知道它有多可信。几家独立模型如果报得接近，说明大气形势明朗、预报可信；如果最高温能差出 4~5 度，说明形势不确定，出行穿衣就要留余地。综合参考取各家中位数，能抵消某一家偶尔的极端偏差——但它**不是官方预报**，重要出行请以当地气象部门发布为准。

## 数据源说明

| 数据源 | 接口 | 是否需要 Key |
| --- | --- | --- |
| ECMWF / GFS / ICON | Open-Meteo Forecast API（`ecmwf_ifs025` / `gfs_seamless` / `icon_seamless`） | 否，免费 |
| 城市搜索 | Open-Meteo Geocoding API | 否，免费 |
| 空气质量 | Open-Meteo Air Quality API（`air-quality-api.open-meteo.com`，CAMS 模型估算；US AQI 口径） | 否，免费 |
| Apple 天气 | WeatherKit（`WeatherService.shared.weather(for:)`） | 否，但需开发者账号开通 capability |
| 和风天气 | `v7/city/lookup` + `v7/weather/3d` | 是，用户自填 |
| 彩云天气 | `v2.6/{token}/{经度},{纬度}/weather` | 是，用户自填 |

现实约束：国内官方/商业气象（中国气象局、华风爱科、和风、彩云）没有免 Key 的公开 API，所以和风/彩云做成「自填 Key」：Key 只存在本机 Keychain，**代码里不内置任何 Key**，也不要把自己的 Key 提交到 GitHub。

Open-Meteo 数据遵循 CC BY 4.0，App 页脚已标注来源。

### 申请和风 / 彩云 Key（大致步骤，免费额度以官网为准）

- **和风天气**：到 dev.qweather.com 注册开发者账号 → 创建项目/应用 → 拿到 API Key。新版控制台会给账号分配专属 API Host，把 Host 填到 App 设置页对应一行（不填默认 `devapi.qweather.com`）。
- **彩云天气**：到彩云开放平台 open.caiyunapp.com 注册 → 创建应用 → 拿到 Token，填到 App 设置页。

### 开通 Apple WeatherKit

1. 登录 Apple Developer 后台 → Certificates, Identifiers & Profiles → Identifiers，找到（或新建）本 App 的 App ID，勾选 **WeatherKit** capability 后保存。
2. 如使用手动签名，重新生成包含该 capability 的描述文件（provisioning profile）。
3. 本工程已带 `BazhouWeather.entitlements`（`com.apple.developer.weatherkit`）。若你的证书/App ID 未开通导致签名失败，可先在 Xcode 的 Signing & Capabilities 里移除 WeatherKit，App 会显示「未启用」提示，其他数据源照常工作。
4. WeatherKit 免费额度与计费以 Apple 官方说明为准。Apple 要求展示数据归属（attribution），App 页脚已放归属链接（取数成功时显示）。

本 App 只使用官方 WeatherKit 接口，不包含任何改包、抓包或绕过地区限制的功能。

## 小组件

小组件在小组件内直接请求 Open-Meteo（免费、无需 Key；空气质量走 Air Quality API，失败时中尺寸不显示该行），包含四种尺寸：

| 尺寸 | 内容 |
| --- | --- |
| 桌面小（systemSmall） | 城市、天气图标、当前温度、今日最高/最低；未来 12 小时有明显降水时，状况行换成「14时起降雨 · 概率 70%」提示 |
| 桌面中（systemMedium） | 当前温度、今日高低温、**三模型温差**、降雨概率、**空气质量（US AQI 数值 + 等级，模型估算）** + 小时天气区（条件切换，见下） |
| 锁屏圆形（accessoryCircular） | 天气图标 + 当前温度 |
| 锁屏矩形（accessoryRectangular） | 城市、温度、状况、今日高低温、降雨概率 |

**中尺寸小时天气区条件切换**：未来 12 小时内有明显降水（逐小时降水概率 ≥30% 或降水量 >0，数据来自 Open-Meteo hourly `precipitation` / `precipitation_probability`）时，显示**逐小时降雨柱状图**（12 根柱，柱高按降水概率，标题标出降雨时段和最大概率）；无雨时显示正常小时天气（未来几小时温度/图标走势）。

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
4. 如需 Apple 天气数据，按上文在开发者后台为该 App ID 开通 WeatherKit。
5. 连接 iPhone 或选模拟器，Cmd+R 运行。最低系统 iOS 17。长按桌面/锁屏即可添加「巴州天气」小组件。

## 如何用自己的证书签名安装

仓库里不放、也不要索取任何人的证书私钥。两种方式：

- **Xcode 直装**：按上节选好自己的 Team 后直接运行到手机，Xcode 会自动签名。
- **未签名 IPA 自签**：用 GitHub Actions 产出的 `BazhouWeather-unsigned.ipa`（见下节），再用你自己的证书和惯用签名工具签名安装。注意：若要 WeatherKit 生效，签名用的 App ID 需已开通 WeatherKit，且签名时要保留 entitlements；小组件 extension 也要用同一证书签名并保留其 App Group entitlement（见上文「小组件签名注意」）。

## GitHub Actions 打包未签名 IPA

把工程推到 GitHub 后，`.github/workflows/build.yml` 会在 macOS runner 上：

1. `xcodebuild` 以 `CODE_SIGNING_ALLOWED=NO` 编译 Release 版（主 App + 小组件 extension 一起编译，extension 经 Embed App Extensions 阶段嵌进 `.app/PlugIns/`）；
2. 校验 `PlugIns/BazhouWeatherWidget.appex` 存在，缺失直接报错；
3. 把 `.app` 放进 `Payload/` 文件夹，zip 后改名为 `BazhouWeather-unsigned.ipa`；
4. 作为 artifact 上传，在 Actions 运行页下载。

也可手动触发（workflow_dispatch）。

## 工程结构

```
BazhouWeather.xcodeproj        Xcode 工程（主 App + 小组件两个 target，含共享 Scheme）
BazhouWeather/
  App/                         App 入口
  Models/                      Place、响应结构、对比数据抽象
  Services/                    Open-Meteo/国内数据源、WeatherKit、定位、Keychain
  ViewModels/                  状态、收藏、对比数据组装
  Views/                       主界面、动态天气背景、对比卡、图表、搜索、设置、分钟降雨
  Utilities/                   天气代码/格式化
  Shared/                      主 App 与小组件共享（App Group 当前城市）
  Assets.xcassets              App 图标与强调色
  Info.plist                   定位权限说明等
  BazhouWeather.entitlements   WeatherKit + App Group entitlement
BazhouWeatherWidget/           WidgetKit 小组件 extension
  BazhouWeatherWidgetBundle.swift  小组件入口
  BazhouWeatherWidget.swift        小组件配置（四种尺寸）
  WeatherWidgetProvider.swift      Timeline + Open-Meteo 取数（含逐小时降水）
  WeatherWidgetViews.swift         小/中/锁屏视图、降雨柱状图
  Info.plist / *.entitlements      extension 声明与 App Group
.github/workflows/build.yml    未签名 IPA 打包（含小组件嵌入校验）
```

对比列表统一抽象为 `ComparisonEntry`，以后新增数据源只需在服务层产出一行即可。

## 开源协议

MIT，见 [LICENSE](LICENSE)。
