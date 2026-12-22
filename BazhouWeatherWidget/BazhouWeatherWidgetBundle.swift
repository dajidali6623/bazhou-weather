import SwiftUI
import WidgetKit

/// 小组件入口：桌面小/中尺寸 + 锁屏小组件都在同一个 Widget 里声明。
@main
struct BazhouWeatherWidgetBundle: WidgetBundle {
    var body: some Widget {
        BazhouWeatherWidget()
    }
}
