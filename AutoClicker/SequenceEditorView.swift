//
//  SequenceEditorView.swift
//  AutoClicker
//
//  多点序列的步骤编辑面板
//

import SwiftUI

/// 查看和调整序列里的步骤：改等待时间、调整顺序、删除。
/// 步骤本身通过主界面的"添加位置"和"录制"产生。
struct SequenceEditorView: View {
    @ObservedObject var viewModel: ClickerViewModel
    @ObservedObject private var localizationManager = LocalizationManager.shared
    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    enum Tab: Hashable {
        case steps, history
    }

    @State private var tab: Tab

    init(viewModel: ClickerViewModel, initialTab: Tab = .steps) {
        self.viewModel = viewModel
        _tab = State(initialValue: initialTab)
    }

    private static let listHeight: CGFloat = 300

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    var body: some View {
        VStack(spacing: 14) {
            GlassSegmented(
                options: [Tab.steps, .history],
                title: { ($0 == .steps ? "edit_steps" : "history").localized },
                selection: $tab,
                height: 30
            )

            if tab == .steps {
                stepList
            } else {
                historyList
            }

            GlassCard {
                SettingRow(title: followWindowTitle) {
                    Toggle("", isOn: $viewModel.settings.followWindow)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                }
                .disabled(viewModel.settings.pickedAnchor == nil)
                .opacity(viewModel.settings.pickedAnchor == nil ? 0.45 : 1)
            }

            HStack(spacing: 10) {
                // 清空的是当前这一页：步骤（会先记进历史）或历史记录
                Button(action: tab == .steps ? viewModel.clearSteps : viewModel.clearHistory) {
                    Label("clear_all".localized, systemImage: "trash")
                }
                .buttonStyle(GlassButtonStyle(height: 34))
                .disabled(tab == .steps ? viewModel.settings.steps.isEmpty : viewModel.history.entries.isEmpty)

                Button(action: { dismiss() }) {
                    Text("ok".localized)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GlassButtonStyle(tint: .accentColor, prominent: true, height: 34))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 520)
        .background(GlassWindowBackground().ignoresSafeArea())
        .preferredColorScheme(themeManager.currentTheme.colorScheme)
    }

    /// 序列里的步骤可能分属不同窗口，所以这里不写具体的应用名
    private var followWindowTitle: String {
        "follow_window".localizedLabel
    }

    // MARK: - 步骤列表

    private var stepList: some View {
        GlassCard {
            if viewModel.settings.steps.isEmpty {
                Text("sequence_empty".localized)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.listHeight)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(Array(viewModel.settings.steps.enumerated()), id: \.element.id) { index, step in
                            stepRow(index: index, step: step)
                        }
                    }
                }
                .frame(height: Self.listHeight)
            }
        }
    }

    private func stepRow(index: Int, step: SequenceStep) -> some View {
        let palette = GlassPalette(scheme: colorScheme)
        let isLast = index == viewModel.settings.steps.count - 1

        return HStack(spacing: 8) {
            Text("\(index + 1)")
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 20)

            Image(systemName: icon(for: step))
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 1) {
                Text(title(for: step))
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                Text(subtitle(for: step))
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            FieldCaption("wait_before".localized)
            TextField("", value: delayBinding(for: step.id), format: .number.precision(.fractionLength(0...2)))
                .glassField(width: 52)
            FieldCaption("seconds".localized)

            iconButton("chevron.up") { viewModel.moveStep(id: step.id, by: -1) }
                .disabled(index == 0)
            iconButton("chevron.down") { viewModel.moveStep(id: step.id, by: 1) }
                .disabled(isLast)
            iconButton("xmark") { viewModel.removeStep(id: step.id) }
        }
        .padding(.horizontal, 8)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.inset))
    }

    // MARK: - 历史记录

    private var historyList: some View {
        GlassCard {
            if viewModel.history.entries.isEmpty {
                Text("history_empty".localized)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.listHeight)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(viewModel.history.entries) { entry in
                            historyRow(entry)
                        }
                    }
                }
                .frame(height: Self.listHeight)
            }
        }
    }

    private func historyRow(_ entry: SequenceHistoryEntry) -> some View {
        let palette = GlassPalette(scheme: colorScheme)
        let isCurrent = entry.steps == viewModel.settings.steps

        return HStack(spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 1) {
                Text(String(format: "steps_count".localized, entry.steps.count))
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .lineLimit(1)
                Text(Self.dateFormatter.string(from: entry.date))
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            // 这套步骤里有哪几种操作
            ForEach(kinds(in: entry), id: \.self) { kind in
                Image(systemName: icon(for: kind))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Button(action: {
                viewModel.restoreHistory(id: entry.id)
                tab = .steps
            }) {
                Text("restore".localized)
            }
            .buttonStyle(GlassButtonStyle(height: 24))
            .disabled(isCurrent || viewModel.isActive)

            iconButton("xmark") { viewModel.removeHistory(id: entry.id) }
        }
        .padding(.horizontal, 8)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.inset))
    }

    private func kinds(in entry: SequenceHistoryEntry) -> [SequenceStep.Kind] {
        [SequenceStep.Kind.click, .drag, .scroll].filter { kind in
            entry.steps.contains { $0.kind == kind }
        }
    }

    private func iconButton(_ systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 2)
        }
        .buttonStyle(GlassButtonStyle(height: 24))
    }

    /// 等待时间的绑定。按 id 找步骤而不是按下标，列表在编辑中被增删也不会越界
    private func delayBinding(for id: SequenceStep.ID) -> Binding<Double> {
        Binding(
            get: { viewModel.settings.steps.first { $0.id == id }?.delayBefore ?? 0 },
            set: { newValue in
                guard let index = viewModel.settings.steps.firstIndex(where: { $0.id == id }) else { return }
                viewModel.settings.steps[index].delayBefore = max(0, newValue)
            }
        )
    }

    // MARK: - 步骤描述

    private func icon(for step: SequenceStep) -> String {
        icon(for: step.kind)
    }

    private func icon(for kind: SequenceStep.Kind) -> String {
        switch kind {
        case .click: return "cursorarrow.click"
        case .drag: return "hand.draw"
        case .scroll: return "arrow.up.and.down"
        }
    }

    private func title(for step: SequenceStep) -> String {
        switch step.kind {
        case .click:
            let type = ClickType.allCases.first { $0.clickCount == step.clickCount } ?? .single
            return "\(step.button.localizedName) · \(type.localizedName)"
        case .drag:
            return "\(step.button.localizedName) · \("step_drag".localized)"
        case .scroll:
            return "step_scroll".localized
        }
    }

    private func subtitle(for step: SequenceStep) -> String {
        let position = "(\(Int(step.position.x)), \(Int(step.position.y)))"
        let detail: String

        switch step.kind {
        case .click:
            detail = position
        case .drag:
            let end = step.dragPath.last?.point ?? step.position
            detail = "\(position) → (\(Int(end.x)), \(Int(end.y)))"
        case .scroll:
            detail = "\(position)  \(Int(step.scrollDeltaX)), \(Int(step.scrollDeltaY)) px"
        }

        if let app = step.anchor?.ownerName, !app.isEmpty {
            return "\(detail) · \(app)"
        }
        return detail
    }
}
