//
//  ClickConfiguration.swift
//  AutoClicker
//
//  点击配置数据模型
//

import Foundation
import CoreGraphics
import AppKit

/// 鼠标按键类型
enum MouseButton: String, CaseIterable, Codable {
    case left
    case right
    case middle

    var cgMouseButton: CGMouseButton {
        switch self {
        case .left: return .left
        case .right: return .right
        case .middle: return .center
        }
    }

    /// 按下 / 抬起对应的事件类型
    var eventTypes: (down: CGEventType, up: CGEventType) {
        switch self {
        case .left: return (.leftMouseDown, .leftMouseUp)
        case .right: return (.rightMouseDown, .rightMouseUp)
        case .middle: return (.otherMouseDown, .otherMouseUp)
        }
    }

    /// 按住这个键移动时的事件类型
    var dragEventType: CGEventType {
        switch self {
        case .left: return .leftMouseDragged
        case .right: return .rightMouseDragged
        case .middle: return .otherMouseDragged
        }
    }

    var localizedName: String {
        switch self {
        case .left: return "left_button".localized
        case .right: return "right_button".localized
        case .middle: return "middle_button".localized
        }
    }
}

/// 点击类型
enum ClickType: String, CaseIterable, Codable {
    case single
    case double
    case triple

    var clickCount: Int {
        switch self {
        case .single: return 1
        case .double: return 2
        case .triple: return 3
        }
    }

    var localizedName: String {
        switch self {
        case .single: return "single_click".localized
        case .double: return "double_click".localized
        case .triple: return "triple_click".localized
        }
    }
}

/// 点击模式
enum ClickMode: String, CaseIterable, Codable {
    case fixed
    case followMouse
    case randomArea
    case sequence

    var localizedName: String {
        switch self {
        case .fixed: return "fixed_position".localized
        case .followMouse: return "follow_mouse".localized
        case .randomArea: return "random_area".localized
        case .sequence: return "sequence_mode".localized
        }
    }
}

/// 交给引擎执行的点击配置。由 `ClickSettings.makeConfiguration()` 在启动时生成，运行期间不变。
/// 坐标一律是 AppKit 全局坐标（见 ScreenGeometry）。
struct ClickConfiguration: Codable, Equatable {
    /// 点击间隔（毫秒）
    var intervalMs: Double = 100

    /// 点击次数（0 表示无限）
    var clickCount: Int = 0

    /// 最长运行时间（秒，0 表示不限）。从第一次点击前的等待开始计时，不含延迟启动的倒计时
    var maxDuration: TimeInterval = 0

    /// 鼠标按键
    var mouseButton: MouseButton = .left

    /// 点击类型
    var clickType: ClickType = .single

    /// 点击模式
    var clickMode: ClickMode = .fixed

    /// 固定点击位置（当 mode 为 fixed 时使用）
    var targetPosition: CGPoint = .zero

    /// 随机区域（当 mode 为 randomArea 时使用）
    var randomArea: CGRect = .zero

    /// 要依次执行的步骤（当 mode 为 sequence 时使用）。
    /// 序列模式下 clickCount 表示循环轮数，intervalMs 表示两轮之间的间隔。
    var steps: [SequenceStep] = []

    /// 跟随的目标窗口（fixed / randomArea 模式可用）。nil 表示使用绝对屏幕坐标
    var windowAnchor: WindowAnchor? = nil

    // MARK: - 人性化设置

    /// 随机延迟波动百分比 (0-100)，数值越大节奏越不规则
    /// 具体分布见 ClickHumanizer.nextInterval()
    var randomDelayPercent: Double = 0

    /// 随机坐标抖动半径（像素），仅固定位置模式使用
    /// 例如: 3 表示点击位置落在目标周围 3 像素的圆内
    var randomPositionJitter: Double = 0

    // MARK: - 验证

    /// 验证配置是否有效
    func isValid() -> Bool {
        return intervalMs > 0 && clickCount >= 0 && maxDuration >= 0
            && (clickMode != .sequence || !steps.isEmpty)
    }
}
