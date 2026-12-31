import SwiftUI

/// A profile follow control with a stable width and an in-flight indicator.
struct FollowButton: View {
    let isFollowing: Bool
    let isSending: Bool
    let action: () -> Void
    @EnvironmentObject private var theme: ThemeStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Icon(.check, size: 14)
                Text("フォロー中")
            }
            .hidden()
            .overlay {
                HStack(spacing: 5) {
                    if isSending {
                        ProgressView()
                            .controlSize(.mini)
                            .environment(\.colorScheme, isFollowing ? colorScheme : (colorScheme == .dark ? .light : .dark))
                            .frame(width: 14, height: 14)
                    } else if isFollowing {
                        Icon(.check, size: 14)
                    }
                    Text(isFollowing ? "フォロー中" : "フォロー")
                }
            }
            .font(.appSize(13, weight: .bold))
            .foregroundStyle(isFollowing ? (isSending ? theme.secondaryText : theme.bodyText) : theme.accentForeground)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(isFollowing ? Color.clear : theme.accent, in: Capsule(style: .circular))
            .overlay { Capsule(style: .circular).strokeBorder(isFollowing ? theme.controlBorder : .clear, lineWidth: 1) }
            .contentShape(Capsule(style: .circular))
        }
        .buttonStyle(FollowPressStyle())
        .fixedSize()
        .disabled(isSending)
        .help(isFollowing ? "フォローを解除" : "フォローする")
        .accessibilityLabel(isFollowing ? "フォロー中" : "フォロー")
        .accessibilityValue(isSending ? "送信中" : "")
    }
}

private struct FollowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.8 : 1)
    }
}
