//
//  SequenceRecorder.swift
//  AutoClicker
//
//  录制用户的真实鼠标操作
//

import AppKit
import SwiftUI

/// 监听全局鼠标事件，交给 `SequenceRecording` 整理成步骤。仅在主线程使用。
///
/// 只监听鼠标（点击、拖拽、滚轮）和用来结束录制的 Esc，不记录任何键盘输入。
/// 录制期间本应用的窗口是收起的，所以只需要全局监听（收不到发给自己的事件，正好不会录到自己）。
final class SequenceRecorder {

    /// 没有精确滚动量的鼠标（按"行"滚动）每行折算的像素
    private static let pixelsPerLine: Double = 10

    private var monitor: Any?
    private var recording = SequenceRecording()

    /// - Parameters:
    ///   - onChange: 步骤数变化时回调
    ///   - onEscape: 用户按下 Esc 时回调，由调用方决定结束录制
    func start(onChange: @escaping (Int) -> Void, onEscape: @escaping () -> Void) {
        guard monitor == nil else { return }
        recording = SequenceRecording()

        let mask: NSEvent.EventTypeMask = [
            .leftMouseDown, .leftMouseUp, .leftMouseDragged,
            .rightMouseDown, .rightMouseUp, .rightMouseDragged,
            .otherMouseDown, .otherMouseUp, .otherMouseDragged,
            .scrollWheel, .keyDown
        ]

        monitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            guard let self else { return }

            if event.type == .keyDown {
                if event.keyCode == KeyCode.escape {
                    onEscape()
                }
                return
            }

            guard let recorded = Self.recordedEvent(from: event) else { return }
            let before = self.recording.steps.count
            self.recording.handle(recorded, anchor: WindowAnchor.topmostWindow(atAppKitPoint:))
            if self.recording.steps.count != before {
                onChange(self.recording.steps.count)
            }
        }
    }

    /// 结束录制，返回录到的步骤
    func stop() -> [SequenceStep] {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        return recording.finish(anchor: WindowAnchor.topmostWindow(atAppKitPoint:))
    }

    /// 把系统事件换算成录制用的事件（不是 private：实机测试用它验证"发出去的事件录回来是否一致"）
    static func recordedEvent(from event: NSEvent) -> RecordedEvent? {
        let kind: RecordedEvent.Kind
        var button = MouseButton.left

        switch event.type {
        case .leftMouseDown: kind = .down
        case .leftMouseDragged: kind = .dragged
        case .leftMouseUp: kind = .up
        case .rightMouseDown: (kind, button) = (.down, .right)
        case .rightMouseDragged: (kind, button) = (.dragged, .right)
        case .rightMouseUp: (kind, button) = (.up, .right)
        case .otherMouseDown, .otherMouseDragged, .otherMouseUp:
            guard event.buttonNumber == 2 else { return nil }  // 只支持中键，侧键不录
            button = .middle
            kind = event.type == .otherMouseDown ? .down : (event.type == .otherMouseUp ? .up : .dragged)
        case .scrollWheel: kind = .scroll
        default: return nil
        }

        // 事件自带的位置比事后读取光标位置准确
        let location = event.cgEvent.map { ScreenGeometry.appKitPoint(fromQuartz: $0.location) }
            ?? NSEvent.mouseLocation

        var recorded = RecordedEvent(kind: kind, button: button, location: location, time: event.timestamp)

        switch kind {
        case .down:
            recorded.clickCount = event.clickCount
        case .scroll:
            let scale = event.hasPreciseScrollingDeltas ? 1 : pixelsPerLine
            recorded.scrollDeltaX = Double(event.scrollingDeltaX) * scale
            recorded.scrollDeltaY = Double(event.scrollingDeltaY) * scale
        case .dragged, .up:
            break
        }
        return recorded
    }
}

// MARK: - 录制提示条

/// 录制期间浮在屏幕顶部的提示条。鼠标事件会穿透它，所以不会挡住要录制的操作，也不会被录进去。
final class RecordingIndicator {

    private final class Model: ObservableObject {
        @Published var text = ""
    }

    private struct IndicatorView: View {
        @ObservedObject var model: Model

        var body: some View {
            HStack(spacing: 8) {
                Circle()
                    .fill(.red)
                    .frame(width: 10, height: 10)
                Text(model.text)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Capsule().fill(.black.opacity(0.78)))
        }
    }

    private let model = Model()
    private var window: NSWindow?

    func show(text: String) {
        model.text = text
        guard window == nil, let screen = NSScreen.screens.first else { return }

        let size = CGSize(width: 440, height: 38)
        let visible = screen.visibleFrame
        let frame = CGRect(
            x: visible.midX - size.width / 2,
            y: visible.maxY - size.height - 12,
            width: size.width,
            height: size.height
        )

        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.setFrame(frame, display: false)
        window.configureAsScreenOverlay()
        window.ignoresMouseEvents = true
        window.contentView = NSHostingView(rootView: IndicatorView(model: model))
        window.orderFrontRegardless()
        self.window = window
    }

    func update(text: String) {
        model.text = text
    }

    func hide() {
        window?.orderOut(nil)
        window = nil
    }
}
