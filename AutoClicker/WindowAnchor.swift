//
//  WindowAnchor.swift
//  AutoClicker
//
//  跟随目标窗口 - 让点击位置随窗口移动
//

import Foundation
import CoreGraphics

/// 选取位置时记下的目标窗口。
///
/// 点击坐标本身仍是绝对屏幕坐标；运行时用"窗口现在的位置 − 选取时的位置"作为偏移量加到每次点击上，
/// 所以窗口被拖动后点击仍落在窗口内的同一处。只读取窗口的位置和所属应用名，不需要屏幕录制权限。
struct WindowAnchor: Codable, Equatable {
    let windowID: CGWindowID
    /// 选取时窗口左上角的位置（Quartz 全局坐标，原点在主显示器左上角）
    let origin: CGPoint
    /// 所属应用名，仅用于界面显示
    let ownerName: String

    /// 找出某个屏幕位置上最靠前的普通窗口（不含本应用、Dock、菜单栏和桌面）
    /// - Parameter point: AppKit 全局坐标（原点在主显示器左下角）
    static func topmostWindow(atAppKitPoint point: CGPoint) -> WindowAnchor? {
        let quartzPoint = ScreenGeometry.quartzPoint(fromAppKit: point)

        guard let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return nil
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier

        // 列表按从前到后排列，第一个命中的就是最上面的窗口
        for info in windows {
            guard
                (info[kCGWindowLayer as String] as? Int) == 0,
                let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
                (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                let windowID = info[kCGWindowNumber as String] as? CGWindowID,
                let bounds = bounds(from: info),
                bounds.width >= 40, bounds.height >= 40,  // 跳过不可见的辅助小窗口
                bounds.contains(quartzPoint)
            else {
                continue
            }

            return WindowAnchor(
                windowID: windowID,
                origin: bounds.origin,
                ownerName: info[kCGWindowOwnerName as String] as? String ?? ""
            )
        }
        return nil
    }

    /// 窗口相对选取时移动了多少（Quartz 坐标，y 向下为正）。窗口已不存在时返回 nil。
    func currentOffset() -> CGPoint? {
        guard
            let windows = CGWindowListCopyWindowInfo([.optionIncludingWindow], windowID) as? [[String: Any]],
            let info = windows.first,
            let bounds = Self.bounds(from: info)
        else {
            return nil
        }
        return CGPoint(x: bounds.origin.x - origin.x, y: bounds.origin.y - origin.y)
    }

    private static func bounds(from info: [String: Any]) -> CGRect? {
        guard let dictionary = info[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: dictionary as CFDictionary)
    }
}

/// 点击循环里使用：查询窗口位置有开销，高频点击时每 100ms 才真正查询一次
struct WindowAnchorTracker {
    static let refreshInterval: Duration = .milliseconds(100)

    let anchor: WindowAnchor
    private var cachedOffset: CGPoint?
    private var lastRefresh: ContinuousClock.Instant?

    init(anchor: WindowAnchor) {
        self.anchor = anchor
    }

    /// 当前偏移量；窗口已关闭时返回 nil
    mutating func currentOffset() -> CGPoint? {
        let now = ContinuousClock.now
        if let lastRefresh, now - lastRefresh < Self.refreshInterval {
            return cachedOffset
        }
        cachedOffset = anchor.currentOffset()
        lastRefresh = now
        return cachedOffset
    }
}
