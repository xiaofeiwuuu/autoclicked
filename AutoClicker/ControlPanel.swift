//
//  ControlPanel.swift
//  AutoClicker
//
//  主界面下半部分：运行状态、开始 / 停止、快捷键提示
//

import SwiftUI

struct ControlPanel: View {
    @ObservedObject var viewModel: ClickerViewModel
    @ObservedObject private var localizationManager = LocalizationManager.shared

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 10) {
            statusRow
            controlButtons
            hotkeyHints
        }
    }

    // MARK: - 状态显示

    private var statusRow: some View {
        HStack {
            // 状态胶囊
            HStack(spacing: 6) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                Text(statusText)
                    .font(.system(size: 12, weight: .semibold))
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(statusColor.opacity(0.2))
            }
            .fixedSize()

            Spacer()

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("clicked_count".localizedLabel)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Text("\(viewModel.clickedCount)")
                    .font(.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                Text("times".localized)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var statusColor: Color {
        if viewModel.isRunning { return .green }
        if viewModel.isCountingDown { return .orange }
        return .gray
    }

    private var statusText: String {
        if viewModel.isCountingDown {
            return "\("countdown".localizedLabel) \(viewModel.countdownRemaining) \("seconds".localized)"
        }
        return viewModel.isRunning ? "running".localized : "stopped".localized
    }

    // MARK: - 控制按钮

    private var controlButtons: some View {
        HStack(spacing: 10) {
            Button(action: viewModel.start) {
                Label(startTitle, systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(GlassButtonStyle(tint: .accentColor, prominent: true, height: 40))
            .disabled(!viewModel.canStart)

            Button(action: viewModel.stop) {
                Label("stop".localized, systemImage: "stop.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(GlassButtonStyle(tint: .red, prominent: viewModel.isActive, height: 40))
            .disabled(!viewModel.isActive)
        }
    }

    private var startTitle: String {
        viewModel.isCountingDown
            ? "\("countdown".localizedLabel) \(viewModel.countdownRemaining)"
            : "start".localized
    }

    // MARK: - 快捷键提示

    private var hotkeyHints: some View {
        let palette = GlassPalette(scheme: colorScheme)

        return VStack(spacing: 6) {
            HStack(spacing: 12) {
                ForEach(HotkeyAction.allCases, id: \.self) { action in
                    HStack(spacing: 4) {
                        Text(action.glyph)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 6)
                            .frame(height: 18)
                            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(palette.inset))
                            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(palette.hairline, lineWidth: 1))
                        Text(action.titleKey.localized)
                            .font(.system(size: 10))
                    }
                }
            }
            .foregroundStyle(.secondary)
            .help("global_hotkeys".localized)

            // 紧急停止提示：运行时高亮，忘了快捷键也能停下来
            Text("emergency_stop_hint".localized)
                .font(.system(size: 10, weight: viewModel.isActive ? .semibold : .regular))
                .foregroundStyle(viewModel.isActive ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}
