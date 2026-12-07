//
//  ContentView.swift
//  AutoClicker
//
//  Created by wu xiao on 2025/11/12.
//

import SwiftUI

/// 主窗口：只负责把各部分摆在一起，状态和行为都在 ClickerViewModel 里
struct ContentView: View {
    @StateObject private var viewModel: ClickerViewModel
    // 观察语言和主题，切换后整个界面重新渲染
    @ObservedObject private var localizationManager = LocalizationManager.shared
    @ObservedObject private var themeManager = ThemeManager.shared

    @State private var showingSettings = false

    /// - Parameter viewModel: 默认新建一个；传入现成的用于给界面截图（见 README 里的图）
    @MainActor
    init(viewModel: ClickerViewModel? = nil) {
        // wrappedValue 是延迟求值的，SwiftUI 只在视图第一次出现时建一次
        _viewModel = StateObject(wrappedValue: viewModel ?? ClickerViewModel())
    }

    var body: some View {
        VStack(spacing: 12) {
            header

            // 点击模式决定下面"点击目标"卡片的内容，所以放在最上面
            GlassSegmented(
                options: ClickMode.allCases,
                title: { $0.localizedName },
                selection: $viewModel.settings.clickMode,
                height: 34
            )

            ClickSettingsForm(viewModel: viewModel)

            ControlPanel(viewModel: viewModel)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 14)
        // 高度由内容决定，但内容高度是恒定的（"点击目标"卡片定高），所以窗口尺寸不会变
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .background(GlassWindowBackground().ignoresSafeArea())
        .preferredColorScheme(themeManager.currentTheme.colorScheme)
        .sheet(isPresented: $showingSettings) {
            SettingsView()
        }
    }

    /// 标题和设置按钮（左侧留给窗口的红绿灯按钮）
    private var header: some View {
        ZStack {
            HStack(spacing: 8) {
                Image(systemName: "cursorarrow.click.2")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.accentColor)

                VStack(alignment: .leading, spacing: 0) {
                    Text("AutoClicker")
                        .font(.system(size: 15, weight: .semibold))
                    Text("TinyWuyou")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                Spacer()
                Button(action: {
                    showingSettings = true
                }) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 13))
                        .frame(width: 6)
                }
                .buttonStyle(GlassButtonStyle(height: 28))
                .help("settings".localized)
            }
        }
        .frame(height: 36)
        .padding(.top, 6)
    }
}

#Preview {
    ContentView()
}
