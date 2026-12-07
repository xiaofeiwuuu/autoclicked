//
//  SettingsView.swift
//  AutoClicker
//
//  设置视图
//

import SwiftUI

struct SettingsView: View {
    @ObservedObject var localizationManager = LocalizationManager.shared
    @ObservedObject var themeManager = ThemeManager.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 16) {
            Text("settings".localized)
                .font(.system(size: 15, weight: .semibold))

            GlassCard {
                SettingRow(title: "language".localizedLabel) {
                    languageMenu
                }

                SettingRow(title: "theme".localizedLabel) {
                    GlassSegmented(
                        options: AppTheme.allCases,
                        title: { $0.displayName },
                        selection: $themeManager.currentTheme
                    )
                    .frame(width: 210)
                }
            }

            Button(action: { dismiss() }) {
                Text("ok".localized)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(GlassButtonStyle(tint: .accentColor, prominent: true, height: 34))
            .keyboardShortcut(.defaultAction)
        }
        .padding(18)
        .frame(width: 360)
        .background(GlassWindowBackground().ignoresSafeArea())
        .preferredColorScheme(themeManager.currentTheme.colorScheme)
    }

    /// 语言有 8 种，放不进分段控件，用下拉菜单
    private var languageMenu: some View {
        let palette = GlassPalette(scheme: colorScheme)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

        return Menu {
            ForEach(AppLanguage.allCases, id: \.self) { language in
                Button(action: {
                    localizationManager.currentLanguage = language
                }) {
                    if language == localizationManager.currentLanguage {
                        Label(language.displayName, systemImage: "checkmark")
                    } else {
                        Text(language.displayName)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(localizationManager.currentLanguage.displayName)
                    .font(.system(size: 12, weight: .medium))
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .frame(width: 210, height: 28)
            .background(shape.fill(palette.inset))
            .overlay(shape.strokeBorder(palette.hairline, lineWidth: 1))
            .contentShape(shape)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}
