//
//  EmergencyStopMonitor.swift
//  AutoClicker
//
//  紧急停止 - 不需要记住快捷键也能停下来
//

import AppKit

/// 识别"快速左右晃动鼠标"。
///
/// 只看水平方向的硬件位移量：光标被点击拉回原位不影响位移量，所以固定位置高频点击时依然有效。
/// 在时间窗口内出现足够多次"每一划都够长"的折返才算晃动，普通的移动鼠标不会触发。
struct ShakeDetector {
    /// 一划至少要这么长才算数（像素）
    var minStroke: Double = 60
    /// 反向移动超过这个距离才认为是折返，过滤手抖（像素）
    var hysteresis: Double = 10
    /// 窗口内需要的折返次数
    var requiredReversals: Int = 4
    /// 时间窗口（秒）
    var window: TimeInterval = 1.0

    private var x: Double = 0
    private var strokeStart: Double = 0
    private var extreme: Double = 0
    private var direction: Double = 0  // -1 向左，1 向右，0 未定
    private var reversalTimes: [TimeInterval] = []

    /// 输入一次水平位移，返回是否识别到晃动
    mutating func feed(deltaX: Double, at time: TimeInterval) -> Bool {
        x += deltaX

        if direction == 0 {
            if abs(x - strokeStart) >= hysteresis {
                direction = x > strokeStart ? 1 : -1
                extreme = x
            }
            return false
        }

        if (x - extreme) * direction > 0 {
            // 继续沿当前方向前进
            extreme = x
        } else if (extreme - x) * direction >= hysteresis {
            // 折返：上一划在 extreme 处结束
            if abs(extreme - strokeStart) >= minStroke {
                reversalTimes.append(time)
            }
            strokeStart = extreme
            direction = -direction
            extreme = x
        }

        reversalTimes.removeAll { time - $0 > window }

        if reversalTimes.count >= requiredReversals {
            reset()
            return true
        }
        return false
    }

    mutating func reset() {
        x = 0
        strokeStart = 0
        extreme = 0
        direction = 0
        reversalTimes.removeAll()
    }
}

/// 运行期间监听紧急停止手势：按 Esc，或快速左右晃动鼠标。
///
/// 只在点击 / 倒计时期间开启监听，停止后立即移除。仅在主线程使用。
/// 全局监听依赖辅助功能权限，而启动点击前本来就必须已授权。
final class EmergencyStopMonitor {

    var onTrigger: (() -> Void)?

    private var monitors: [Any] = []
    private var shakeDetector = ShakeDetector()

    func start() {
        guard monitors.isEmpty else { return }
        shakeDetector.reset()

        let mask: NSEvent.EventTypeMask = [
            .keyDown, .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged
        ]

        // 其他应用在前台时的事件
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            _ = self?.handle(event)
        }) {
            monitors.append(global)
        }

        // 本应用在前台时的事件（全局监听收不到发给自己的事件）
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let triggered = self?.handle(event) ?? false
            // 用掉触发停止的那次 Esc，避免系统提示音
            return (triggered && event.type == .keyDown) ? nil : event
        }) {
            monitors.append(local)
        }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
    }

    /// 返回这个事件是否触发了紧急停止
    private func handle(_ event: NSEvent) -> Bool {
        let triggered: Bool
        if event.type == .keyDown {
            triggered = event.keyCode == KeyCode.escape
        } else if SyntheticMouse.isSynthetic(event) {
            // 回放拖拽时自己发出的移动事件不算用户在晃鼠标
            triggered = false
        } else {
            triggered = shakeDetector.feed(deltaX: event.deltaX, at: event.timestamp)
        }

        if triggered {
            onTrigger?()
        }
        return triggered
    }

    deinit {
        stop()
    }
}
