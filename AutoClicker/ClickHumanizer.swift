//
//  ClickHumanizer.swift
//  AutoClicker
//
//  人性化模拟 - 为每一次点击生成间隔、位置和按下时长
//

import Foundation
import CoreGraphics
import AppKit

/// 一次运行期间的随机状态。每次启动点击时新建一个。
///
/// 真人的点击不是"均匀随机"的，这里模拟三个特征：
/// - 间隔呈右偏分布：大多数接近设定值，偶尔明显变慢，很少明显变快（对数正态）
/// - 节奏有惯性：这一下慢了，下一下也倾向于慢（一阶自回归）
/// - 落点聚集在目标附近而不是均匀铺满方形（二维高斯）
struct ClickHumanizer {

    /// 相邻两次间隔的相关系数（节奏惯性）
    static let rhythmCorrelation: Double = 0.35

    /// 节奏偏移被截断的范围（单位：标准差），左短右长形成右偏
    static let rhythmRange: ClosedRange<Double> = -2...3

    private let configuration: ClickConfiguration
    private var rng: any RandomNumberGenerator
    private var rhythm: Double = 0

    init(configuration: ClickConfiguration, rng: any RandomNumberGenerator = SystemRandomNumberGenerator()) {
        self.configuration = configuration
        self.rng = rng
    }

    /// 延迟波动换算成的比例 (0...1)
    private var variation: Double {
        min(max(configuration.randomDelayPercent, 0), 100) / 100
    }

    // MARK: - 间隔

    /// 下一次点击前的间隔（秒），以设定的点击间隔为基准
    mutating func nextInterval() -> TimeInterval {
        humanizedDelay(configuration.intervalMs / 1000.0)
    }

    /// 给一段等待时间加上真人式的波动。
    ///
    /// 中位数等于 `base`；波动为 v 时取值范围是 `base × e^(-v) ... base × e^(1.5v)`，
    /// 例如 20% 时约为 0.82 ~ 1.35 倍。未开启波动时原样返回。
    mutating func humanizedDelay(_ base: TimeInterval) -> TimeInterval {
        let variation = self.variation
        guard variation > 0 else { return max(0.001, base) }

        let rho = Self.rhythmCorrelation
        rhythm = rho * rhythm + (1 - rho * rho).squareRoot() * gaussian()

        let z = min(max(rhythm, Self.rhythmRange.lowerBound), Self.rhythmRange.upperBound)
        return max(0.001, base * exp(variation / 2 * z)) // 最小 1ms
    }

    // MARK: - 按下时长

    /// 鼠标按下到抬起之间保持的时间（秒）。
    ///
    /// 只在开启了延迟波动时生效：真人按键约保持 30~200ms，而瞬间按下抬起是脚本最明显的特征。
    /// 不超过 `interval`（这次点击前的间隔）的 40%，所以不会拖慢高频点击。未开启波动时返回 0。
    mutating func nextHoldDuration(within interval: TimeInterval) -> TimeInterval {
        guard variation > 0 else { return 0 }

        let natural = min(max(0.075 * exp(0.25 * gaussian()), 0.03), 0.2)
        return min(natural, max(0, interval) * 0.4)
    }

    // MARK: - 位置

    /// 下一次点击的位置（AppKit 全局坐标，原点在主显示器左下角）。仅用于重复点击的三种模式
    mutating func nextPosition() -> CGPoint {
        switch configuration.clickMode {
        case .followMouse:
            // 跟随鼠标：不加抖动，否则点击会把光标越带越远
            return NSEvent.mouseLocation

        case .fixed, .sequence:
            return jittered(configuration.targetPosition)

        case .randomArea:
            // 随机区域内任意位置
            let area = configuration.randomArea.standardized
            return CGPoint(
                x: Double.random(in: area.minX...area.maxX, using: &rng),
                y: Double.random(in: area.minY...area.maxY, using: &rng)
            )
        }
    }

    /// 给一个目标位置加上抖动：二维高斯，落点集中在目标附近，超出抖动半径的拉回到边界上
    mutating func jittered(_ target: CGPoint) -> CGPoint {
        let radius = configuration.randomPositionJitter
        guard radius > 0 else { return target }

        var dx = gaussian() * radius / 2
        var dy = gaussian() * radius / 2
        let distance = (dx * dx + dy * dy).squareRoot()
        if distance > radius {
            dx *= radius / distance
            dy *= radius / distance
        }
        return CGPoint(x: target.x + dx, y: target.y + dy)
    }

    // MARK: - Private

    /// 标准正态分布随机数（Box-Muller）
    private mutating func gaussian() -> Double {
        let u1 = Double.random(in: Double.leastNonzeroMagnitude...1, using: &rng)
        let u2 = Double.random(in: 0..<1, using: &rng)
        return (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
    }
}
