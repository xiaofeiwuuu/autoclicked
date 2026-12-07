//
//  AutoClickerApp.swift
//  AutoClicker
//
//  Created by wu xiao on 2025/11/12.
//

import SwiftUI

@main
struct AutoClickerApp: App {
    var body: some Scene {
        // 单窗口：全局快捷键和点击引擎只能有一份，WindowGroup 允许 ⌘N 开出多个互相打架的实例
        Window("AutoClicker", id: "main") {
            ContentView()
        }
        .windowStyle(.hiddenTitleBar)  // 内容延伸到标题栏，整个窗口是一块玻璃
        .windowResizability(.contentSize)
    }
}
