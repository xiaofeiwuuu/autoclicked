//
//  ClickSettingsForm.swift
//  AutoClicker
//
//  主界面的设置卡片
//

import SwiftUI

struct ClickSettingsForm: View {
    @ObservedObject var viewModel: ClickerViewModel
    @ObservedObject private var localizationManager = LocalizationManager.shared

    @State private var showingStepEditor = false

    private var isSequence: Bool {
        viewModel.settings.clickMode == .sequence
    }

    var body: some View {
        VStack(spacing: 10) {
            clickCard
            targetCard
            humanizationCard
        }
        .sheet(isPresented: $showingStepEditor) {
            SequenceEditorView(viewModel: viewModel)
        }
    }

    // MARK: - 点击设置

    private var clickCard: some View {
        GlassCard(title: "section_click".localized) {
            // 序列模式下每一步有自己的等待时间，这里的间隔是两轮之间的间隔
            SettingRow(title: (isSequence ? "round_interval" : "click_interval").localizedLabel) {
                TextField("", value: $viewModel.settings.intervalValue, format: .number)
                    .glassField(width: 64)
                GlassSegmented(
                    options: TimeUnit.allCases,
                    title: { $0.displayName },
                    selection: $viewModel.settings.timeUnit
                )
                .frame(width: 168)
            }

            // 序列模式下是把整个序列循环多少轮
            SettingRow(title: (isSequence ? "loop_count" : "click_count").localizedLabel) {
                FieldCaption("unlimited".localized)
                TextField("", value: $viewModel.settings.clickCount, format: .number)
                    .glassField()
            }

            SettingRow(title: "run_duration".localizedLabel) {
                FieldCaption("unlimited".localized)
                TextField("", value: $viewModel.settings.durationValue, format: .number)
                    .glassField(width: 56)
                GlassSegmented(
                    options: DurationUnit.allCases,
                    title: { $0.displayName },
                    selection: $viewModel.settings.durationUnit
                )
                .frame(width: 132)
            }

            SettingRow(title: "mouse_button".localizedLabel) {
                GlassSegmented(
                    options: MouseButton.allCases,
                    title: { $0.localizedName },
                    selection: $viewModel.settings.mouseButton
                )
                .frame(width: 240)
            }
            // 序列里每一步有自己的按键和点击类型；这两项只决定"添加位置"新加的那一步

            SettingRow(title: "click_type".localizedLabel) {
                GlassSegmented(
                    options: ClickType.allCases,
                    title: { $0.localizedName },
                    selection: $viewModel.settings.clickType
                )
                .frame(width: 240)
            }

            SettingRow(title: "delay_start".localizedLabel) {
                FieldCaption("immediately".localized)
                TextField("", value: $viewModel.settings.delayStartSeconds, format: .number)
                    .glassField()
                FieldCaption("seconds".localized)
            }
        }
    }

    // MARK: - 点击目标

    /// 三种模式下卡片内容区的高度相同，否则切换模式时窗口高度跟着变，看起来就是窗口在抖。
    private static let targetContentHeight: CGFloat = 96

    private var targetCard: some View {
        GlassCard(title: "section_target".localized) {
            Group {
                switch viewModel.settings.clickMode {
                case .followMouse:
                    VStack(spacing: 8) {
                        Image(systemName: "cursorarrow.motionlines")
                            .font(.system(size: 22))
                        Text("follow_mouse_hint".localized)
                            .font(.system(size: 13))
                            .multilineTextAlignment(.center)
                    }
                    .foregroundStyle(.secondary)

                case .fixed:
                    pickerLayout(
                        pickTitle: "select_point".localized,
                        pickIcon: "scope",
                        pickAction: viewModel.pickPositionOnScreen,
                        summary: viewModel.settings.fixedPosition.map { "X \(Int($0.x))   Y \(Int($0.y))" }
                            ?? "position_not_selected".localized
                    )

                case .randomArea:
                    pickerLayout(
                        pickTitle: "select_area".localized,
                        pickIcon: "rectangle.dashed",
                        pickAction: viewModel.selectAreaOnScreen,
                        summary: viewModel.settings.selectedArea.map { "\(Int($0.width)) × \(Int($0.height)) px" }
                            ?? "area_not_selected".localized
                    )

                case .sequence:
                    sequenceLayout
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: Self.targetContentHeight)
        }
    }

    /// 固定位置和随机区域共用的布局：上面是选取 / 预览按钮，中间是跟随窗口开关，底部居中显示当前选了什么。
    /// 三行始终都在（没选窗口时开关置灰），所以两种模式、选没选的样子完全一致。
    /// 这里只用中性色：整个窗口的强调色留给"开始"按钮。
    private func pickerLayout(
        pickTitle: String,
        pickIcon: String,
        pickAction: @escaping () -> Void,
        summary: String
    ) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button(action: pickAction) {
                    Label(pickTitle, systemImage: pickIcon)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GlassButtonStyle())
                .disabled(viewModel.isActive)  // 运行中选取的话，点击会落在遮罩上

                Button(action: viewModel.previewTarget) {
                    Label("preview".localized, systemImage: "eye")
                }
                .buttonStyle(GlassButtonStyle())
                .disabled(!viewModel.settings.hasTarget)
            }

            followWindowRow

            Spacer(minLength: 0)

            Text(summary)
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
        }
    }

    /// 多点序列：上面一行往序列里加步骤（点选 / 录制），下面一行查看和调整，底部显示步骤数
    private var sequenceLayout: some View {
        let stepCount = viewModel.settings.steps.count

        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button(action: viewModel.addStepOnScreen) {
                    Label("add_position".localized, systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GlassButtonStyle())

                Button(action: viewModel.startRecording) {
                    Label("record".localized, systemImage: "record.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GlassButtonStyle())
            }
            .disabled(viewModel.isActive)

            HStack(spacing: 8) {
                Button(action: { showingStepEditor = true }) {
                    Label("edit_steps".localized, systemImage: "list.bullet")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GlassButtonStyle())
                .disabled(viewModel.isActive)

                Button(action: viewModel.previewTarget) {
                    Label("preview".localized, systemImage: "eye")
                }
                .buttonStyle(GlassButtonStyle())
                .disabled(stepCount == 0)
            }

            Spacer(minLength: 0)

            Text(stepCount == 0 ? "sequence_empty".localized : String(format: "steps_count".localized, stepCount))
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
        }
    }

    /// "跟随窗口移动"开关。选取时没有记下可跟随的窗口（比如选在桌面上）就置灰。
    private var followWindowRow: some View {
        let anchor = viewModel.settings.pickedAnchor
        let title = anchor.map { "\("follow_window".localizedLabel) · \($0.ownerName)" }
            ?? "follow_window".localizedLabel

        return SettingRow(title: title) {
            Toggle("", isOn: $viewModel.settings.followWindow)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
        .disabled(anchor == nil || viewModel.isActive)
        .opacity(anchor == nil ? 0.45 : 1)
    }

    // MARK: - 人性化设置

    private var humanizationCard: some View {
        GlassCard(title: "section_humanize".localized) {
            // 用 Grid 对齐：标题列按最长的文案定宽（各语言长度差别很大），两条滑块起点保持一致
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                sliderRow(
                    title: "delay_variation".localizedLabel,
                    value: $viewModel.settings.randomDelayPercent,
                    range: 0...100,
                    step: 1,
                    display: "\(Int(viewModel.settings.randomDelayPercent))%"
                )

                sliderRow(
                    title: "position_jitter".localizedLabel,
                    value: $viewModel.settings.randomPositionJitter,
                    range: 0...10,
                    step: 0.5,
                    display: "\(String(format: "%.1f", viewModel.settings.randomPositionJitter)) px"
                )
                // 抖动只作用于有确定目标点的模式：跟随鼠标时会让光标漂移，随机区域本身已随机
                .disabled(viewModel.settings.clickMode != .fixed && !isSequence)
            }
        }
    }

    private func sliderRow(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        display: String
    ) -> some View {
        GridRow {
            Text(title)
                .font(.system(size: 13))
                .lineLimit(1)
                .fixedSize()
            GlassSlider(value: value, range: range, step: step)
            Text(display)
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 48, alignment: .trailing)
        }
    }
}
