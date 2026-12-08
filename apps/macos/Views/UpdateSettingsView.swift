import SwiftUI

struct UpdateSettingsView: View {
    @EnvironmentObject private var theme: ThemeStore
    @EnvironmentObject private var updateController: UpdateController

    private var versionDisplay: String {
        UpdateBadgeState.versionDisplay(
            shortVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
            build: Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("現在のバージョン")
                        .font(.app(.caption))
                        .foregroundStyle(theme.secondaryText)
                    Text(versionDisplay)
                        .font(.app(.callout, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("配信チャンネル")
                        .font(.app(.caption))
                        .foregroundStyle(theme.secondaryText)
                    Picker("配信チャンネル", selection: $updateController.channel) {
                        ForEach(UpdateChannel.allCases) { channel in
                            Text(channel.title).tag(channel)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Text(updateController.channel.explanation)
                        .font(.app(.caption2))
                        .foregroundStyle(theme.secondaryText)
                    if updateController.channel == .development {
                        Text("リリース版に戻しても、自動では前のバージョンに戻りません。今の開発版より新しいリリース版が出ると、アップデートの確認で案内されます。すぐに戻すには再インストールしてください。")
                            .font(.app(.caption2))
                            .foregroundStyle(theme.star)
                    }
                }

                Toggle("起動時に自動で確認", isOn: Binding(
                    get: { updateController.automaticallyChecksForUpdates },
                    set: { updateController.automaticallyChecksForUpdates = $0 }
                ))

                Button {
                    updateController.checkForUpdates()
                } label: {
                    Label { Text("今すぐ確認") } icon: { Image.icon(.rotateCw) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!updateController.canCheckForUpdates)

                if updateController.updateAvailable {
                    Label { Text("アップデートがあります。") } icon: { Image.icon(.circleArrowDown) }
                        .font(.app(.callout))
                        .foregroundStyle(theme.accent)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
