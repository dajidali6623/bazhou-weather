import Foundation
import SwiftUI

/// 体感温度估算（Steadman/BOM 公式）：数据源不给体感时
/// 用气温+湿度+风速算，不拿最高/最低冒充。湿度为百分比，风速 km/h。
enum ApparentTemperature {
    static func estimate(temperature: Double?, humidityPercent: Double?,
                         windKmh: Double?) -> Double? {
        guard let temperature, let humidityPercent else { return nil }
        let rh = min(max(humidityPercent, 0), 100)
        let vapour = rh / 100 * 6.105
            * exp(17.27 * temperature / (237.7 + temperature))
        let windMs = max(windKmh ?? 0, 0) / 3.6
        return temperature + 0.33 * vapour - 0.70 * windMs - 4.0
    }
}

/// WMO 天气代码 → 中文描述与 SF Symbol。
enum WeatherCodeInfo {
    static func text(_ code: Int?) -> String {
        switch code {
        case 0: return "晴"
        case 1: return "大部晴朗"
        case 2: return "多云"
        case 3: return "阴"
        case 45, 48: return "雾"
        case 49: return "雾霾"
        case 50: return "浮尘"
        case 101: return "扬沙"
        case 102: return "沙尘暴"
        case 103: return "大风"
        case 104: return "沙尘"
        case 105: return "强沙尘暴"
        case 51, 53, 55: return "毛毛雨"
        case 56, 57: return "冻毛毛雨"
        case 61: return "小雨"
        case 63: return "中雨"
        case 65: return "大雨"
        case 66, 67: return "冻雨"
        case 71: return "小雪"
        case 73: return "中雪"
        case 75: return "大雪"
        case 77: return "雪粒"
        case 80: return "阵雨"
        case 81: return "较强阵雨"
        case 82: return "暴雨"
        case 85, 86: return "阵雪"
        case 95: return "雷阵雨"
        case 96, 99: return "雷阵雨伴冰雹"
        default: return "—"
        }
    }

    static func symbol(_ code: Int?, isDay: Bool = true) -> String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 49: return isDay ? "sun.haze.fill" : "moon.haze.fill"
        case 50, 101, 104: return isDay ? "sun.haze.fill" : "moon.haze.fill"
        case 102, 105: return "wind"
        case 103: return "wind"
        case 51, 53, 55, 56, 57: return "cloud.drizzle.fill"
        case 61, 63, 66, 67, 80, 81: return "cloud.rain.fill"
        case 65, 82: return "cloud.heavyrain.fill"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }
}

/// 背景场景判定（主 App 与小组件共用）：背景只跟当前实际状况，
/// 未来降水不提前切场景，AQI 高本身也不切雾霾（只有数据源真报霾、
/// 代码 49 才用雾霾词/图标/背景）。
enum WeatherSceneResolver {
    static let rainCodes: Set<Int> = [51, 53, 55, 56, 57, 61, 63, 65, 66, 67,
                                       80, 81, 82, 95, 96, 99]
    static let snowCodes: Set<Int> = [71, 73, 75, 77, 85, 86]

    static func isPrecipitation(_ code: Int?) -> Bool {
        guard let code else { return false }
        return rainCodes.contains(code) || snowCodes.contains(code)
    }

    /// - Parameters:
    ///   - currentCode: 当前天气代码。
    ///   - upcomingCodes: 未来逐小时天气代码（不含当前小时，取前 6 小时判定）。
    ///   - upcomingProbabilities: 对应小时降水概率（%），可空。
    ///   - upcomingTemperatures: 对应小时温度（℃），概率很高但代码非降水时
    ///     用来区分雨/雪（≤1℃ 按雪）。
    ///   - usAQI: US AQI；只作空气质量展示，绝不据此切雾霾背景。
    /// - Returns: 背景应使用的天气代码。
    static func effectiveCode(currentCode: Int?,
                              upcomingCodes: [Int?] = [],
                              upcomingProbabilities: [Double?] = [],
                              upcomingTemperatures: [Double?] = [],
                              usAQI: Double? = nil) -> Int? {
        // 背景跟随实际天气（da 定版）：只看当前状况，
        // 未来降水/AQI 高都不提前切场景，头部词与背景永远一致。
        _ = (upcomingCodes, upcomingProbabilities, upcomingTemperatures, usAQI)
        return currentCode
    }
}

/// 统一天气图标：SF Symbols palette 分层配色，接近苹果天气观感。
/// 太阳黄、云灰蓝、雨蓝、雪浅蓝、雷黄、雾灰；禁止统一单色染色。
/// 主 App 与小组件共用（本文件同时编入两个 target）。
struct WeatherIcon: View {
    var code: Int?
    var isDay: Bool = true
    var size: CGFloat = 20
    /// 浅底（小组件多云/阴/雪/雾霾）时云体加深，避免浅云贴浅底看不清；
    /// 主 App 深色背景默认浅云，不受影响。
    var onLightBackground: Bool = false

    var body: some View {
        Image(systemName: WeatherCodeInfo.symbol(code, isDay: isDay))
            .font(.system(size: size))
            .symbolRenderingMode(.palette)
            .foregroundStyle(primary, secondary, tertiary)
            .accessibilityHidden(true)
    }

    private var cloud: Color {
        onLightBackground ? Color(red: 0.42, green: 0.53, blue: 0.66)
                          : Color(red: 0.82, green: 0.88, blue: 0.94)
    }
    private var sun: Color { Color(red: 1.0, green: 0.72, blue: 0.10) }
    private var rain: Color {
        onLightBackground ? Color(red: 0.10, green: 0.42, blue: 0.85)
                          : Color(red: 0.40, green: 0.72, blue: 1.0)
    }

    /// palette 第一层：多数符号是云体，晴/夜是日/月本体。
    private var primary: Color {
        switch code {
        // sun.haze/moon.haze 第一层是雾线：照苹果白色，中灰底上对比清楚
        case 49, 50, 101, 104: return .white
        case 102, 103, 105: return Color(red: 0.85, green: 0.78, blue: 0.62)
        case 0, 1: return isDay ? sun : Color(red: 0.98, green: 0.85, blue: 0.45)
        case 45, 48: return onLightBackground ? Color(red: 0.45, green: 0.50, blue: 0.55) : Color(red: 0.80, green: 0.83, blue: 0.86)
        default: return cloud
        }
    }

    /// palette 第二层：太阳/月亮、雨滴、雪花、雾线、星星。
    private var secondary: Color {
        switch code {
        case 0, 1: return isDay ? Color(red: 1.0, green: 0.55, blue: 0.10)
                                 : Color(red: 0.85, green: 0.80, blue: 0.55)
        // 第二层是太阳/月亮：照苹果金黄
        case 49, 50, 101, 104: return Color(red: 1.0, green: 0.75, blue: 0.05)
        case 102, 103, 105: return Color(red: 0.92, green: 0.85, blue: 0.68)
        case 2: return isDay ? sun : Color(red: 0.98, green: 0.85, blue: 0.45)
        case 45, 48: return onLightBackground ? Color(red: 0.38, green: 0.43, blue: 0.48) : Color(red: 0.78, green: 0.81, blue: 0.84)
        case 71, 73, 75, 77, 85, 86: return onLightBackground ? Color(red: 0.15, green: 0.55, blue: 0.90) : Color(red: 0.55, green: 0.82, blue: 0.98)
        case 95, 96, 99: return Color(red: 1.0, green: 0.80, blue: 0.15)
        default: return rain
        }
    }

    /// palette 第三层：雷雨的雨滴等。
    private var tertiary: Color { rain }
}

/// 彩云 skycon 代码 → 中文。
enum CaiyunSkycon {
    static func text(_ value: String?) -> String? {
        switch value {
        case "CLEAR_DAY", "CLEAR_NIGHT": return "晴"
        case "PARTLY_CLOUDY_DAY", "PARTLY_CLOUDY_NIGHT": return "多云"
        case "CLOUDY": return "阴"
        case "LIGHT_RAIN": return "小雨"
        case "MODERATE_RAIN": return "中雨"
        case "HEAVY_RAIN": return "大雨"
        case "STORM_RAIN": return "暴雨"
        case "FOG": return "雾"
        case "LIGHT_SNOW": return "小雪"
        case "MODERATE_SNOW": return "中雪"
        case "HEAVY_SNOW": return "大雪"
        case "STORM_SNOW": return "暴雪"
        case "DUST": return "浮尘"
        case "SAND": return "沙尘"
        case "WIND": return "大风"
        case "LIGHT_HAZE", "MODERATE_HAZE", "HEAVY_HAZE", "HAZE": return "霾"
        default: return value
        }
    }

    /// 彩云 skycon → WMO 天气代码，复用现有图标/背景/文案体系。
    static func weatherCode(_ value: String?) -> Int? {
        switch value {
        case "CLEAR_DAY", "CLEAR_NIGHT": return 0
        case "PARTLY_CLOUDY_DAY", "PARTLY_CLOUDY_NIGHT": return 2
        case "CLOUDY": return 3
        case "LIGHT_RAIN": return 61
        case "MODERATE_RAIN": return 63
        case "HEAVY_RAIN": return 65
        case "STORM_RAIN": return 82
        case "FOG": return 45
        case "LIGHT_HAZE", "MODERATE_HAZE", "HEAVY_HAZE", "HAZE": return 49
        case "DUST": return 50
        case "SAND": return 104
        case "LIGHT_SNOW": return 71
        case "MODERATE_SNOW": return 73
        case "HEAVY_SNOW", "STORM_SNOW": return 75
        case "WIND": return 103
        default: return nil
        }
    }

    static func isNight(_ value: String?) -> Bool {
        value?.hasSuffix("_NIGHT") == true
    }

    /// 某时刻是否白天：skycon 带 _DAY/_NIGHT 后缀以源为准；
    /// 阴/雨/霾等无后缀的按日出日落近似算，不能默认白天
    /// （否则夜间雾霾图标会是太阳）。
    static func isDay(_ value: String?, date: Date,
                      latitude: Double, longitude: Double) -> Bool {
        if value?.hasSuffix("_NIGHT") == true { return false }
        if value?.hasSuffix("_DAY") == true { return true }
        return SolarDaylight.isDay(date: date, latitude: latitude,
                                   longitude: longitude)
    }
}

/// 腾讯位置天气描述文字 → WMO 天气代码，复用现有图标/背景/文案体系。
/// 描述表见腾讯位置服务天气文档（晴/多云/阴/阵雨/雷阵雨/小雨…/雾/霾等）。
enum TencentWeather {
    static func weatherCode(_ text: String?) -> Int? {
        guard let text else { return nil }
        switch text {
        case "晴", "晴天": return 0
        case "多云", "晴间多云": return 2
        case "阴": return 3
        case "阵雨": return 80
        case "雷阵雨": return 95
        case "雷阵雨伴有冰雹", "雷阵雨并伴有冰雹": return 96
        case "雨夹雪", "冻雨": return 66
        case "小雨", "小到中雨": return 61
        case "中雨", "中到大雨": return 63
        case "大雨", "大到暴雨": return 65
        case "暴雨", "大暴雨", "特大暴雨",
             "暴雨到大暴雨", "大暴雨到特大暴雨": return 82
        case "阵雪": return 85
        case "小雪", "小到中雪": return 71
        case "中雪", "中到大雪": return 73
        case "大雪", "暴雪", "大到暴雪": return 75
        case "雾", "浓雾", "强浓雾", "大雾", "特强浓雾": return 45
        case "霾", "轻度霾", "中度霾", "重度霾", "严重霾": return 49
        case "浮尘": return 50
        case "扬沙": return 101
        case "沙尘暴": return 102
        case "强沙尘暴": return 105
        case "沙尘": return 104
        case "大风": return 103
        case "雨": return 61
        case "雪": return 73
        default: return nil
        }
    }

    /// 风向描述（如「东北风」）→ 角度；无持续风向/旋转风为 nil。
    static func windDirectionDegrees(_ text: String?) -> Double? {
        // 高德风向不带「风」字（如「东北」），统一补齐再匹配。
        let normalized = text.map { $0.hasSuffix("风") ? $0 : $0 + "风" }
        switch normalized {
        case "北风": return 0
        case "东北风": return 45
        case "东风": return 90
        case "东南风": return 135
        case "南风": return 180
        case "西南风": return 225
        case "西风": return 270
        case "西北风": return 315
        default: return nil
        }
    }

    /// 风力描述（如「4-5级」「4级」「微风」）→ 近似风速 km/h（蒲福等级中值）。
    static func windSpeedKmh(_ text: String?) -> Double? {
        guard let text else { return nil }
        if text.contains("微风") || text.contains("无风") { return 2 }
        let levels = text.split(whereSeparator: { !$0.isNumber })
            .compactMap { Double($0) }
        guard let first = levels.first else { return nil }
        let level = levels.count > 1 ? (first + levels[1]) / 2 : first
        // 蒲福等级 → km/h 中值（0~12 级）
        let mids: [Double] = [0, 3, 8, 15, 24, 33, 44, 55, 68, 81, 95, 110, 125]
        let index = min(max(Int(level.rounded()), 0), mids.count - 1)
        return mids[index]
    }
}

/// PM 浓度 → US AQI（EPA 断点）。界面标的是 US AQI，
/// 国内源给的国标 AQI 数值不能直接套，按 PM2.5/PM10 浓度换算。
enum USAQI {
    static func fromPM(pm25: Double?, pm10: Double?) -> Double? {
        [pm25.flatMap(fromPM25), pm10.flatMap(fromPM10)]
            .compactMap { $0 }.max()
    }

    private static func fromPM25(_ c: Double) -> Double? {
        interpolate(c, [(0, 12.0, 0, 50), (12.1, 35.4, 51, 100),
                        (35.5, 55.4, 101, 150), (55.5, 150.4, 151, 200),
                        (150.5, 250.4, 201, 300), (250.5, 350.4, 301, 400),
                        (350.5, 500.4, 401, 500)])
    }

    private static func fromPM10(_ c: Double) -> Double? {
        interpolate(c, [(0, 54, 0, 50), (55, 154, 51, 100),
                        (155, 254, 101, 150), (255, 354, 151, 200),
                        (355, 424, 201, 300), (425, 504, 301, 400),
                        (505, 604, 401, 500)])
    }

    private static func interpolate(
        _ c: Double,
        _ breakpoints: [(Double, Double, Double, Double)]) -> Double? {
        guard c >= 0 else { return nil }
        for (low, high, aqiLow, aqiHigh) in breakpoints where c <= high {
            guard high > low else { return aqiHigh }
            return aqiLow + (aqiHigh - aqiLow) * (c - low) / (high - low)
        }
        return 500
    }
}

enum Format {
    /// 温度：四舍五入到整数，如 12°；nil 显示 —。
    static func temp(_ value: Double?) -> String {
        guard let value, value.isFinite, abs(value) < 100 else { return "—" }
        return "\(Int(value.rounded()))°"
    }

    /// 带一位小数的温度，如 4.8°（头部大温度用）。
    static func tempDecimal(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.1f°", value)
    }

    /// 带一位小数的温度差，如 2.5°。
    static func spread(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.1f°", value)
    }

    static func percent(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        return "\(Int(min(max(value, 0), 100).rounded()))%"
    }

    /// 降水量 mm，如 0.9mm；微量（<0.1mm）保留两位小数如 0.03mm，
    /// 不写成 0mm，避免毛毛雨看着像没下。
    static func mm(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        if value <= 0 { return "0mm" }
        if value < 0.1 { return String(format: "%.2fmm", value) }
        return String(format: "%.1fmm", value)
    }

    /// 降水量柱状图刻度上限：按峰值取整档（1/2/5/10mm…），柱高=降水量/上限。
    static func precipitationCeiling(maxAmount: Double) -> Double {
        if maxAmount <= 1 { return 1 }
        if maxAmount <= 2 { return 2 }
        if maxAmount <= 5 { return 5 }
        if maxAmount <= 10 { return 10 }
        return (maxAmount / 10).rounded(.up) * 10
    }

    /// 风向角度 → 十六方位中文。
    static func windDirection(_ degrees: Double?) -> String {
        guard let degrees, degrees.isFinite else { return "—" }
        let names = ["北", "北东北", "东北", "东东北", "东", "东东南", "东南", "南东南",
                     "南", "南西南", "西南", "西西南", "西", "西西北", "西北", "北西北"]
        let index = Int((degrees.truncatingRemainder(dividingBy: 360) + 360 + 11.25) / 22.5) % 16
        return names[index] + "风"
    }

    /// 风速 km/h → 蒲福风力等级（0~12 级）。
    static func beaufortLevel(kmh: Double?) -> Int? {
        guard let kmh else { return nil }
        let thresholds: [Double] = [1, 6, 12, 20, 29, 39, 50, 62, 75, 89, 103, 118]
        return thresholds.filter { kmh >= $0 }.count
    }

    static func beaufortText(kmh: Double?) -> String {
        guard let level = beaufortLevel(kmh: kmh) else { return "—" }
        return "\(level)级"
    }

    /// AQI 数值区间 → 等级文字。数值区间与中国 AQI 分级区间一致，
    /// 但本 App 的数值是 US AQI 口径（见空气质量卡片注明），不等同中国监测 AQI。
    /// US AQI 等级词（国外标准口径，da 2026-12-28 定版：数据用国内、标准用国外）。
    static func aqiLevel(_ value: Double?) -> String {
        guard let value else { return "—" }
        switch value {
        case ..<51: return "良好"
        case ..<101: return "中等"
        case ..<151: return "对敏感人群不健康"
        case ..<201: return "不健康"
        case ..<301: return "非常不健康"
        default: return "危险"
        }
    }

    /// 速览小卡短等级词（US 标准），长词会截断。
    static func aqiLevelShort(_ value: Double?) -> String {
        guard let value else { return "—" }
        switch value {
        case ..<51: return "良好"
        case ..<101: return "中等"
        case ..<151: return "敏感"
        case ..<201: return "不健康"
        case ..<301: return "很不健康"
        default: return "危险"
        }
    }

    static func uvLevel(_ value: Double?) -> String {
        guard let value else { return "—" }
        switch value {
        case ..<3: return "低"
        case ..<6: return "中等"
        case ..<8: return "高"
        case ..<11: return "很高"
        default: return "极高"
        }
    }
}

/// Open-Meteo 返回的是当地墙钟时间字符串（如 2026-12-22T08:00），
/// 需配合响应里的时区解析成绝对时间。
enum APIDate {
    /// DateFormatter 创建很贵且逐小时/逐日每行都调用，缓存复用（加锁保线程安全）。
    private static var cache: [String: DateFormatter] = [:]
    private static let lock = NSLock()

    private static func formatter(format: String, locale: String,
                                  timeZone: TimeZone) -> DateFormatter {
        let key = "\(format)|\(locale)|\(timeZone.identifier)"
        lock.lock(); defer { lock.unlock() }
        if let cached = cache[key] { return cached }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: locale)
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        cache[key] = formatter
        return formatter
    }

    static func parse(_ string: String, timeZone: TimeZone) -> Date? {
        let format = string.contains("T") ? "yyyy-MM-dd'T'HH:mm" : "yyyy-MM-dd"
        let formatter = formatter(format: format, locale: "en_US_POSIX", timeZone: timeZone)
        lock.lock(); defer { lock.unlock() }
        return formatter.date(from: string)
    }

    static func hourLabel(_ date: Date, timeZone: TimeZone) -> String {
        string(date, format: "HH时", timeZone: timeZone)
    }

    /// 只显示小时数字（半宽小卡迷你柱等窄位置用，避免「16时」截断）。
    static func hourNumber(_ date: Date, timeZone: TimeZone) -> String {
        string(date, format: "H", timeZone: timeZone)
    }

    static func timeLabel(_ date: Date?, timeZone: TimeZone) -> String {
        guard let date else { return "—" }
        return string(date, format: "HH:mm", timeZone: timeZone)
    }

    static func weekdayLabel(_ date: Date, timeZone: TimeZone, isToday: Bool) -> String {
        if isToday { return "今天" }
        return string(date, format: "EEE", timeZone: timeZone)
    }

    static func dateLabel(_ date: Date, timeZone: TimeZone) -> String {
        string(date, format: "M月d日", timeZone: timeZone)
    }

    private static func string(_ date: Date, format: String,
                               timeZone: TimeZone) -> String {
        let formatter = formatter(format: format, locale: "zh_CN", timeZone: timeZone)
        lock.lock(); defer { lock.unlock() }
        return formatter.string(from: date)
    }
}

extension Array {
    /// 安全下标：越界返回 nil，避免接口数组长度不一致时崩溃。
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

/// 日出日落近似判定（NOAA 太阳位置简化式，误差几分钟）：
/// 腾讯/高德不给日出日落时，用经纬度+时刻算昼夜，
/// 不再写死 7–19 点（冬天 7 点天没亮、夏天 19 点天还亮都会错）。
/// 主/小组件当前图标与背景另随系统外观（见各自视图），
/// 这里只决定逐小时等「那个时刻」的图标昼夜。
enum SolarDaylight {
    static func isDay(date: Date, latitude: Double, longitude: Double) -> Bool {
        // 太阳高度角 > -0.833°（日出日落定义含折射）视为白天。
        let rad = Double.pi / 180
        let julian = date.timeIntervalSince1970 / 86400 + 2440587.5
        let n = julian - 2451545.0
        let meanLongitude = (280.460 + 0.9856474 * n).truncatingRemainder(dividingBy: 360)
        let meanAnomaly = (357.528 + 0.9856003 * n) * rad
        let eclipticLongitude = (meanLongitude
            + 1.915 * sin(meanAnomaly) + 0.020 * sin(2 * meanAnomaly)) * rad
        let obliquity = 23.439 * rad
        let declination = asin(sin(obliquity) * sin(eclipticLongitude))
        let rightAscension = atan2(cos(obliquity) * sin(eclipticLongitude),
                                   cos(eclipticLongitude))
        let gmst = (18.697374558 + 24.06570982441908 * n)
            .truncatingRemainder(dividingBy: 24)
        let localSidereal = (gmst * 15 + longitude) * rad
        var hourAngle = localSidereal - rightAscension
        while hourAngle > Double.pi { hourAngle -= 2 * Double.pi }
        while hourAngle < -Double.pi { hourAngle += 2 * Double.pi }
        let lat = latitude * rad
        let altitude = asin(sin(declination) * sin(lat)
                            + cos(declination) * cos(lat) * cos(hourAngle))
        return altitude > -0.833 * rad
    }
}
