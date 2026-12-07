//
//  LiveEventTests.swift
//  AutoClickerTests
//
//  实机测试：真的发出鼠标 / 键盘事件，检查一个测试窗口实际收到了什么。
//
//  这些测试会移动光标、抢占前台，并且需要给测试宿主（Debug 版 AutoClicker.app）辅助功能权限，
//  所以默认不运行。运行方式：
//
//    TEST_RUNNER_AUTOCLICKER_LIVE=1 xcodebuild test -project AutoClicker.xcodeproj -scheme AutoClicker \
//      -destination 'platform=macOS' -only-testing:AutoClickerTests/LiveEventTests
//
//  所有事件都只发到测试自己开的窗口里，不会点到别的应用。
//

import Testing
import AppKit
@testable import AutoClicker

/// 记录收到的全部鼠标事件的视图
private final class ProbeView: NSView {
    var events: [NSEvent] = []

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { events.append(event) }
    override func mouseUp(with event: NSEvent) { events.append(event) }
    override func mouseDragged(with event: NSEvent) { events.append(event) }
    override func rightMouseDown(with event: NSEvent) { events.append(event) }
    override func rightMouseUp(with event: NSEvent) { events.append(event) }
    override func otherMouseDown(with event: NSEvent) { events.append(event) }
    override func otherMouseUp(with event: NSEvent) { events.append(event) }
    override func scrollWheel(with event: NSEvent) { events.append(event) }

    func events(ofType type: NSEvent.EventType) -> [NSEvent] {
        events.filter { $0.type == type }
    }
}

@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["AUTOCLICKER_LIVE"] == "1"), .serialized)
struct LiveEventTests {

    // MARK: - 辅助

    /// 在主屏幕中央开一个靶子窗口，返回窗口和记录事件的视图
    private func makeProbeWindow() -> (NSWindow, ProbeView) {
        let screen = NSScreen.screens[0].frame
        let frame = NSRect(x: screen.midX - 250, y: screen.midY - 200, width: 500, height: 400)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.title = "AutoClicker Live Test"

        let view = ProbeView(frame: NSRect(origin: .zero, size: frame.size))
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        return (window, view)
    }

    /// 靶子视图里的一个点 → AppKit 全局坐标（配置里用的坐标）
    private func screenPoint(_ point: CGPoint, in view: NSView) -> CGPoint {
        view.window!.convertPoint(toScreen: view.convert(point, to: nil))
    }

    private func location(of event: NSEvent, in view: NSView) -> CGPoint {
        view.convert(event.locationInWindow, from: nil)
    }

    private func isNear(_ a: CGPoint, _ b: CGPoint, tolerance: CGFloat = 1.5) -> Bool {
        abs(a.x - b.x) <= tolerance && abs(a.y - b.y) <= tolerance
    }

    private func settle(_ seconds: TimeInterval = 0.4) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    /// 运行一份配置直到它自己结束
    private func run(_ config: ClickConfiguration, timeout: TimeInterval = 8) async -> ClickerEngine {
        let engine = ClickerEngine()
        engine.start(with: config)
        let start = Date()
        while engine.isRunning, Date().timeIntervalSince(start) < timeout {
            try? await Task.sleep(for: .milliseconds(50))
        }
        engine.stop()
        await settle()
        return engine
    }

    /// 测试结束后把光标放回原处
    private func withCursorRestored(_ body: () async -> Void) async {
        let original = CGEvent(source: nil)?.location
        await body()
        if let original {
            CGWarpMouseCursorPosition(original)
        }
    }

    // MARK: - 测试

    @Test func hostIsAllowedToPostAndObserveEvents() {
        #expect(CGPreflightPostEventAccess(), "测试宿主没有发送事件的权限：请在 系统设置 → 隐私与安全性 → 辅助功能 里允许 Debug 版 AutoClicker")
        #expect(AXIsProcessTrusted(), "测试宿主没有辅助功能权限")
    }

    @Test func repeatedClicksLandOnTheConfiguredPoint() async {
        await withCursorRestored {
            let (window, view) = makeProbeWindow()
            defer { window.orderOut(nil) }
            await settle()

            let target = CGPoint(x: 120, y: 90)
            var config = ClickConfiguration()
            config.clickMode = .fixed
            config.intervalMs = 80
            config.clickCount = 3
            config.targetPosition = screenPoint(target, in: view)

            let engine = await run(config)

            let downs = view.events(ofType: .leftMouseDown)
            #expect(engine.clickedCount == 3)
            #expect(downs.count == 3)
            #expect(view.events(ofType: .leftMouseUp).count == 3)
            #expect(downs.allSatisfy { isNear(location(of: $0, in: view), target) })
            #expect(view.events.allSatisfy { SyntheticMouse.isSynthetic($0) })
        }
    }

    @Test func middleButtonAndTripleClickAreDelivered() async {
        await withCursorRestored {
            let (window, view) = makeProbeWindow()
            defer { window.orderOut(nil) }
            await settle()

            var config = ClickConfiguration()
            config.clickMode = .fixed
            config.intervalMs = 80
            config.clickCount = 1
            config.mouseButton = .middle
            config.clickType = .triple
            config.targetPosition = screenPoint(CGPoint(x: 200, y: 200), in: view)

            _ = await run(config)

            let downs = view.events(ofType: .otherMouseDown)
            #expect(downs.count == 3)
            #expect(downs.map(\.buttonNumber) == [2, 2, 2])
            #expect(downs.map(\.clickCount) == [1, 2, 3])  // 系统识别为三击
        }
    }

    @Test func sequenceReplaysClickDragAndScroll() async {
        await withCursorRestored {
            let (window, view) = makeProbeWindow()
            defer { window.orderOut(nil) }
            await settle()

            let clickPoint = CGPoint(x: 60, y: 60)
            let doublePoint = CGPoint(x: 400, y: 80)
            let dragStart = CGPoint(x: 100, y: 300)
            let dragEnd = CGPoint(x: 340, y: 220)
            let scrollPoint = CGPoint(x: 250, y: 200)

            var click = SequenceStep(position: screenPoint(clickPoint, in: view))
            click.delayBefore = 0.2

            var double = SequenceStep(position: screenPoint(doublePoint, in: view))
            double.delayBefore = 0.2
            double.button = .right
            double.clickCount = 2

            var drag = SequenceStep(position: screenPoint(dragStart, in: view))
            drag.kind = .drag
            drag.delayBefore = 0.2
            drag.dragPath = (1...8).map { index in
                let t = Double(index) / 8
                let point = screenPoint(
                    CGPoint(x: dragStart.x + (dragEnd.x - dragStart.x) * t, y: dragStart.y + (dragEnd.y - dragStart.y) * t),
                    in: view
                )
                return DragSample(x: point.x, y: point.y, time: 0.04 * Double(index))
            }

            var scroll = SequenceStep(position: screenPoint(scrollPoint, in: view))
            scroll.kind = .scroll
            scroll.delayBefore = 0.2
            scroll.scrollDeltaX = 40
            scroll.scrollDeltaY = -120
            scroll.scrollDuration = 0.2

            var config = ClickConfiguration()
            config.clickMode = .sequence
            config.clickCount = 1  // 只跑一轮
            config.steps = [click, double, drag, scroll]

            let engine = await run(config)
            #expect(engine.clickedCount == 4)
            #expect(!engine.isRunning)

            // 第一步：左键单击
            let leftDowns = view.events(ofType: .leftMouseDown)
            #expect(leftDowns.count == 2)  // 单击一次 + 拖拽按下一次
            if let first = leftDowns.first {
                #expect(isNear(location(of: first, in: view), clickPoint))
            }

            // 第二步：右键双击
            let rightDowns = view.events(ofType: .rightMouseDown)
            #expect(rightDowns.map(\.clickCount) == [1, 2])
            #expect(rightDowns.allSatisfy { isNear(location(of: $0, in: view), doublePoint) })

            // 第三步：拖拽，从起点按下、沿途移动、在终点松开
            let drags = view.events(ofType: .leftMouseDragged)
            #expect(drags.count == 8)
            if leftDowns.count == 2 {
                #expect(isNear(location(of: leftDowns[1], in: view), dragStart))
            }
            if let lastUp = view.events(ofType: .leftMouseUp).last {
                #expect(isNear(location(of: lastUp, in: view), dragEnd))
            }

            // 第四步：滚动。把收到的事件再按录制的方式换算回来，总量应当和发出去的一致
            let scrolls = view.events(ofType: .scrollWheel)
            #expect(!scrolls.isEmpty)
            let recorded = scrolls.compactMap(SequenceRecorder.recordedEvent(from:))
            #expect(recorded.reduce(0) { $0 + $1.scrollDeltaY } == -120)
            #expect(recorded.reduce(0) { $0 + $1.scrollDeltaX } == 40)
            if let firstScroll = scrolls.first {
                #expect(isNear(location(of: firstScroll, in: view), scrollPoint, tolerance: 2))
            }

            // 事件的先后顺序与步骤一致
            let order = view.events.map(\.type).reduce(into: [NSEvent.EventType]()) { result, type in
                if result.last != type { result.append(type) }
            }
            #expect(order == [
                .leftMouseDown, .leftMouseUp,
                .rightMouseDown, .rightMouseUp, .rightMouseDown, .rightMouseUp,
                .leftMouseDown, .leftMouseDragged, .leftMouseUp,
                .scrollWheel
            ])
        }
    }

    @Test func recordingWhatWasReplayedGivesTheSameSteps() async {
        await withCursorRestored {
            let (window, view) = makeProbeWindow()
            defer { window.orderOut(nil) }
            await settle()

            let start = screenPoint(CGPoint(x: 80, y: 80), in: view)
            let end = screenPoint(CGPoint(x: 300, y: 250), in: view)

            var click = SequenceStep(position: start)
            click.delayBefore = 0.2
            click.clickCount = 2

            var drag = SequenceStep(position: start)
            drag.kind = .drag
            drag.delayBefore = 0.5
            drag.dragPath = (1...6).map { index in
                let t = Double(index) / 6
                return DragSample(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t, time: 0.05 * Double(index))
            }

            var config = ClickConfiguration()
            config.clickMode = .sequence
            config.clickCount = 1
            config.steps = [click, drag]
            _ = await run(config)

            // 把靶子收到的真实事件喂给录制逻辑，应当还原出同样的两步
            var recording = SequenceRecording()
            for event in view.events {
                if let recorded = SequenceRecorder.recordedEvent(from: event) {
                    recording.handle(recorded, anchor: { _ in nil })
                }
            }
            let steps = recording.finish(anchor: { _ in nil })

            #expect(steps.map(\.kind) == [.click, .drag])
            if steps.count == 2 {
                #expect(steps[0].clickCount == 2)
                #expect(isNear(steps[0].position, start, tolerance: 2))
                #expect(isNear(steps[1].position, start, tolerance: 2))
                #expect(isNear(steps[1].dragPath.last?.point ?? .zero, end, tolerance: 2))
                #expect(abs(steps[1].delayBefore - 0.5) < 0.15)  // 两步之间的间隔被如实记下
            }
        }
    }

    @Test func escapeKeyTriggersEmergencyStop() async {
        let (window, _) = makeProbeWindow()
        defer { window.orderOut(nil) }
        await settle()

        let monitor = EmergencyStopMonitor()
        var triggered = false
        monitor.onTrigger = { triggered = true }
        monitor.start()
        defer { monitor.stop() }

        CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(KeyCode.escape), keyDown: true)?.post(tap: .cghidEventTap)
        CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(KeyCode.escape), keyDown: false)?.post(tap: .cghidEventTap)
        await settle()

        #expect(triggered)
    }

    @Test func replayedZigzagDragIsNotMistakenForShaking() async {
        await withCursorRestored {
            let (window, view) = makeProbeWindow()
            defer { window.orderOut(nil) }
            await settle()

            let monitor = EmergencyStopMonitor()
            var triggered = false
            monitor.onTrigger = { triggered = true }
            monitor.start()
            defer { monitor.stop() }

            // 一段足以被识别为"晃动"的来回拖拽：6 划，每划 300 像素，共约 0.5 秒
            let origin = ScreenGeometry.quartzPoint(fromAppKit: screenPoint(CGPoint(x: 100, y: 200), in: view))
            var path: [(point: CGPoint, time: TimeInterval)] = []
            var time: TimeInterval = 0
            for stroke in 0..<6 {
                for step in 1...10 {
                    let progress = Double(step) / 10
                    let x = stroke.isMultiple(of: 2) ? progress * 300 : (1 - progress) * 300
                    time += 0.008
                    path.append((CGPoint(x: origin.x + x, y: origin.y), time))
                }
            }

            try? await SyntheticMouse.drag(from: origin, path: path, button: .left)
            await settle()

            let ds = view.events(ofType: .leftMouseDragged)
            // 事件确实送到了。间隔很密时系统会把相邻的移动事件合并，所以不要求正好 60 个
            #expect(ds.count >= 12)
            #expect(ds.allSatisfy { SyntheticMouse.isSynthetic($0) })
            #expect(!triggered)  // 但没有被当成用户在晃鼠标
        }
    }
}
