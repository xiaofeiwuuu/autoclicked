//
//  ClickerEngine.swift
//  AutoClicker
//
//  核心点击引擎 - 按配置重复点击，或回放一串步骤
//

import Foundation
import CoreGraphics
import Combine

@MainActor
final class ClickerEngine: ObservableObject {

    // MARK: - Published Properties

    @Published private(set) var isRunning: Bool = false
    /// 已执行的动作数（重复点击模式下是点击次数，序列模式下是已执行的步骤数）
    @Published private(set) var clickedCount: Int = 0

    // MARK: - Private Properties

    /// 后台点击循环。发布属性只在主线程修改，点击循环只使用启动时的配置。
    private var clickTask: Task<Void, Never>?

    // MARK: - Public Methods

    /// 按给定配置开始自动点击。配置在整个运行期间不变，要改配置需先停止再重新开始。
    func start(with config: ClickConfiguration) {
        guard !isRunning else { return }
        guard config.isValid() else { return }

        isRunning = true
        clickedCount = 0

        clickTask = Task.detached(priority: .userInitiated) { [weak self] in
            var run = ClickRun(config: config)
            do {
                try await run.execute { total in
                    await self?.recordClick(total: total)
                }
            } catch {
                return  // 已被取消
            }
            await self?.finishRun()
        }
    }

    /// 停止自动点击
    func stop() {
        guard isRunning else { return }

        isRunning = false
        clickTask?.cancel()
        clickTask = nil
    }

    // MARK: - Private Methods

    /// 更新计数（已取消的旧循环不允许再写入）
    private func recordClick(total: Int) {
        guard !Task.isCancelled else { return }
        clickedCount = total
    }

    /// 达到次数 / 时长，或目标窗口已关闭后自然结束
    private func finishRun() {
        guard !Task.isCancelled else { return }
        isRunning = false
        clickTask = nil
    }

    // MARK: - Deinit

    deinit {
        clickTask?.cancel()
    }
}

// MARK: - 一次运行

/// 一次运行的全部状态，只在后台点击任务里使用。
/// `execute` 正常返回表示自然结束；被取消时抛出 CancellationError。
private struct ClickRun {
    let config: ClickConfiguration

    private var humanizer: ClickHumanizer
    private var trackers: [String: WindowAnchorTracker] = [:]
    private let deadline: ContinuousClock.Instant?
    private var done = 0

    init(config: ClickConfiguration) {
        self.config = config
        self.humanizer = ClickHumanizer(configuration: config)
        self.deadline = config.maxDuration > 0
            ? ContinuousClock.now.advanced(by: .seconds(config.maxDuration))
            : nil
    }

    mutating func execute(onAction: (Int) async -> Void) async throws {
        switch config.clickMode {
        case .sequence:
            try await runSequence(onAction: onAction)
        case .fixed, .followMouse, .randomArea:
            try await runRepeating(onAction: onAction)
        }
    }

    // MARK: - 重复点击

    private mutating func runRepeating(onAction: (Int) async -> Void) async throws {
        while config.clickCount == 0 || done < config.clickCount {
            // 每次点击都重新生成间隔和按下时长；按下时长算在间隔之内
            let interval = humanizer.nextInterval()
            let hold = humanizer.nextHoldDuration(within: interval)

            guard try await wait(interval - hold) else { return }
            guard let offset = windowOffset(for: config.windowAnchor) else { return }

            try await SyntheticMouse.click(
                at: quartzPoint(humanizer.nextPosition(), offset: offset),
                button: config.mouseButton,
                count: config.clickType.clickCount,
                hold: hold
            )

            done += 1
            await onAction(done)
        }
    }

    // MARK: - 序列回放

    /// 一轮一轮地回放步骤。序列模式下 clickCount 是轮数，intervalMs 是两轮之间的间隔。
    private mutating func runSequence(onAction: (Int) async -> Void) async throws {
        guard !config.steps.isEmpty else { return }

        var round = 0
        while config.clickCount == 0 || round < config.clickCount {
            if round > 0 {
                guard try await wait(humanizer.nextInterval()) else { return }
            }

            for step in config.steps {
                let delay = humanizer.humanizedDelay(step.delayBefore)
                let hold = step.kind == .click ? humanizer.nextHoldDuration(within: delay) : 0

                guard try await wait(delay - hold) else { return }
                guard let offset = windowOffset(for: step.anchor) else { return }

                switch step.kind {
                case .click:
                    try await SyntheticMouse.click(
                        at: quartzPoint(humanizer.jittered(step.position), offset: offset),
                        button: step.button,
                        count: step.clickCount,
                        hold: hold
                    )

                case .drag:
                    try await SyntheticMouse.drag(
                        from: quartzPoint(step.position, offset: offset),
                        path: step.dragPath.map { (quartzPoint($0.point, offset: offset), $0.time) },
                        button: step.button
                    )

                case .scroll:
                    try await SyntheticMouse.scroll(
                        at: quartzPoint(step.position, offset: offset),
                        deltaX: step.scrollDeltaX,
                        deltaY: step.scrollDeltaY,
                        duration: step.scrollDuration
                    )
                }

                done += 1
                await onAction(done)
            }

            round += 1
        }
    }

    // MARK: - 公共部分

    /// 等待一段时间。返回 false 表示运行时长已到，应当结束。
    /// 赶不上截止时间时只等到截止时间，不再多做一个动作。
    private func wait(_ seconds: TimeInterval) async throws -> Bool {
        let wait = Duration.seconds(max(0.001, seconds))

        if let deadline {
            let remaining = deadline - ContinuousClock.now
            if remaining <= wait {
                if remaining > .zero {
                    try await Task.sleep(for: remaining, tolerance: .zero)
                }
                return false
            }
        }

        try await Task.sleep(for: wait, tolerance: .zero)
        return true
    }

    /// 目标窗口自选取以来的位移（Quartz 坐标）。没有绑定窗口时是零；窗口已关闭时返回 nil，
    /// 调用方应当结束运行，而不是往原来的位置盲点。
    private mutating func windowOffset(for anchor: WindowAnchor?) -> CGPoint? {
        guard let anchor else { return .zero }

        // 同一个窗口在录制过程中可能被移动过，所以按"窗口 + 选取时的位置"区分
        let key = "\(anchor.windowID)|\(anchor.origin.x)|\(anchor.origin.y)"
        var tracker = trackers[key] ?? WindowAnchorTracker(anchor: anchor)
        let offset = tracker.currentOffset()
        trackers[key] = tracker
        return offset
    }

    /// 配置里的 AppKit 坐标 → 发事件用的 Quartz 坐标，并加上窗口位移
    private func quartzPoint(_ appKitPoint: CGPoint, offset: CGPoint) -> CGPoint {
        let point = ScreenGeometry.quartzPoint(fromAppKit: appKitPoint)
        return CGPoint(x: point.x + offset.x, y: point.y + offset.y)
    }
}
