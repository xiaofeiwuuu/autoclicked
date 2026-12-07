//
//  SyntheticMouse.swift
//  AutoClicker
//
//  发送合成的鼠标事件：点击、拖拽、滚动
//

import AppKit
import CoreGraphics

/// 所有合成鼠标事件都从这里发出。位置一律是 Quartz 全局坐标（原点在主显示器左上角）。
enum SyntheticMouse {

    /// 写进每个合成事件的标记，用来和用户的真实操作区分开。
    /// 紧急停止靠"晃动鼠标"识别，回放一段来回拖拽时不能把自己发的事件当成用户在晃。
    static let userDataTag: Int64 = 0x41434C4B  // "ACLK"

    /// 双击 / 三击中相邻两次点击的间隔（秒）
    static let multiClickGap: TimeInterval = 0.06

    /// 滚动分成多次小事件发出的间隔（秒）
    private static let scrollTick: TimeInterval = 0.016

    static func isSynthetic(_ event: NSEvent) -> Bool {
        event.cgEvent?.getIntegerValueField(.eventSourceUserData) == userDataTag
    }

    // MARK: - 点击

    /// 发送一次完整的点击（单击 / 双击 / 三击）
    /// - Parameter hold: 按下到抬起之间保持的时间（秒），0 表示立即抬起
    static func click(at position: CGPoint, button: MouseButton, count: Int, hold: TimeInterval) async throws {
        let (down, up) = button.eventTypes

        for clickState in 1...max(1, count) {
            if clickState > 1 {
                try await Task.sleep(for: .seconds(multiClickGap), tolerance: .zero)
            }

            // clickState 必须逐次递增（1、2、3），系统才会识别为双击 / 三击
            post(down, at: position, button: button, clickState: Int64(clickState))
            if hold > 0 {
                // 即使在保持期间被取消，也必须继续发出抬起事件，否则按键会一直处于按下状态
                try? await Task.sleep(for: .seconds(hold), tolerance: .zero)
            }
            post(up, at: position, button: button, clickState: Int64(clickState))

            try Task.checkCancellation()
        }
    }

    // MARK: - 拖拽

    /// 按住按键沿轨迹移动后松开
    /// - Parameter path: 轨迹上的点及其距离按下的时间，最后一个点是松开的位置
    static func drag(
        from start: CGPoint,
        path: [(point: CGPoint, time: TimeInterval)],
        button: MouseButton
    ) async throws {
        let (down, up) = button.eventTypes

        post(down, at: start, button: button)

        var previousPoint = start
        var previousTime: TimeInterval = 0
        for sample in path {
            // 被取消就不再走完轨迹，但下面的抬起事件一定要发
            if Task.isCancelled { break }

            let wait = sample.time - previousTime
            if wait > 0 {
                try? await Task.sleep(for: .seconds(wait), tolerance: .zero)
            }
            post(
                button.dragEventType,
                at: sample.point,
                button: button,
                delta: CGVector(dx: sample.point.x - previousPoint.x, dy: sample.point.y - previousPoint.y)
            )
            previousPoint = sample.point
            previousTime = sample.time
        }

        post(up, at: previousPoint, button: button)

        try Task.checkCancellation()
    }

    // MARK: - 滚动

    /// 把光标移到指定位置，在给定时间内滚动指定的量
    static func scroll(at position: CGPoint, deltaX: Double, deltaY: Double, duration: TimeInterval) async throws {
        // 滚动作用在光标所在的位置，先把光标移过去
        post(.mouseMoved, at: position, button: .left)
        try await Task.sleep(for: .seconds(0.03), tolerance: .zero)

        let ticks = max(1, Int((duration / scrollTick).rounded()))
        var sentX = 0
        var sentY = 0

        for tick in 1...ticks {
            // 按累计量取整，保证总量和录制的一致
            let targetX = Int((deltaX * Double(tick) / Double(ticks)).rounded())
            let targetY = Int((deltaY * Double(tick) / Double(ticks)).rounded())
            let stepX = targetX - sentX
            let stepY = targetY - sentY
            sentX = targetX
            sentY = targetY

            if stepX != 0 || stepY != 0,
               let event = CGEvent(
                   scrollWheelEvent2Source: nil,
                   units: .pixel,
                   wheelCount: 2,
                   wheel1: Int32(stepY),
                   wheel2: Int32(stepX),
                   wheel3: 0
               ) {
                event.setIntegerValueField(.eventSourceUserData, value: userDataTag)
                event.post(tap: .cghidEventTap)
            }

            if tick < ticks {
                try await Task.sleep(for: .seconds(scrollTick), tolerance: .zero)
            }
        }
    }

    // MARK: - Private

    private static func post(
        _ type: CGEventType,
        at position: CGPoint,
        button: MouseButton,
        clickState: Int64 = 1,
        delta: CGVector = .zero
    ) {
        guard let event = CGEvent(
            mouseEventSource: nil,
            mouseType: type,
            mouseCursorPosition: position,
            mouseButton: button.cgMouseButton
        ) else {
            return
        }

        event.setIntegerValueField(.mouseEventClickState, value: clickState)
        event.setIntegerValueField(.eventSourceUserData, value: userDataTag)
        if delta != .zero {
            // 有些应用（画布、游戏）靠位移量而不是位置来处理拖拽
            event.setIntegerValueField(.mouseEventDeltaX, value: Int64(delta.dx.rounded()))
            event.setIntegerValueField(.mouseEventDeltaY, value: Int64(delta.dy.rounded()))
        }
        event.post(tap: .cghidEventTap)
    }
}
