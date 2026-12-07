//
//  SequenceStep.swift
//  AutoClicker
//
//  多点序列里的一步，以及把真实鼠标操作整理成步骤的录制逻辑
//

import Foundation
import CoreGraphics

/// 拖拽轨迹上的一个采样点
struct DragSample: Codable, Equatable {
    /// AppKit 全局坐标
    var x: Double
    var y: Double
    /// 距离按下鼠标的时间（秒）
    var time: TimeInterval

    var point: CGPoint { CGPoint(x: x, y: y) }
}

/// 序列里的一步：点击、拖拽或滚动。手动添加和录制得到的是同一种东西。
struct SequenceStep: Codable, Equatable, Identifiable {
    enum Kind: String, Codable {
        case click
        case drag
        case scroll
    }

    var id = UUID()
    var kind: Kind = .click

    /// 执行这一步之前等待的时间（秒）
    var delayBefore: TimeInterval = 0.5

    /// 位置（AppKit 全局坐标）。拖拽是按下的位置，滚动是光标所在的位置
    var position: CGPoint

    /// 点击 / 拖拽使用的按键
    var button: MouseButton = .left
    /// 连击次数（1 单击、2 双击、3 三击），仅点击使用
    var clickCount: Int = 1

    /// 拖拽轨迹，不含起点（起点是 position），最后一个采样点是松开的位置
    var dragPath: [DragSample] = []

    /// 滚动的总量（像素，符号与系统滚动事件一致）和持续时间
    var scrollDeltaX: Double = 0
    var scrollDeltaY: Double = 0
    var scrollDuration: TimeInterval = 0

    /// 这一步所在的窗口，用于"跟随窗口移动"
    var anchor: WindowAnchor?
}

// MARK: - 录制

/// 录制时收到的一次鼠标事件（已换算成 AppKit 坐标），与 NSEvent 解耦以便测试
struct RecordedEvent {
    enum Kind {
        case down
        case dragged
        case up
        case scroll
    }

    var kind: Kind
    var button: MouseButton = .left
    var location: CGPoint
    var time: TimeInterval
    /// 系统给出的连击计数（按下事件）
    var clickCount: Int = 1
    var scrollDeltaX: Double = 0
    var scrollDeltaY: Double = 0
}

/// 把一连串鼠标事件整理成步骤：
/// - 按下到松开之间几乎没动 → 点击；紧接着在同一处的连击并入上一步，变成双击 / 三击
/// - 按下后移动了 → 拖拽，保留轨迹
/// - 连续的滚轮事件（含惯性滚动）→ 合并成一次滚动
/// 每一步的等待时间是它与上一步结束之间的真实间隔。
struct SequenceRecording {
    /// 第一步之前的等待。录制开始到第一次操作之间通常是在切窗口，不能照搬
    static let firstDelay: TimeInterval = 0.5
    /// 按下到松开移动不超过这个距离算点击（像素）
    static let clickSlop: Double = 4
    /// 拖拽轨迹相邻采样点的最小间距（像素）
    static let sampleSpacing: Double = 2
    static let maxSamples = 3000
    /// 滚轮事件间隔不超过这个时间算同一次滚动（秒）
    static let scrollGap: TimeInterval = 0.25

    private(set) var steps: [SequenceStep] = []

    private var lastEnd: TimeInterval?
    private var press: Press?
    private var scroll: ScrollBurst?

    private struct Press {
        var button: MouseButton
        var start: CGPoint
        var startTime: TimeInterval
        var clickCount: Int
        var samples: [DragSample] = []
        var maxDistance: Double = 0
    }

    private struct ScrollBurst {
        var location: CGPoint
        var startTime: TimeInterval
        var lastTime: TimeInterval
        var deltaX: Double
        var deltaY: Double
    }

    /// - Parameter anchor: 查询某个位置所在的窗口；测试里传 `{ _ in nil }`
    mutating func handle(_ event: RecordedEvent, anchor: (CGPoint) -> WindowAnchor?) {
        switch event.kind {
        case .down:
            flushScroll(anchor: anchor)
            press = Press(
                button: event.button,
                start: event.location,
                startTime: event.time,
                clickCount: event.clickCount
            )

        case .dragged:
            guard var current = press, current.button == event.button else { return }

            current.maxDistance = max(current.maxDistance, distance(current.start, event.location))
            let lastPoint = current.samples.last?.point ?? current.start
            if distance(lastPoint, event.location) >= Self.sampleSpacing, current.samples.count < Self.maxSamples {
                current.samples.append(
                    DragSample(x: event.location.x, y: event.location.y, time: event.time - current.startTime)
                )
            }
            press = current

        case .up:
            guard var current = press, current.button == event.button else { return }
            press = nil
            current.maxDistance = max(current.maxDistance, distance(current.start, event.location))

            if current.maxDistance < Self.clickSlop {
                appendClick(current, anchor: anchor)
            } else {
                // 轨迹的最后一个点必须是松开的位置
                current.samples.append(
                    DragSample(x: event.location.x, y: event.location.y, time: event.time - current.startTime)
                )
                var step = SequenceStep(position: current.start)
                step.kind = .drag
                step.delayBefore = delay(before: current.startTime)
                step.button = current.button
                step.dragPath = current.samples
                step.anchor = anchor(current.start)
                steps.append(step)
            }
            lastEnd = event.time

        case .scroll:
            guard press == nil else { return }  // 按住鼠标时的滚动不记录

            if var burst = scroll, event.time - burst.lastTime <= Self.scrollGap {
                burst.lastTime = event.time
                burst.deltaX += event.scrollDeltaX
                burst.deltaY += event.scrollDeltaY
                scroll = burst
            } else {
                flushScroll(anchor: anchor)
                scroll = ScrollBurst(
                    location: event.location,
                    startTime: event.time,
                    lastTime: event.time,
                    deltaX: event.scrollDeltaX,
                    deltaY: event.scrollDeltaY
                )
            }
        }
    }

    /// 结束录制，返回全部步骤
    mutating func finish(anchor: (CGPoint) -> WindowAnchor?) -> [SequenceStep] {
        flushScroll(anchor: anchor)
        press = nil
        return steps
    }

    // MARK: - Private

    private mutating func appendClick(_ press: Press, anchor: (CGPoint) -> WindowAnchor?) {
        // 连击：系统的连击计数递增，且和上一步是同一处的同一个键 → 并入上一步
        if press.clickCount > 1,
           let last = steps.last,
           last.kind == .click,
           last.button == press.button,
           last.clickCount == press.clickCount - 1,
           distance(last.position, press.start) < Self.clickSlop * 2 {
            steps[steps.count - 1].clickCount = min(3, press.clickCount)
            return
        }

        var step = SequenceStep(position: press.start)
        step.delayBefore = delay(before: press.startTime)
        step.button = press.button
        step.anchor = anchor(press.start)
        steps.append(step)
    }

    private mutating func flushScroll(anchor: (CGPoint) -> WindowAnchor?) {
        guard let burst = scroll else { return }
        scroll = nil
        guard burst.deltaX != 0 || burst.deltaY != 0 else { return }

        var step = SequenceStep(position: burst.location)
        step.kind = .scroll
        step.delayBefore = delay(before: burst.startTime)
        step.scrollDeltaX = burst.deltaX
        step.scrollDeltaY = burst.deltaY
        step.scrollDuration = burst.lastTime - burst.startTime
        step.anchor = anchor(burst.location)
        steps.append(step)
        lastEnd = burst.lastTime
    }

    /// 距离上一步结束的时间，精确到毫秒
    private func delay(before startTime: TimeInterval) -> TimeInterval {
        guard let lastEnd else { return Self.firstDelay }
        return (max(0.02, startTime - lastEnd) * 1000).rounded() / 1000
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
        let dx = a.x - b.x
        let dy = a.y - b.y
        return (dx * dx + dy * dy).squareRoot()
    }
}
