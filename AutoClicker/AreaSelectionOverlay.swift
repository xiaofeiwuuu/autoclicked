//
//  AreaSelectionOverlay.swift
//  AutoClicker
//
//  截图式框选 - 在屏幕上拖出一个矩形作为随机点击区域
//

import AppKit

/// 在每块显示器上盖一层半透明窗口，让用户拖动框选一个矩形，或点选一个位置。
///
/// 只读取拖动位置，不截取屏幕内容，所以不需要屏幕录制权限。
/// 结果是 AppKit 全局坐标（原点在主显示器左下角），与应用其他地方的坐标约定一致。仅在主线程使用。
final class AreaSelectionOverlay {

    enum Mode {
        case area   // 拖动框选矩形
        case point  // 点一下选取位置
    }

    private var windows: [NSWindow] = []
    private var hiddenWindows: [NSWindow] = []
    private var completion: ((CGRect?) -> Void)?

    /// 开始选取。完成时回调选中的矩形（点选模式下是大小为零的矩形，origin 即所选位置），取消时回调 nil。
    func begin(mode: Mode, completion: @escaping (CGRect?) -> Void) {
        guard windows.isEmpty else { return }
        self.completion = completion

        // 先收起自己的窗口，免得挡住要框选的目标
        hiddenWindows = NSApp.windows.filter { $0.isVisible }
        hiddenWindows.forEach { $0.orderOut(nil) }

        for screen in NSScreen.screens {
            let window = OverlayWindow(
                contentRect: screen.frame,
                styleMask: .borderless,
                backing: .buffered,
                defer: false
            )
            window.setFrame(screen.frame, display: false)
            window.configureAsScreenOverlay()

            let view = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.mode = mode
            view.onFinish = { [weak self] rect in
                self?.finish(with: rect)
            }
            window.contentView = view
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(view)

            windows.append(window)
        }

        NSApp.activate(ignoringOtherApps: true)
    }

    private func finish(with rect: CGRect?) {
        guard !windows.isEmpty else { return }

        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()

        hiddenWindows.forEach { $0.makeKeyAndOrderFront(nil) }
        hiddenWindows.removeAll()

        let completion = self.completion
        self.completion = nil
        completion?(rect)
    }
}

/// 无边框窗口默认不能成为 key window，那样就收不到 Esc
private final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// 负责绘制遮罩、选框，并处理拖动
private final class SelectionView: NSView {

    /// 小于这个尺寸视为误触，不结束框选
    private static let minimumSize: CGFloat = 4

    var onFinish: ((CGRect?) -> Void)?
    var mode: AreaSelectionOverlay.Mode = .area

    private var dragStart: NSPoint?
    private var selection: NSRect?

    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    // MARK: - 绘制

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.35).setFill()
        bounds.fill()

        guard let selection else {
            let hint = (mode == .area) ? "select_area_hint" : "select_point_hint"
            drawLabel(hint.localized, centeredAt: NSPoint(x: bounds.midX, y: bounds.maxY - 80), fontSize: 16)
            return
        }

        // 选区内挖空，露出下面的真实画面
        NSColor.clear.setFill()
        selection.fill(using: .copy)

        NSColor.controlAccentColor.setStroke()
        let border = NSBezierPath(rect: selection.insetBy(dx: -0.5, dy: -0.5))
        border.lineWidth = 1.5
        border.stroke()

        // 尺寸标注放在选框下方，放不下时放到选框内
        let text = "\(Int(selection.width)) × \(Int(selection.height))"
        let below = selection.minY - 16
        let labelY = below > 12 ? below : selection.minY + 16
        drawLabel(text, centeredAt: NSPoint(x: selection.midX, y: labelY), fontSize: 12)
    }

    private func drawLabel(_ text: String, centeredAt center: NSPoint, fontSize: CGFloat) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .medium),
            .foregroundColor: NSColor.white
        ]
        let size = text.size(withAttributes: attributes)
        var background = NSRect(
            x: center.x - size.width / 2 - 8,
            y: center.y - size.height / 2 - 4,
            width: size.width + 16,
            height: size.height + 8
        )
        // 不超出屏幕左右边缘
        background.origin.x = min(max(background.origin.x, 4), max(4, bounds.maxX - background.width - 4))

        NSColor.black.withAlphaComponent(0.7).setFill()
        NSBezierPath(roundedRect: background, xRadius: 6, yRadius: 6).fill()
        text.draw(at: NSPoint(x: background.minX + 8, y: background.minY + 4), withAttributes: attributes)
    }

    // MARK: - 鼠标

    override func mouseDown(with event: NSEvent) {
        guard mode == .area else { return }
        dragStart = clamped(convert(event.locationInWindow, from: nil))
        selection = nil
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragStart else { return }
        let current = clamped(convert(event.locationInWindow, from: nil))
        selection = NSRect(
            x: min(dragStart.x, current.x),
            y: min(dragStart.y, current.y),
            width: abs(current.x - dragStart.x),
            height: abs(current.y - dragStart.y)
        )
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if mode == .point {
            guard let window else { return }
            let point = clamped(convert(event.locationInWindow, from: nil))
            onFinish?(window.convertToScreen(convert(NSRect(origin: point, size: .zero), to: nil)))
            return
        }

        dragStart = nil

        guard let selection,
              selection.width >= Self.minimumSize,
              selection.height >= Self.minimumSize,
              let window
        else {
            // 只是点了一下：清掉选框，让用户重新拖
            self.selection = nil
            needsDisplay = true
            return
        }

        onFinish?(window.convertToScreen(convert(selection, to: nil)))
    }

    override func rightMouseDown(with event: NSEvent) {
        onFinish?(nil)
    }

    // MARK: - 键盘

    override func keyDown(with event: NSEvent) {
        if event.keyCode == KeyCode.escape {
            onFinish?(nil)
        }
    }

    /// 拖出当前屏幕时把点限制在屏幕内（一次框选只在一块屏幕上）
    private func clamped(_ point: NSPoint) -> NSPoint {
        NSPoint(
            x: min(max(point.x, bounds.minX), bounds.maxX),
            y: min(max(point.y, bounds.minY), bounds.maxY)
        )
    }
}
