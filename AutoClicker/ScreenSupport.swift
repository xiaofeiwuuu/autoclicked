//
//  ScreenSupport.swift
//  AutoClicker
//
//  屏幕坐标换算和覆盖窗口的公共部分
//

import AppKit
import CoreGraphics

/// 应用里有两套全局坐标：
/// - AppKit：原点在主显示器左下角，y 向上（NSEvent.mouseLocation、NSWindow.frame）
/// - Quartz：原点在主显示器左上角，y 向下（CGEvent、CGWindowList）
///
/// 约定：界面和配置里保存的一律是 AppKit 坐标，只在发送事件 / 查询窗口时换算成 Quartz。
enum ScreenGeometry {

    /// 主显示器（坐标原点所在的那块，不是当前焦点所在的 NSScreen.main）的高度
    static var primaryHeight: CGFloat {
        CGDisplayBounds(CGMainDisplayID()).height
    }

    /// AppKit 全局坐标 → Quartz 全局坐标。两套坐标都以主显示器为基准，所以多显示器下同样成立。
    static func quartzPoint(fromAppKit point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: primaryHeight - point.y)
    }
}

extension ScreenGeometry {
    /// Quartz 全局坐标 → AppKit 全局坐标（同一个翻转）
    static func appKitPoint(fromQuartz point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: primaryHeight - point.y)
    }
}

enum KeyCode {
    static let escape: UInt16 = 53
}

extension NSWindow {
    /// 配置成盖在所有内容之上的透明覆盖窗口（选取遮罩、目标高亮共用）
    func configureAsScreenOverlay() {
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }
}
