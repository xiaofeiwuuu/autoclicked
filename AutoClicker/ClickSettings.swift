//
//  ClickSettings.swift
//  AutoClicker
//
//  用户在界面上设置的全部内容
//

import Foundation
import CoreGraphics

/// 时间单位
enum TimeUnit: String, CaseIterable, Codable {
    case milliseconds = "ms"
    case seconds = "s"
    case minutes = "min"

    /// 换算成毫秒的倍数
    var multiplier: Double {
        switch self {
        case .milliseconds: return 1
        case .seconds: return 1000
        case .minutes: return 60000
        }
    }

    var displayName: String {
        switch self {
        case .milliseconds: return "milliseconds".localized
        case .seconds: return "seconds".localized
        case .minutes: return "minutes".localized
        }
    }
}

/// 运行时长的单位
enum DurationUnit: String, CaseIterable, Codable {
    case seconds
    case minutes
    case hours

    /// 换算成秒的倍数
    var multiplier: Double {
        switch self {
        case .seconds: return 1
        case .minutes: return 60
        case .hours: return 3600
        }
    }

    var displayName: String {
        switch self {
        case .seconds: return "seconds".localized
        case .minutes: return "minutes".localized
        case .hours: return "hours".localized
        }
    }
}

/// 界面上的全部设置，是唯一的数据来源。
///
/// 与 `ClickConfiguration` 的区别：这里是"用户填了什么"（保留各模式各自的输入，切换模式不丢失），
/// `ClickConfiguration` 是启动那一刻换算出来、交给引擎执行的结果。
/// 保持 Codable，保存配置或做成多套方案时直接序列化这个结构即可。
struct ClickSettings: Codable, Equatable {

    // MARK: - 点击设置

    var intervalValue: Double = 2
    var timeUnit: TimeUnit = .seconds
    /// 点击次数（0 表示无限）
    var clickCount: Int = 0
    /// 运行时长（0 表示不限）。与点击次数同时设置时，先到哪个就停
    var durationValue: Double = 0
    var durationUnit: DurationUnit = .minutes
    var mouseButton: MouseButton = .left
    var clickType: ClickType = .single
    var clickMode: ClickMode = .followMouse
    /// 延迟启动秒数（0 表示立即启动）
    var delayStartSeconds: Int = 0

    // MARK: - 人性化设置

    var randomDelayPercent: Double = 0
    var randomPositionJitter: Double = 0

    // MARK: - 点击目标（AppKit 全局坐标）

    /// 固定位置，nil 表示尚未选取
    var fixedPosition: CGPoint?
    /// 选取固定位置时所在的窗口
    var fixedAnchor: WindowAnchor?

    /// 随机区域，nil 表示尚未框选
    var selectedArea: CGRect?
    /// 框选区域时所在的窗口
    var areaAnchor: WindowAnchor?

    /// 多点序列的步骤（手动添加或录制得到）
    var steps: [SequenceStep] = []

    /// 目标窗口移动时点击是否跟着走
    var followWindow: Bool = true

    // MARK: - 换算

    var intervalMs: Double {
        intervalValue * timeUnit.multiplier
    }

    /// 当前模式下是否具备启动条件
    var canStart: Bool {
        intervalMs > 0 && hasTarget
    }

    /// 当前模式是否已经有点击目标
    var hasTarget: Bool {
        switch clickMode {
        case .followMouse: return true
        case .fixed: return fixedPosition != nil
        case .randomArea: return selectedArea != nil
        case .sequence: return !steps.isEmpty
        }
    }

    /// 当前模式下选取时记下的窗口（不考虑"跟随窗口"开关）
    var pickedAnchor: WindowAnchor? {
        switch clickMode {
        case .followMouse: return nil
        case .fixed: return fixedAnchor
        case .randomArea: return areaAnchor
        case .sequence: return steps.lazy.compactMap(\.anchor).first
        }
    }

    /// 实际生效的跟随窗口
    var activeAnchor: WindowAnchor? {
        followWindow ? pickedAnchor : nil
    }

    /// 换算成交给引擎执行的配置
    func makeConfiguration() -> ClickConfiguration {
        var configuration = ClickConfiguration()
        configuration.intervalMs = intervalMs
        configuration.clickCount = max(0, clickCount)  // 负数按无限处理
        configuration.maxDuration = max(0, durationValue * durationUnit.multiplier)
        configuration.mouseButton = mouseButton
        configuration.clickType = clickType
        configuration.clickMode = clickMode
        configuration.randomDelayPercent = randomDelayPercent
        configuration.randomPositionJitter = randomPositionJitter
        configuration.targetPosition = fixedPosition ?? .zero
        configuration.randomArea = selectedArea ?? .zero
        // 序列模式下每一步有自己的窗口；关掉"跟随窗口"就把它们都去掉
        configuration.windowAnchor = clickMode == .sequence ? nil : activeAnchor
        configuration.steps = followWindow ? steps : steps.map { step in
            var step = step
            step.anchor = nil
            return step
        }
        return configuration
    }

    /// 去掉已经不存在的窗口。窗口编号只在当次开机期间有效，从磁盘读回的设置里大多已经失效；
    /// 留着的话引擎会认为"目标窗口已关闭"而立刻结束运行。
    mutating func dropStaleAnchors() {
        if fixedAnchor?.currentOffset() == nil { fixedAnchor = nil }
        if areaAnchor?.currentOffset() == nil { areaAnchor = nil }
        for index in steps.indices where steps[index].anchor?.currentOffset() == nil {
            steps[index].anchor = nil
        }
    }
}

// MARK: - 保存

/// 把设置存进 UserDefaults，下次启动时恢复
struct SettingsStore {
    /// 结构有不兼容的改动时换一个新的键，旧数据自然作废
    static let key = "click_settings_v1"

    let defaults: UserDefaults

    func load() -> ClickSettings? {
        guard let data = defaults.data(forKey: Self.key) else { return nil }
        // 读不出来（比如新版本加了字段）就当作没有保存过，回到默认设置
        return try? JSONDecoder().decode(ClickSettings.self, from: data)
    }

    func save(_ settings: ClickSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
