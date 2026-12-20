import SwiftUI
import YoruMimizukuKit

/// The login screen: handle input and a sign-in button bound to `LoginViewModel`.
struct LoginView: View {
    @ObservedObject var model: LoginViewModel
    @EnvironmentObject private var theme: ThemeStore
    var onAuthenticated: (String) -> Void

    var body: some View {
        VStack(spacing: 18) {
            // No app name or logo inside the window; the Dock carries the icon.
            Text("Bluesky にログイン")
                .font(.app(.title2, weight: .semibold))
                .foregroundStyle(theme.primaryText)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 8)

            TextField("handle (例: alice.bsky.social)", text: $model.handle)
                .textFieldStyle(.roundedBorder)
                .frame(width: 280)
                .disabled(model.state == .authenticating)

            Button {
                Task {
                    await model.submit()
                    if case let .authenticated(did) = model.state { onAuthenticated(did) }
                }
            } label: {
                if model.state == .authenticating {
                    ProgressView().controlSize(.small)
                } else {
                    Text("ログイン").bold()
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(theme.accent)
            .disabled(!model.canSubmit)

            if case let .failed(message) = model.state {
                Text(message).font(.app(.caption)).foregroundStyle(theme.error).frame(width: 280)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.canvas)
    }
}
