//
//  AutoClickerTests.swift
//  AutoClickerTests
//
//  Created by wu xiao on 2025/11/12.
//

import Testing
import CoreGraphics
import Foundation
@testable import AutoClicker

/// 固定种子的随机数发生器，让统计类测试结果可复现
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

struct ClickHumanizerTests {

    private func makeHumanizer(_ configure: (inout ClickConfiguration) -> Void) -> ClickHumanizer {
        var config = ClickConfiguration()
        configure(&config)
        return ClickHumanizer(configuration: config, rng: SeededGenerator(state: 42))
    }

    @Test func intervalIsExactWithoutVariation() {
        var humanizer = makeHumanizer { $0.intervalMs = 250 }

        for _ in 0..<50 {
            #expect(humanizer.nextInterval() == 0.25)
            #expect(humanizer.nextHoldDuration(within: 0.25) == 0)
        }
    }

    @Test func intervalStaysWithinDocumentedRange() {
        var humanizer = makeHumanizer {
            $0.intervalMs = 1000
            $0.randomDelayPercent = 20
        }

        for _ in 0..<5000 {
            let interval = humanizer.nextInterval()
            #expect(interval >= exp(-0.2) - 1e-9 && interval <= exp(0.3) + 1e-9)
        }
    }

    @Test func intervalIsCenteredOnBaseAndSkewedRight() {
        var humanizer = makeHumanizer {
            $0.intervalMs = 1000
            $0.randomDelayPercent = 50
        }

        let samples = (0..<20000).map { _ in humanizer.nextInterval() }.sorted()
        let median = samples[samples.count / 2]
        let mean = samples.reduce(0, +) / Double(samples.count)

        #expect(abs(median - 1.0) < 0.03)  // 中位数就是设定的间隔
        #expect(mean > median)             // 右偏：偶尔出现较长的停顿
    }

    @Test func consecutiveIntervalsAreCorrelated() {
        var humanizer = makeHumanizer {
            $0.intervalMs = 1000
            $0.randomDelayPercent = 50
        }

        let logs = (0..<20000).map { _ in log(humanizer.nextInterval()) }
        let mean = logs.reduce(0, +) / Double(logs.count)
        var covariance = 0.0
        var variance = 0.0
        for index in 1..<logs.count {
            covariance += (logs[index] - mean) * (logs[index - 1] - mean)
            variance += (logs[index] - mean) * (logs[index] - mean)
        }

        // 节奏有惯性：相邻间隔正相关，接近设定的相关系数
        #expect(abs(covariance / variance - ClickHumanizer.rhythmCorrelation) < 0.05)
    }

    @Test func intervalNeverDropsBelowOneMillisecond() {
        var humanizer = makeHumanizer {
            $0.intervalMs = 1
            $0.randomDelayPercent = 100
        }

        for _ in 0..<2000 {
            #expect(humanizer.nextInterval() >= 0.001)
        }
    }

    @Test func holdDurationIsHumanLikeButNeverSlowsFastClicking() {
        var relaxed = makeHumanizer {
            $0.intervalMs = 2000
            $0.randomDelayPercent = 20
        }
        var fast = makeHumanizer {
            $0.intervalMs = 10
            $0.randomDelayPercent = 20
        }

        for _ in 0..<2000 {
            let hold = relaxed.nextHoldDuration(within: 2)
            #expect(hold >= 0.03 && hold <= 0.2)
            #expect(fast.nextHoldDuration(within: 0.01) <= 0.004 + 1e-12)  // 不超过间隔的 40%
        }
    }

    @Test func fixedPositionStaysWithinJitterRadiusAndClustersAtTarget() {
        var humanizer = makeHumanizer {
            $0.clickMode = .fixed
            $0.targetPosition = CGPoint(x: 100, y: 200)
            $0.randomPositionJitter = 6
        }

        var nearCenter = 0
        let total = 5000
        for _ in 0..<total {
            let position = humanizer.nextPosition()
            let distance = hypot(position.x - 100, position.y - 200)
            #expect(distance <= 6 + 1e-9)
            if distance <= 3 { nearCenter += 1 }
        }

        // 均匀铺满圆面时只有 25% 落在半径的一半以内；高斯分布明显更集中
        #expect(Double(nearCenter) / Double(total) > 0.35)
    }

    @Test func fixedPositionIsExactWithoutJitter() {
        var humanizer = makeHumanizer {
            $0.clickMode = .fixed
            $0.targetPosition = CGPoint(x: 100, y: 200)
        }

        #expect(humanizer.nextPosition() == CGPoint(x: 100, y: 200))
    }

    @Test func randomAreaStaysInsideArea() {
        var humanizer = makeHumanizer {
            $0.clickMode = .randomArea
            $0.randomArea = CGRect(x: 100, y: 50, width: 200, height: 350)
        }

        for _ in 0..<500 {
            let position = humanizer.nextPosition()
            #expect(position.x >= 100 && position.x <= 300)
            #expect(position.y >= 50 && position.y <= 400)
        }
    }
}

struct ShakeDetectorTests {

    /// 以每步 20px、每步 10ms 的速度移动一段距离，返回是否触发
    private func move(_ detector: inout ShakeDetector, by distance: Double, time: inout TimeInterval, stepInterval: TimeInterval = 0.01) -> Bool {
        var triggered = false
        let steps = Int(abs(distance) / 20)
        for _ in 0..<steps {
            time += stepInterval
            if detector.feed(deltaX: distance > 0 ? 20 : -20, at: time) { triggered = true }
        }
        return triggered
    }

    @Test func fastLeftRightShakeTriggers() {
        var detector = ShakeDetector()
        var time: TimeInterval = 0
        var triggered = false

        for stroke in 0..<6 {
            if move(&detector, by: stroke.isMultiple(of: 2) ? 200 : -200, time: &time) { triggered = true }
        }

        #expect(triggered)
    }

    @Test func movingInOneDirectionDoesNotTrigger() {
        var detector = ShakeDetector()
        var time: TimeInterval = 0

        #expect(!move(&detector, by: 4000, time: &time))
    }

    @Test func slowBackAndForthDoesNotTrigger() {
        var detector = ShakeDetector()
        var time: TimeInterval = 0
        var triggered = false

        // 每一划 0.5 秒：窗口内凑不够折返次数
        for stroke in 0..<10 {
            if move(&detector, by: stroke.isMultiple(of: 2) ? 200 : -200, time: &time, stepInterval: 0.05) { triggered = true }
        }

        #expect(!triggered)
    }

    @Test func smallTremorDoesNotTrigger() {
        var detector = ShakeDetector()
        var triggered = false

        for step in 0..<400 {
            if detector.feed(deltaX: step.isMultiple(of: 2) ? 15 : -15, at: Double(step) * 0.005) { triggered = true }
        }

        #expect(!triggered)
    }
}

struct SequenceRecordingTests {

    private func record(_ events: [RecordedEvent]) -> [SequenceStep] {
        var recording = SequenceRecording()
        for event in events {
            recording.handle(event, anchor: { _ in nil })
        }
        return recording.finish(anchor: { _ in nil })
    }

    private func click(at point: CGPoint, time: TimeInterval, button: MouseButton = .left, clickCount: Int = 1) -> [RecordedEvent] {
        [
            RecordedEvent(kind: .down, button: button, location: point, time: time, clickCount: clickCount),
            RecordedEvent(kind: .up, button: button, location: point, time: time + 0.05)
        ]
    }

    @Test func clicksBecomeStepsWithRealGaps() {
        let steps = record(
            click(at: CGPoint(x: 100, y: 100), time: 10)
                + click(at: CGPoint(x: 300, y: 200), time: 12.05, button: .right)
        )

        #expect(steps.count == 2)
        #expect(steps[0].kind == .click && steps[0].position == CGPoint(x: 100, y: 100))
        #expect(steps[0].delayBefore == SequenceRecording.firstDelay)  // 第一步不照搬切窗口花的时间
        #expect(steps[1].button == .right)
        #expect(abs(steps[1].delayBefore - 2.0) < 0.001)  // 上一步松开(10.05)到这一步按下(12.05)
    }

    @Test func doubleAndTripleClicksMergeIntoOneStep() {
        let point = CGPoint(x: 50, y: 50)
        let steps = record(
            click(at: point, time: 1, clickCount: 1)
                + click(at: point, time: 1.2, clickCount: 2)
                + click(at: point, time: 1.4, clickCount: 3)
        )

        #expect(steps.count == 1)
        #expect(steps[0].clickCount == 3)
    }

    @Test func separateClicksAtSamePlaceStaySeparate() {
        let point = CGPoint(x: 50, y: 50)
        // 间隔够长时系统给的连击计数回到 1
        let steps = record(click(at: point, time: 1) + click(at: point, time: 3))

        #expect(steps.count == 2)
        #expect(steps.allSatisfy { $0.clickCount == 1 })
    }

    @Test func pressMoveReleaseBecomesDragWithPath() {
        var events = [RecordedEvent(kind: .down, location: CGPoint(x: 0, y: 0), time: 5)]
        for index in 1...10 {
            events.append(RecordedEvent(kind: .dragged, location: CGPoint(x: Double(index) * 10, y: 0), time: 5 + Double(index) * 0.02))
        }
        events.append(RecordedEvent(kind: .up, location: CGPoint(x: 103, y: 0), time: 5.3))

        let steps = record(events)

        #expect(steps.count == 1)
        #expect(steps[0].kind == .drag)
        #expect(steps[0].position == .zero)
        #expect(steps[0].dragPath.count == 11)
        #expect(steps[0].dragPath.last?.point == CGPoint(x: 103, y: 0))  // 轨迹终点是松开的位置
        #expect(abs((steps[0].dragPath.last?.time ?? 0) - 0.3) < 0.001)
    }

    @Test func tinyMovementWhilePressedIsStillAClick() {
        let steps = record([
            RecordedEvent(kind: .down, location: CGPoint(x: 10, y: 10), time: 1),
            RecordedEvent(kind: .dragged, location: CGPoint(x: 11, y: 11), time: 1.02),
            RecordedEvent(kind: .up, location: CGPoint(x: 11, y: 11), time: 1.05)
        ])

        #expect(steps.count == 1)
        #expect(steps[0].kind == .click)
    }

    @Test func scrollEventsMergeIntoBursts() {
        let point = CGPoint(x: 200, y: 200)
        var events: [RecordedEvent] = []
        // 第一次滚动：10 个事件，共向下 50
        for index in 0..<10 {
            events.append(RecordedEvent(kind: .scroll, location: point, time: 1 + Double(index) * 0.02, scrollDeltaY: -5))
        }
        // 停顿 1 秒后第二次滚动
        for index in 0..<4 {
            events.append(RecordedEvent(kind: .scroll, location: point, time: 2.2 + Double(index) * 0.02, scrollDeltaX: 3, scrollDeltaY: 10))
        }

        let steps = record(events)

        #expect(steps.count == 2)
        #expect(steps.allSatisfy { $0.kind == .scroll })
        #expect(steps[0].scrollDeltaY == -50)
        #expect(abs(steps[0].scrollDuration - 0.18) < 0.001)
        #expect(steps[1].scrollDeltaX == 12 && steps[1].scrollDeltaY == 40)
        #expect(abs(steps[1].delayBefore - 1.02) < 0.001)  // 第一次滚动结束(1.18)到第二次开始(2.2)
    }

    @Test func mixedOperationsKeepTheirOrder() {
        let steps = record(
            click(at: CGPoint(x: 1, y: 1), time: 1)
                + [RecordedEvent(kind: .scroll, location: CGPoint(x: 5, y: 5), time: 2, scrollDeltaY: 20)]
                + click(at: CGPoint(x: 9, y: 9), time: 3)
        )

        #expect(steps.map(\.kind) == [.click, .scroll, .click])
    }
}

struct SequenceHistoryTests {

    private func steps(_ count: Int) -> [SequenceStep] {
        (0..<count).map { SequenceStep(position: CGPoint(x: $0, y: $0)) }
    }

    @Test func newestFirstAndEmptyIgnored() {
        var history = SequenceHistory()
        let first = steps(1), second = steps(2)

        history.record([])
        history.record(first)
        history.record(second)

        #expect(history.entries.map(\.steps) == [second, first])
    }

    @Test func sameStepsAreNotRecordedTwice() {
        var history = SequenceHistory()
        let first = steps(1), second = steps(2)

        history.record(first, at: Date(timeIntervalSince1970: 1))
        history.record(second, at: Date(timeIntervalSince1970: 2))
        history.record(first, at: Date(timeIntervalSince1970: 3))

        #expect(history.entries.map(\.steps) == [first, second])  // 提到最前
        #expect(history.entries.first?.date == Date(timeIntervalSince1970: 3))
    }

    @Test func oldestEntriesAreDroppedBeyondCapacity() {
        var history = SequenceHistory()
        let all = (0..<SequenceHistory.capacity + 5).map { _ in steps(1) }
        all.forEach { history.record($0) }

        #expect(history.entries.count == SequenceHistory.capacity)
        #expect(history.entries.first?.steps == all.last)
    }

    @Test func historyRoundTripsThroughFile() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("AutoClickerTests-\(UUID().uuidString)/history.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = SequenceHistoryStore(fileURL: url)

        #expect(store.load().entries.isEmpty)

        var history = SequenceHistory()
        history.record(steps(3))
        store.save(history)

        #expect(store.load() == history)
    }

    @MainActor
    @Test func clearingAndRestoringKeepsNothingLost() {
        let viewModel = ClickerViewModel(store: nil, historyStore: nil)
        let first = steps(2), second = steps(3)

        viewModel.settings.steps = first
        viewModel.clearSteps()
        #expect(viewModel.settings.steps.isEmpty)
        #expect(viewModel.history.entries.map(\.steps) == [first])  // 清空前记下了

        viewModel.settings.steps = second
        viewModel.restoreHistory(id: viewModel.history.entries[0].id)
        #expect(viewModel.settings.steps == first)
        #expect(viewModel.history.entries.map(\.steps) == [second, first])  // 被替换的也记下了
    }
}

struct SettingsStoreTests {

    @Test func settingsRoundTripThroughDefaults() throws {
        let suite = "AutoClickerTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(defaults: defaults)

        #expect(store.load() == nil)

        var settings = ClickSettings()
        settings.clickMode = .sequence
        settings.durationValue = 5
        var drag = SequenceStep(position: CGPoint(x: 1, y: 2))
        drag.kind = .drag
        drag.dragPath = [DragSample(x: 3, y: 4, time: 0.1)]
        settings.steps = [SequenceStep(position: CGPoint(x: 10, y: 20)), drag]
        store.save(settings)

        #expect(store.load() == settings)
    }

    @Test func unreadableDataFallsBackToDefaults() throws {
        let suite = "AutoClickerTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        defaults.set(Data("not json".utf8), forKey: SettingsStore.key)
        #expect(SettingsStore(defaults: defaults).load() == nil)
    }
}

struct ClickSettingsTests {

    @Test func sequenceNeedsStepsAndCarriesThemIntoConfiguration() {
        var settings = ClickSettings()
        settings.clickMode = .sequence
        #expect(!settings.canStart)

        var step = SequenceStep(position: CGPoint(x: 10, y: 20))
        step.anchor = WindowAnchor(windowID: 3, origin: .zero, ownerName: "A")
        settings.steps = [step]
        #expect(settings.canStart)

        let followed = settings.makeConfiguration()
        #expect(followed.steps == [step])
        #expect(followed.windowAnchor == nil)  // 序列模式下窗口跟随是逐步的
        #expect(followed.isValid())

        settings.followWindow = false
        #expect(settings.makeConfiguration().steps.first?.anchor == nil)
        #expect(settings.steps.first?.anchor != nil)  // 只是这次运行不跟随，原数据不动
    }

    @Test func staleWindowAnchorsAreDropped() {
        // 不可能存在的窗口编号
        let gone = WindowAnchor(windowID: 4_000_000_000, origin: .zero, ownerName: "Gone")
        var settings = ClickSettings()
        settings.fixedAnchor = gone
        settings.areaAnchor = gone
        var step = SequenceStep(position: .zero)
        step.anchor = gone
        settings.steps = [step]

        settings.dropStaleAnchors()

        #expect(settings.fixedAnchor == nil && settings.areaAnchor == nil)
        #expect(settings.steps.first?.anchor == nil)
    }


    @Test func intervalIsConvertedToMilliseconds() {
        var settings = ClickSettings()
        settings.intervalValue = 1.5

        settings.timeUnit = .milliseconds
        #expect(settings.makeConfiguration().intervalMs == 1.5)
        settings.timeUnit = .seconds
        #expect(settings.makeConfiguration().intervalMs == 1500)
        settings.timeUnit = .minutes
        #expect(settings.makeConfiguration().intervalMs == 90000)
    }

    @Test func durationIsConvertedToSeconds() {
        var settings = ClickSettings()
        #expect(settings.makeConfiguration().maxDuration == 0)  // 默认不限

        settings.durationValue = 1.5
        settings.durationUnit = .seconds
        #expect(settings.makeConfiguration().maxDuration == 1.5)
        settings.durationUnit = .minutes
        #expect(settings.makeConfiguration().maxDuration == 90)
        settings.durationUnit = .hours
        #expect(settings.makeConfiguration().maxDuration == 5400)

        settings.durationValue = -3
        #expect(settings.makeConfiguration().maxDuration == 0)  // 负数按不限处理
    }

    @Test func negativeClickCountMeansUnlimited() {
        var settings = ClickSettings()
        settings.clickCount = -5

        #expect(settings.makeConfiguration().clickCount == 0)
        #expect(settings.makeConfiguration().isValid())
    }

    @Test func cannotStartWithoutIntervalOrTarget() {
        var settings = ClickSettings()
        #expect(settings.canStart)

        settings.intervalValue = 0
        #expect(!settings.canStart)

        settings.intervalValue = 1
        settings.clickMode = .fixed
        #expect(!settings.canStart)
        settings.fixedPosition = CGPoint(x: 5, y: 6)
        #expect(settings.canStart)
        #expect(settings.makeConfiguration().targetPosition == CGPoint(x: 5, y: 6))

        settings.clickMode = .randomArea
        #expect(!settings.canStart)

        settings.selectedArea = CGRect(x: 10, y: 20, width: 300, height: 200)
        #expect(settings.canStart)
        #expect(settings.makeConfiguration().randomArea == CGRect(x: 10, y: 20, width: 300, height: 200))
    }

    @Test func windowAnchorFollowsModeAndToggle() {
        let fixedAnchor = WindowAnchor(windowID: 1, origin: .zero, ownerName: "A")
        let areaAnchor = WindowAnchor(windowID: 2, origin: .zero, ownerName: "B")

        var settings = ClickSettings()
        settings.fixedAnchor = fixedAnchor
        settings.areaAnchor = areaAnchor
        settings.selectedArea = CGRect(x: 0, y: 0, width: 10, height: 10)

        settings.clickMode = .followMouse
        #expect(settings.makeConfiguration().windowAnchor == nil)

        settings.clickMode = .fixed
        #expect(settings.makeConfiguration().windowAnchor == fixedAnchor)

        settings.clickMode = .randomArea
        #expect(settings.makeConfiguration().windowAnchor == areaAnchor)

        settings.followWindow = false
        #expect(settings.makeConfiguration().windowAnchor == nil)
        #expect(settings.pickedAnchor == areaAnchor)  // 开关关掉后仍记得选的是哪个窗口
    }

    @Test func settingsSurviveEncodingRoundTrip() throws {
        var settings = ClickSettings()
        settings.clickMode = .randomArea
        settings.mouseButton = .middle
        settings.timeUnit = .minutes
        settings.selectedArea = CGRect(x: 1, y: 2, width: 3, height: 4)
        settings.areaAnchor = WindowAnchor(windowID: 7, origin: CGPoint(x: 5, y: 6), ownerName: "App")

        let decoded = try JSONDecoder().decode(ClickSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)
    }
}

struct ClickConfigurationTests {

    @Test func validationRejectsBadValues() {
        var config = ClickConfiguration()
        #expect(config.isValid())

        config.intervalMs = 0
        #expect(!config.isValid())

        config.intervalMs = 100
        config.clickCount = -1
        #expect(!config.isValid())
    }

    @Test func everyMouseButtonMapsToMatchingEvents() {
        #expect(MouseButton.left.eventTypes == (.leftMouseDown, .leftMouseUp))
        #expect(MouseButton.right.eventTypes == (.rightMouseDown, .rightMouseUp))
        #expect(MouseButton.middle.eventTypes == (.otherMouseDown, .otherMouseUp))
        #expect(MouseButton.middle.cgMouseButton == .center)
    }
}

@MainActor
struct ClickerEngineTests {

    @Test func invalidConfigurationDoesNotStart() {
        var config = ClickConfiguration()
        config.intervalMs = 0

        let engine = ClickerEngine()
        engine.start(with: config)

        #expect(!engine.isRunning)
    }

    @Test func emptySequenceDoesNotStart() {
        var config = ClickConfiguration()
        config.clickMode = .sequence

        let engine = ClickerEngine()
        engine.start(with: config)

        #expect(!engine.isRunning)
    }

    @Test func stopsByItselfWhenDurationElapses() async throws {
        var config = ClickConfiguration()
        config.intervalMs = 60_000  // 第一次点击远在时长之后，不会真的发出点击
        config.maxDuration = 0.2

        let engine = ClickerEngine()
        engine.start(with: config)
        #expect(engine.isRunning)

        try await Task.sleep(for: .milliseconds(600))
        #expect(!engine.isRunning)
        #expect(engine.clickedCount == 0)
    }

    @Test func stopBeforeFirstClickLeavesCountAtZero() async throws {
        var config = ClickConfiguration()
        config.intervalMs = 60_000  // 第一次点击远在测试结束之后，不会真的发出点击

        let engine = ClickerEngine()
        engine.start(with: config)
        #expect(engine.isRunning)

        engine.stop()
        #expect(!engine.isRunning)

        try await Task.sleep(for: .milliseconds(50))
        #expect(engine.clickedCount == 0)
    }
}
