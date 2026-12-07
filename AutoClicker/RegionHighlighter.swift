//
//  RegionHighlighter.swift
//  AutoClicker
//
//  在屏幕上短暂标出将要点击的位置或区域
//

import AppKit

/// 用不接收鼠标事件的透明窗口，在屏幕上闪现点击目标。
/// 窗口会让鼠标事件穿透，所以即使正在自动点击也不会挡住点击。仅在主线程使用。
final class RegionHighlighter {

    private var windows: [NSWindow] = []
    private var hideWork: DispatchWorkItem?

    /// 标出一个矩形区域（AppKit 全局坐标）
    func flash(area: CGRect, duration: TimeInterval = 1.5) {
        show(
            [(area.insetBy(dx: -HighlightView.margin, dy: -HighlightView.margin), .area)],
            duration: duration
        )
    }

    /// 标出一个点（AppKit 全局坐标）
    func flash(point: CGPoint, duration: TimeInterval = 1.5) {
        show([(Self.frame(around: point), .point(label: nil))], duration: duration)
    }

    /// 标出一串带序号的点，用于多点序列
    func flash(numberedPoints points: [CGPoint], duration: TimeInterval = 2.5) {
        show(
            points.enumerated().map { (Self.frame(around: $1), .point(label: "\($0 + 1)")) },
            duration: duration
        )
    }

    func hide() {
        hideWork?.cancel()
        hideWork = nil
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
    }

    private static func frame(around point: CGPoint) -> CGRect {
        let radius = HighlightView.pointRadius + HighlightView.margin
        return CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
    }

    private func show(_ items: [(frame: CGRect, shape: HighlightView.Shape)], duration: TimeInterval) {
        hide()

        for item in items {
            let window = NSWindow(contentRect: item.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.setFrame(item.frame, display: false)
            window.configureAsScreenOverlay()
            window.ignoresMouseEvents = true

            let view = HighlightView(frame: NSRect(origin: .zero, size: item.frame.size))
            view.shape = item.shape
            window.contentView = view
            window.orderFrontRegardless()
            windows.append(window)
        }

        let work = DispatchWorkItem { [weak self] in
            self?.hide()
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }
}

private final class HighlightView: NSView {

    enum Shape {
        case area
        /// 一个点；有 label 时在圆里显示序号，否则显示十字准星
        case point(label: String?)
    }

    /// 边框画在目标外侧留出的余量
    static let margin: CGFloat = 4
    static let pointRadius: CGFloat = 14

    var shape: Shape = .area

    override func draw(_ dirtyRect: NSRect) {
        let color = NSColor.controlAccentColor
        let target = bounds.insetBy(dx: Self.margin, dy: Self.margin)

        switch shape {
        case .area:
            color.withAlphaComponent(0.12).setFill()
            target.fill()

            color.setStroke()
            let border = NSBezierPath(rect: target.insetBy(dx: -1, dy: -1))
            border.lineWidth = 2
            border.stroke()

        case .point(let label):
            let circle = NSBezierPath(ovalIn: target)

            if let label {
                // 序号：实心圆 + 白字，圆心就是点击位置
                color.withAlphaComponent(0.9).setFill()
                circle.fill()

                let attributes: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 13, weight: .bold),
                    .foregroundColor: NSColor.white
                ]
                let size = label.size(withAttributes: attributes)
                label.draw(
                    at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2),
                    withAttributes: attributes
                )
            } else {
                color.withAlphaComponent(0.2).setFill()
                circle.fill()

                color.setStroke()
                circle.lineWidth = 2
                circle.stroke()

                // 十字准星，中心就是点击位置
                let cross = NSBezierPath()
                cross.move(to: NSPoint(x: bounds.midX - 5, y: bounds.midY))
                cross.line(to: NSPoint(x: bounds.midX + 5, y: bounds.midY))
                cross.move(to: NSPoint(x: bounds.midX, y: bounds.midY - 5))
                cross.line(to: NSPoint(x: bounds.midX, y: bounds.midY + 5))
                cross.lineWidth = 1.5
                cross.stroke()
            }
        }
    }
}
