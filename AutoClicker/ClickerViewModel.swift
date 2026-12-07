//
//  ClickerViewModel.swift
//  AutoClicker
//
//  主界面的状态与行为
//

import AppKit
import Combine

/// 主界面背后的全部状态和行为：设置、倒计时、启动 / 停止、屏幕选取、快捷键。
/// 视图只负责显示和把操作转发到这里。
@MainActor
final class ClickerViewModel: ObservableObject {

    // MARK: - 状态

    @Published var settings = ClickSettings()
    @Published private(set) var isCountingDown = false
    @Published private(set) var countdownRemaining = 0
    @Published private(set) var isRecording = false
    /// 用过的多点序列，最新的在前
    @Published private(set) var history = SequenceHistory()

    var isRunning: Bool { engine.isRunning }
    var clickedCount: Int { engine.clickedCount }

    /// 正在点击或正在倒计时
    var isActive: Bool { isRunning || isCountingDown }

    var canStart: Bool { !isActive && !isRecording && settings.canStart }

    // MARK: - 依赖

    private let engine = ClickerEngine()
    private let accessibility = AccessibilityManager.shared
    private let hotkeys = HotkeyManager.shared
    private let emergencyStop = EmergencyStopMonitor()
    private let screenPicker = AreaSelectionOverlay()
    private let highlighter = RegionHighlighter()
    private let recorder = SequenceRecorder()
    private let recordingIndicator = RecordingIndicator()
    private let store: SettingsStore?
    private let historyStore: SequenceHistoryStore?

    private var windowsHiddenForRecording: [NSWindow] = []

    private var countdownTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    // MARK: - 初始化

    /// - Parameter store: 设置保存的位置；传 nil 则不读不写。
    ///   默认在跑测试时不保存，避免测试改掉用户真实的设置。
    init(
        store: SettingsStore? = ClickerViewModel.defaultStore,
        historyStore: SequenceHistoryStore? = ClickerViewModel.defaultHistoryStore
    ) {
        self.store = store
        self.historyStore = historyStore
        if let historyStore {
            history = historyStore.load()
        }
        if var saved = store?.load() {
            saved.dropStaleAnchors()
            settings = saved
        }

        // 设置有变化就保存；拖滑块时会连续变化，稍等一下再写
        $settings
            .dropFirst()
            .debounce(for: .seconds(0.5), scheduler: RunLoop.main)
            .sink { [weak self] settings in
                self?.store?.save(settings)
            }
            .store(in: &cancellables)

        // 引擎的状态变化（运行状态、计数）也要刷新界面
        engine.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        // 紧急停止只在点击 / 倒计时期间监听。
        // 订阅状态本身，而不是在各个启动、停止的入口手动开关，这样达到次数自然结束等路径也不会漏掉。
        engine.$isRunning
            .combineLatest($isCountingDown)
            .map { $0 || $1 }
            .removeDuplicates()
            .sink { [weak self] active in
                if active {
                    self?.emergencyStop.start()
                } else {
                    self?.emergencyStop.stop()
                }
            }
            .store(in: &cancellables)

        emergencyStop.onTrigger = { [weak self] in
            self?.stop()
        }

        hotkeys.onAction = { [weak self] action in
            self?.handle(action)
        }
        hotkeys.registerHotkeys()

        accessibility.startMonitoring()
    }

    nonisolated static var defaultStore: SettingsStore? {
        let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        return isRunningTests ? nil : SettingsStore(defaults: .standard)
    }

    nonisolated static var defaultHistoryStore: SequenceHistoryStore? {
        defaultStore == nil ? nil : .standard
    }

    // MARK: - 启动 / 停止

    func start() {
        commitPendingEdits()

        // 条件不满足时不启动（按钮已禁用，这里拦截快捷键路径）
        guard canStart else { return }

        guard accessibility.hasPermission else {
            accessibility.requestPermission()
            return
        }

        if settings.clickMode == .sequence {
            rememberCurrentSteps()
        }

        if settings.delayStartSeconds > 0 {
            startCountdown(seconds: settings.delayStartSeconds)
        } else {
            beginClicking()
        }
    }

    func stop() {
        countdownTask?.cancel()
        countdownTask = nil
        isCountingDown = false
        countdownRemaining = 0

        engine.stop()
    }

    private func startCountdown(seconds: Int) {
        countdownTask?.cancel()
        isCountingDown = true

        countdownTask = Task { [weak self] in
            for remaining in stride(from: seconds, to: 0, by: -1) {
                self?.countdownRemaining = remaining
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }

            guard let self else { return }
            self.countdownTask = nil
            self.isCountingDown = false
            self.countdownRemaining = 0
            self.beginClicking()
        }
    }

    private func beginClicking() {
        // 启动时在屏幕上标出目标，确认点的是对的地方
        previewTarget()
        engine.start(with: settings.makeConfiguration())
    }

    /// 让正在编辑的输入框提交内容。
    /// 数字输入框只在回车或失去焦点时才写回设置，不这样做的话"改完数字直接点开始"会用到旧值。
    private func commitPendingEdits() {
        NSApp.windows.forEach { $0.makeFirstResponder(nil) }
    }

    // MARK: - 选取点击目标

    /// 在屏幕上框选随机区域
    func selectAreaOnScreen() {
        guard !isActive, !isRecording else { return }

        screenPicker.begin(mode: .area) { [weak self] rect in
            guard let self, let rect else { return }  // nil 表示用户取消

            self.settings.selectedArea = rect
            self.settings.areaAnchor = WindowAnchor.topmostWindow(
                atAppKitPoint: CGPoint(x: rect.midX, y: rect.midY)
            )
        }
    }

    /// 在屏幕上点选固定位置
    func pickPositionOnScreen() {
        guard !isActive, !isRecording else { return }

        screenPicker.begin(mode: .point) { [weak self] rect in
            guard let self, let rect else { return }
            self.setFixedPosition(rect.origin)
        }
    }

    private func setFixedPosition(_ location: CGPoint) {
        settings.fixedPosition = CGPoint(x: location.x.rounded(), y: location.y.rounded())
        settings.fixedAnchor = WindowAnchor.topmostWindow(atAppKitPoint: location)
    }

    /// 在屏幕上闪现当前的点击目标（已计入目标窗口的位移）
    func previewTarget() {
        switch settings.clickMode {
        case .followMouse:
            break

        case .fixed:
            guard let position = settings.fixedPosition else { return }
            highlighter.flash(point: offsetPoint(position, by: settings.activeAnchor))

        case .randomArea:
            guard let area = settings.selectedArea else { return }
            let origin = offsetPoint(area.origin, by: settings.activeAnchor)
            highlighter.flash(area: CGRect(origin: origin, size: area.size))

        case .sequence:
            guard !settings.steps.isEmpty else { return }
            highlighter.flash(numberedPoints: settings.steps.map { step in
                offsetPoint(step.position, by: settings.followWindow ? step.anchor : nil)
            })
        }
    }

    /// 把一个 AppKit 坐标加上目标窗口自选取以来的位移。
    /// 窗口位移是 Quartz 坐标（y 向下），换算成 AppKit 坐标要把 y 取反。
    private func offsetPoint(_ point: CGPoint, by anchor: WindowAnchor?) -> CGPoint {
        let offset = anchor?.currentOffset() ?? .zero
        return CGPoint(x: point.x + offset.x, y: point.y - offset.y)
    }

    // MARK: - 多点序列

    /// 在屏幕上点选一个位置，作为新的一步加到序列末尾
    func addStepOnScreen() {
        guard !isActive, !isRecording else { return }

        screenPicker.begin(mode: .point) { [weak self] rect in
            guard let self, let rect else { return }
            self.appendClickStep(at: rect.origin)
        }
    }

    /// 新加的点击步骤沿用"点击设置"里当前选的按键和点击类型
    private func appendClickStep(at location: CGPoint) {
        var step = SequenceStep(position: CGPoint(x: location.x.rounded(), y: location.y.rounded()))
        step.button = settings.mouseButton
        step.clickCount = settings.clickType.clickCount
        step.anchor = WindowAnchor.topmostWindow(atAppKitPoint: location)
        settings.steps.append(step)
    }

    func removeStep(id: SequenceStep.ID) {
        settings.steps.removeAll { $0.id == id }
    }

    /// 把一步上移（offset = -1）或下移（offset = 1）
    func moveStep(id: SequenceStep.ID, by offset: Int) {
        guard let index = settings.steps.firstIndex(where: { $0.id == id }) else { return }
        let target = index + offset
        guard settings.steps.indices.contains(target) else { return }
        settings.steps.swapAt(index, target)
    }

    /// 清空前先记进历史，误点了还能找回来
    func clearSteps() {
        rememberCurrentSteps()
        settings.steps.removeAll()
    }

    // MARK: - 历史记录

    /// 用历史记录里的一条替换当前的步骤；当前的步骤先记进历史
    func restoreHistory(id: SequenceHistoryEntry.ID) {
        guard !isActive, !isRecording,
              let entry = history.entries.first(where: { $0.id == id }) else { return }

        rememberCurrentSteps()
        settings.steps = entry.steps
        // 记录时的窗口现在可能已经关了
        settings.dropStaleAnchors()
    }

    func removeHistory(id: SequenceHistoryEntry.ID) {
        updateHistory { $0.remove(id: id) }
    }

    func clearHistory() {
        updateHistory { $0.removeAll() }
    }

    private func rememberCurrentSteps() {
        let steps = settings.steps
        updateHistory { $0.record(steps) }
    }

    private func updateHistory(_ change: (inout SequenceHistory) -> Void) {
        var updated = history
        change(&updated)
        guard updated != history else { return }
        history = updated
        historyStore?.save(updated)
    }

    // MARK: - 录制

    /// 开始录制鼠标操作。录制期间收起本应用的窗口，屏幕顶部显示提示条；
    /// 按 Esc 或停止快捷键结束，录到的步骤追加到序列末尾。
    func startRecording() {
        guard !isActive, !isRecording else { return }

        // 监听全局事件需要辅助功能权限
        guard accessibility.hasPermission else {
            accessibility.requestPermission()
            return
        }

        isRecording = true
        windowsHiddenForRecording = NSApp.windows.filter { $0.isVisible }
        windowsHiddenForRecording.forEach { $0.orderOut(nil) }

        recordingIndicator.show(text: recordingText(steps: 0))
        recorder.start(
            onChange: { [weak self] count in
                guard let self else { return }
                self.recordingIndicator.update(text: self.recordingText(steps: count))
            },
            onEscape: { [weak self] in
                self?.stopRecording()
            }
        )
    }

    func stopRecording() {
        guard isRecording else { return }

        let recorded = recorder.stop()
        isRecording = false
        recordingIndicator.hide()

        windowsHiddenForRecording.forEach { $0.makeKeyAndOrderFront(nil) }
        windowsHiddenForRecording.removeAll()
        NSApp.activate(ignoringOtherApps: true)

        settings.steps.append(contentsOf: recorded)
    }

    private func recordingText(steps: Int) -> String {
        String(format: "recording_hint".localized, steps)
    }

    // MARK: - 快捷键

    private func handle(_ action: HotkeyAction) {
        switch action {
        case .start:
            start()

        case .stop:
            if isRecording {
                stopRecording()
            } else {
                stop()
            }

        case .capture:
            guard !isActive, !isRecording else { return }

            switch settings.clickMode {
            case .followMouse:
                break
            case .fixed:
                // 固定位置：立即记下光标所在位置
                setFixedPosition(NSEvent.mouseLocation)
            case .randomArea:
                // 随机区域：开始框选
                selectAreaOnScreen()
            case .sequence:
                // 多点序列：把光标所在位置加为新的一步
                appendClickStep(at: NSEvent.mouseLocation)
            }
        }
    }
}
