import SwiftUI
import YoruMimizukuKit

/// The settings screen: a left sidebar listing categories and a right pane that
/// shows the controls for the selected category. Currently exposes appearance
/// (randoma11y theming) and display (timeline density) settings. Hosted as the
/// content of the app's `Settings { }` scene (`YoruMimizukuApp.swift`), so the
/// window's title bar and close control are the OS's own — this view no longer
/// draws its own title/close row, which would otherwise double up with (and, for
/// close, be redundant with) the native window chrome.
struct SettingsView: View {
    @EnvironmentObject private var theme: ThemeStore

    @State private var selection: SettingsTab = .appearance

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider().overlay(theme.divider)
            detail
        }
        .frame(minWidth: 640, minHeight: 440)
        .background(theme.background)
        .navigationTitle("設定")
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(SettingsTab.allCases) { tab in
                sidebarRow(tab)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: 190, alignment: .leading)
        .background(theme.surface.opacity(0.4))
    }

    private func sidebarRow(_ tab: SettingsTab) -> some View {
        let isSelected = selection == tab
        return Button {
            selection = tab
        } label: {
            Label { Text(tab.title) } icon: { Image.icon(tab.icon) }
                .font(.app(.callout, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? theme.primaryText : theme.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(isSelected ? theme.accent.opacity(0.16) : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var detail: some View {
        switch selection {
        case .appearance:
            AppearanceSettingsView()
        case .font:
            FontSettingsContentView()
        case .display:
            DisplaySettingsContentView()
        case .notifications:
            NotificationSettingsContentView()
        case .update:
            UpdateSettingsView()
        }
    }
}

/// Categories shown in the settings sidebar.
private enum SettingsTab: String, CaseIterable, Identifiable {
    case appearance
    case font
    case display
    case notifications
    case update

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appearance: return "配色"
        case .font: return "フォント"
        case .display: return "表示"
        case .notifications: return "通知"
        case .update: return "アップデート"
        }
    }

    var icon: AppIcon {
        switch self {
        case .appearance: return .palette
        case .font: return .type
        case .display: return .rows2
        case .notifications: return .bell
        case .update: return .circleArrowDown
        }
    }
}

// MARK: - Appearance

/// Theme settings: the window follows the system's light/dark appearance; a
/// randoma11y.com URL optionally replaces the background/text pair.
private struct AppearanceSettingsView: View {
    @EnvironmentObject private var theme: ThemeStore

    @State private var urlInput: String = ""
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                urlField
                if let errorMessage {
                    Text(errorMessage)
                        .font(.app(.caption))
                        .foregroundStyle(theme.error)
                }
                preview
                actions
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { urlInput = theme.sourceURL }
    }

    private var urlField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("randoma11y の URL")
                .font(.app(.caption))
                .foregroundStyle(theme.secondaryText)
            HStack(spacing: 8) {
                TextField("https://randoma11y.com/%2344403c/%23fafaf9", text: $urlInput)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(apply)
                Button("適用", action: apply)
                    .buttonStyle(.borderedProminent)
                    .disabled(urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Text("背景と文字の色だけを置き換えます。明るい外観では明るい方を、暗い外観では暗い方を背景にします。")
                .font(.app(.caption2))
                .foregroundStyle(theme.secondaryText)
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("プレビュー")
                .font(.app(.caption))
                .foregroundStyle(theme.secondaryText)
            VStack(alignment: .leading, spacing: 6) {
                Text("表示名")
                    .font(.app(.headline))
                    .foregroundStyle(theme.primaryText)
                Text("いまどうしてる? — あいうえお Aa 123")
                    .font(.app(.callout))
                    .foregroundStyle(theme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(theme.background)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(theme.divider, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Spacer()
            Button("デフォルトに戻す") {
                theme.reset()
                urlInput = ""
                errorMessage = nil
            }
        }
    }

    private func apply() {
        let trimmed = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            try theme.apply(urlString: trimmed)
            errorMessage = nil
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    private static func message(for error: Error) -> String {
        switch error as? RandomA11yParseError {
        case .invalidURL:
            return "URL の形式が正しくありません。"
        case .wrongHost:
            return "randoma11y.com の URL を入力してください。"
        case .missingColors:
            return "URL に色が 2 つ含まれていません。"
        case .unsupportedColor(let value):
            return "対応していない色の指定です: \(value)"
        case .none:
            return "配色を適用できませんでした。"
        }
    }
}

// MARK: - Font

/// Font settings: pick any installed font family for the whole UI, preview it,
/// and reset to the default. The chosen family is persisted by `FontSettingsStore`.
private struct FontSettingsContentView: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var fontSettings: FontSettingsStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("フォントファミリ")
                        .font(.app(.caption))
                        .foregroundStyle(theme.secondaryText)
                    HStack(spacing: 8) {
                        familyPicker
                        Button("デフォルトに戻す") { fontSettings.reset() }
                            .disabled(fontSettings.isDefault)
                    }
                    Text("タイムラインや会話の文字に適用されます。")
                        .font(.app(.caption2))
                        .foregroundStyle(theme.secondaryText)
                }

                sizeControl

                preview
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var familyPicker: some View {
        Picker("フォントファミリ", selection: $fontSettings.family) {
            Text("システム").font(.system(size: 13)).tag(AppTypography.systemFamily)
            Divider()
            ForEach(fontSettings.availableFamilies, id: \.self) { name in
                Text(name)
                    .font(.custom(name, size: 13))
                    .tag(name)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .frame(maxWidth: 280, alignment: .leading)
    }

    private var sizeControl: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("フォントサイズ(本文)")
                    .font(.app(.caption))
                    .foregroundStyle(theme.secondaryText)
                Spacer()
                Stepper(
                    value: $fontSettings.baseSize,
                    in: Double(AppTypography.minBaseSize)...Double(AppTypography.maxBaseSize),
                    step: 1
                ) {
                    Text("\(Int(fontSettings.baseSize.rounded())) pt")
                        .font(.app(.callout))
                        .foregroundStyle(theme.primaryText)
                        .monospacedDigit()
                }
            }
            Text("見出しや補助テキストも比例して変わります。")
                .font(.app(.caption2))
                .foregroundStyle(theme.secondaryText)
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("プレビュー")
                .font(.app(.caption))
                .foregroundStyle(theme.secondaryText)
            VStack(alignment: .leading, spacing: 6) {
                Text(fontSettings.family == AppTypography.systemFamily ? "システム" : fontSettings.family)
                    .font(.app(.headline))
                    .foregroundStyle(theme.primaryText)
                Text("吾輩は猫である。名前はまだ無い。The quick brown fox 0123456789")
                    .font(.app(.callout))
                    .foregroundStyle(theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(theme.surface.opacity(0.4))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.hairline, lineWidth: 1))
        }
    }
}

// MARK: - Display

/// Display settings: the appearance, the sidebar scenery, and how densely
/// conversation posts are rendered.
private struct DisplaySettingsContentView: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var displaySettings: DisplaySettingsStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("外観")
                        .font(.app(.caption))
                        .foregroundStyle(theme.secondaryText)
                    Picker("外観", selection: $displaySettings.appearance) {
                        Text("システムに合わせる").tag(AppearanceMode.system)
                        Text("ライト").tag(AppearanceMode.light)
                        Text("ダーク").tag(AppearanceMode.dark)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                VStack(alignment: .leading, spacing: 6) {
                    Toggle(isOn: $displaySettings.showsSidebarScenery) {
                        Text("サイドバーに夜景を表示")
                            .font(.app(.callout))
                            .foregroundStyle(theme.primaryText)
                    }
                    Text("一覧の下に余白があるときだけ表示します。")
                        .font(.app(.caption2))
                        .foregroundStyle(theme.secondaryText)
                }

                Divider().overlay(theme.divider)

                VStack(alignment: .leading, spacing: 6) {
                    Text("表示密度")
                        .font(.app(.caption))
                        .foregroundStyle(theme.secondaryText)
                    Picker("表示密度", selection: $displaySettings.density) {
                        Text("コンパクト").tag(DisplayDensity.compact)
                        Text("ゆとり").tag(DisplayDensity.comfortable)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Text("右の欄の会話に適用されます。タイムラインと作者のページの一覧は、試作のレイアウトで固定です。")
                        .font(.app(.caption2))
                        .foregroundStyle(theme.secondaryText)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Notifications

/// In-app notification settings: how often the badge-bearing tabs poll for new
/// content, and whether the sidebar shows unread badges. OS banners and the Dock
/// badge are planned for a later release and are not configurable here yet.
private struct NotificationSettingsContentView: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var notificationSettings: NotificationSettingsStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("更新間隔")
                        .font(.app(.caption))
                        .foregroundStyle(theme.secondaryText)
                    Picker("更新間隔", selection: $notificationSettings.pollIntervalSeconds) {
                        ForEach(NotificationSettingsStore.intervalChoices, id: \.self) { seconds in
                            Text(Self.intervalLabel(seconds)).tag(seconds)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Text("フォロー中・通知・フィルターなどの各タブが新着を確認する間隔です。短くするほど早く反映されますが、通信と電力を多く使います。")
                        .font(.app(.caption2))
                        .foregroundStyle(theme.secondaryText)
                }

                Divider().overlay(theme.divider)

                VStack(alignment: .leading, spacing: 6) {
                    Toggle(isOn: $notificationSettings.showsUnreadBadges) {
                        Text("未読バッジを表示する")
                            .font(.app(.callout))
                            .foregroundStyle(theme.primaryText)
                    }
                    Text("サイドバーの各タブに未読・新着の件数を表示します。オフにしても新着の確認自体は続きます。")
                        .font(.app(.caption2))
                        .foregroundStyle(theme.secondaryText)
                }

                Toggle("Dock に通知の未読件数を表示", isOn: $notificationSettings.showsDockBadge)
                    .font(.app(.callout))
                    .foregroundStyle(theme.primaryText)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Human label for a polling interval in seconds (e.g. 15→"15秒", 300→"5分").
    private static func intervalLabel(_ seconds: Int) -> String {
        seconds < 60 ? "\(seconds)秒" : "\(seconds / 60)分"
    }
}
