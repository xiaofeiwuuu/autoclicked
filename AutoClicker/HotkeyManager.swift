//
//  HotkeyManager.swift
//  AutoClicker
//
//  全局快捷键管理器
//

import AppKit
import Carbon

/// 全局快捷键。按键、界面上显示的符号和说明文案都定义在这里，新增或修改快捷键只改这一处
/// （README 里的说明需要手动同步）。
enum HotkeyAction: UInt32, CaseIterable {
    case start = 1
    case stop
    case capture

    var keyCode: UInt32 {
        switch self {
        case .start: return UInt32(kVK_ANSI_S)
        case .stop: return UInt32(kVK_ANSI_X)
        case .capture: return UInt32(kVK_ANSI_P)
        }
    }

    var modifiers: UInt32 {
        UInt32(cmdKey | shiftKey)
    }

    /// 界面上显示的按键符号
    var glyph: String {
        switch self {
        case .start: return "⌘⇧S"
        case .stop: return "⌘⇧X"
        case .capture: return "⌘⇧P"
        }
    }

    /// 说明文案的本地化键
    var titleKey: String {
        switch self {
        case .start: return "hotkey_start"
        case .stop: return "hotkey_stop"
        case .capture: return "hotkey_capture"
        }
    }
}

/// 全局快捷键管理器（Carbon RegisterEventHotKey）
final class HotkeyManager {
    static let shared = HotkeyManager()

    private static let signature: OSType = {
        "ACLK".utf8.reduce(0) { ($0 << 8) | OSType($1) }
    }()

    /// 快捷键按下时在主线程回调
    var onAction: ((HotkeyAction) -> Void)?

    private var eventHandler: EventHandlerRef?
    private var hotKeyRefs: [HotkeyAction: EventHotKeyRef] = [:]

    private init() {}

    /// 注册所有快捷键（重复调用无副作用）
    func registerHotkeys() {
        guard hotKeyRefs.isEmpty else { return }

        installEventHandler()

        for action in HotkeyAction.allCases {
            var hotKeyRef: EventHotKeyRef?
            let status = RegisterEventHotKey(
                action.keyCode,
                action.modifiers,
                EventHotKeyID(signature: Self.signature, id: action.rawValue),
                GetEventDispatcherTarget(),
                0,
                &hotKeyRef
            )

            if status == noErr, let hotKeyRef {
                hotKeyRefs[action] = hotKeyRef
            }
        }
    }

    /// 注销所有快捷键
    func unregisterHotkeys() {
        hotKeyRefs.values.forEach { UnregisterEventHotKey($0) }
        hotKeyRefs.removeAll()

        if let eventHandler {
            RemoveEventHandler(eventHandler)
            self.eventHandler = nil
        }
    }

    private func installEventHandler() {
        guard eventHandler == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, event, _ -> OSStatus in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )

            if status == noErr, let action = HotkeyAction(rawValue: hotKeyID.id) {
                DispatchQueue.main.async {
                    HotkeyManager.shared.onAction?(action)
                }
            }
            return noErr
        }

        InstallEventHandler(GetEventDispatcherTarget(), callback, 1, &eventType, nil, &eventHandler)
    }

    deinit {
        unregisterHotkeys()
    }
}
