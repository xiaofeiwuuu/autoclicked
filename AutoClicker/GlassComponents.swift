//
//  GlassComponents.swift
//  AutoClicker
//
//  磨砂玻璃风格的界面组件
//

import SwiftUI
import AppKit

// MARK: - 窗口背景

/// 透出窗口后面内容的毛玻璃（NSVisualEffectView）
private struct VisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let isDark: Bool

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .active  // 窗口不在前台时也保持玻璃效果
        update(view)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        update(view)
    }

    private func update(_ view: NSVisualEffectView) {
        view.material = material
        // 明确指定外观：应用内主题可以和系统不一致，不能依赖继承
        view.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
    }
}

/// 窗口的玻璃背景。
///
/// 深色用 hudWindow（深色半透明）；浅色不能用它——hudWindow 在浅色外观下仍是灰的，
/// 所以浅色换成明亮的 popover 材质，再叠一层白把整体提亮。
struct GlassWindowBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark

        ZStack {
            VisualEffectView(material: isDark ? .hudWindow : .popover, isDark: isDark)
            // 浅色主题首先要看起来是白的，只保留一点透底，否则壁纸颜色染进来会显灰
            Color.white.opacity(isDark ? 0 : 0.78)
        }
    }
}

// MARK: - 配色

/// 玻璃层的配色。组件都从这里取色，深色 / 浅色模式各一套。
struct GlassPalette {
    let scheme: ColorScheme

    private var isDark: Bool { scheme == .dark }

    /// 浮在背景上的玻璃面（卡片、普通按钮）
    var surface: Color { isDark ? .white.opacity(0.07) : .white.opacity(0.85) }
    /// 凹进去的面（输入框、分段控件和滑块的轨道）
    var inset: Color { isDark ? .black.opacity(0.25) : .black.opacity(0.04) }
    /// 凸起的滑块（分段控件选中项）
    var thumb: Color { isDark ? .white.opacity(0.2) : .white.opacity(0.95) }
    /// 细描边
    var hairline: Color { isDark ? .white.opacity(0.12) : .black.opacity(0.08) }

    /// 玻璃边缘的高光：上亮下暗
    var edge: LinearGradient {
        LinearGradient(
            colors: isDark
                ? [.white.opacity(0.28), .white.opacity(0.04)]
                : [.white.opacity(0.95), .black.opacity(0.07)],  // 亮背景上靠下沿的淡描边把卡片托出来
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

private struct GlassPaletteKey: EnvironmentKey {
    static let defaultValue = GlassPalette(scheme: .light)
}

// MARK: - 卡片

/// 一块玻璃卡片，可带小标题
struct GlassCard<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GlassPalette(scheme: colorScheme)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            content
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(palette.surface))
        .overlay(shape.strokeBorder(palette.edge, lineWidth: 1))
        .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
    }
}

/// 卡片里的一行：左边标题，右边控件
struct SettingRow<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 13))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 8)
            content
        }
        .frame(minHeight: 28)
    }
}

// MARK: - 输入框

private struct GlassFieldModifier: ViewModifier {
    let width: CGFloat

    @FocusState private var isFocused: Bool
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let palette = GlassPalette(scheme: colorScheme)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

        content
            .textFieldStyle(.plain)
            .multilineTextAlignment(.center)
            .font(.system(size: 13, weight: .medium).monospacedDigit())
            .focused($isFocused)
            .padding(.horizontal, 8)
            .frame(width: width, height: 28)
            .background(shape.fill(palette.inset))
            .overlay(
                shape.strokeBorder(
                    isFocused ? Color.accentColor.opacity(0.9) : palette.hairline,
                    lineWidth: isFocused ? 1.5 : 1
                )
            )
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

extension View {
    /// 把 TextField 画成凹进玻璃里的输入框
    func glassField(width: CGFloat = 72) -> some View {
        modifier(GlassFieldModifier(width: width))
    }
}

/// 输入框后面的单位 / 说明小字
struct FieldCaption: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize()
    }
}

// MARK: - 分段选择

/// 玻璃分段控件：选中项是一块在轨道里滑动的凸起玻璃
struct GlassSegmented<Value: Hashable>: View {
    private let options: [Value]
    /// 每个选项的文字，在创建时就算好并存成值。
    /// 不能存"选项 → 文字"的函数：切换语言时选项和函数都没变，SwiftUI 会认为这个控件没变化而不重画，文字就停在旧语言。
    private let titles: [String]
    @Binding private var selection: Value
    private let height: CGFloat

    init(options: [Value], title: (Value) -> String, selection: Binding<Value>, height: CGFloat = 28) {
        self.options = options
        self.titles = options.map(title)
        self._selection = selection
        self.height = height
    }

    @Namespace private var namespace
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let palette = GlassPalette(scheme: colorScheme)
        let radius = height / 2.6

        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.element) { index, option in
                let isSelected = option == selection

                Text(titles[index])
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity)
                    .frame(height: height - 4)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: radius - 1, style: .continuous)
                                .fill(palette.thumb)
                                .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                                .matchedGeometryEffect(id: "thumb", in: namespace)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.snappy(duration: 0.22)) {
                            selection = option
                        }
                    }
                    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(palette.inset))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(palette.hairline, lineWidth: 1))
        .opacity(isEnabled ? 1 : 0.45)
    }
}

// MARK: - 滑块

struct GlassSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    private let thumbSize: CGFloat = 18
    private let trackHeight: CGFloat = 6

    var body: some View {
        let palette = GlassPalette(scheme: colorScheme)

        GeometryReader { geometry in
            let travel = max(1, geometry.size.width - thumbSize)
            let span = range.upperBound - range.lowerBound
            let fraction = span > 0 ? (value - range.lowerBound) / span : 0
            let thumbX = CGFloat(min(max(fraction, 0), 1)) * travel

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.inset)
                    .overlay(Capsule().strokeBorder(palette.hairline, lineWidth: 1))
                    .frame(height: trackHeight)

                Capsule()
                    .fill(Color.accentColor.gradient)
                    .frame(width: thumbX + thumbSize / 2, height: trackHeight)
                    .opacity(fraction > 0 ? 1 : 0)  // 在最左端时不露出一截填充

                Circle()
                    .fill(.white)
                    .overlay(Circle().strokeBorder(.black.opacity(0.08), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    .frame(width: thumbSize, height: thumbSize)
                    .offset(x: thumbX)
            }
            .frame(height: geometry.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let position = min(max((gesture.location.x - thumbSize / 2) / travel, 0), 1)
                        let raw = range.lowerBound + Double(position) * span
                        let stepped = step > 0 ? (raw / step).rounded() * step : raw
                        value = min(max(stepped, range.lowerBound), range.upperBound)
                    }
            )
        }
        .frame(height: 22)
        .opacity(isEnabled ? 1 : 0.4)
    }
}

// MARK: - 按钮

/// 玻璃按钮。`prominent` 用于主操作，用 `tint` 填充；否则是半透明的玻璃面
struct GlassButtonStyle: ButtonStyle {
    var tint: Color?
    var prominent: Bool = false
    var height: CGFloat = 30

    func makeBody(configuration: Configuration) -> some View {
        GlassButtonBody(configuration: configuration, tint: tint, prominent: prominent, height: height)
    }

    private struct GlassButtonBody: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color?
        let prominent: Bool
        let height: CGFloat

        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let palette = GlassPalette(scheme: colorScheme)
            let shape = RoundedRectangle(cornerRadius: height / 2.8, style: .continuous)
            let color = tint ?? .accentColor

            configuration.label
                .font(.system(size: prominent ? 14 : 12, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(prominent ? AnyShapeStyle(.white) : AnyShapeStyle(tint ?? .primary))
                .padding(.horizontal, 12)
                .frame(height: height)
                .background {
                    if prominent {
                        shape.fill(color.gradient)
                    } else {
                        shape.fill(tint.map { $0.opacity(0.14) } ?? palette.surface)
                    }
                }
                .overlay(shape.strokeBorder(palette.edge, lineWidth: 1).opacity(prominent ? 0.6 : 1))
                .shadow(color: prominent ? color.opacity(0.35) : .black.opacity(0.06), radius: prominent ? 8 : 3, y: 2)
                .opacity(isEnabled ? 1 : 0.4)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .brightness(configuration.isPressed ? -0.05 : 0)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
                .contentShape(shape)
        }
    }
}

// MARK: - 文案

extension String {
    /// 本地化后去掉末尾的冒号。文案文件里的标题带冒号，玻璃界面的行标题不需要。
    var localizedLabel: String {
        localized.trimmingCharacters(in: CharacterSet(charactersIn: ":： "))
    }
}
