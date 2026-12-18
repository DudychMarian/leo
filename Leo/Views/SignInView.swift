import SwiftUI
import AuthenticationServices

/// First screen when no one is signed in.
struct SignInView: View {
    @Environment(\.colorScheme) private var colorScheme
    private var account = AccountStore.shared
    @State private var inviteCode = ""

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            Image("AbstractHero")
                .resizable()
                .scaledToFit()
                .frame(width: 180)
                .accessibilityLabel("Leo")
            Text("Your food journal,\nwritten like a note.")
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
                .padding(.top, 28)
            Text("Type, say or snap what you ate. Leo works out the calories and macros.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 10)
                .padding(.horizontal, 12)
            Spacer()

            VStack(spacing: 14) {
                if account.isWorking {
                    ProgressView()
                        .frame(height: 54)
                } else {
                    #if LEO_PERSONAL
                    // Built with a free Apple developer account, which can't use Sign in with Apple.
                    TextField("Invite code", text: $inviteCode)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.body.monospaced())
                        .multilineTextAlignment(.center)
                        .frame(height: 54)
                        .leoGlass(in: .capsule, interactive: false)
                        .submitLabel(.go)
                        .onSubmit { Task { await account.signIn(inviteCode: inviteCode) } }
                    Button {
                        Task { await account.signIn(inviteCode: inviteCode) }
                    } label: {
                        Text("Continue")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .leoGlass(in: .capsule, tint: .accentColor)
                    }
                    .buttonStyle(.haptic(.plain))
                    .disabled(inviteCode.trimmingCharacters(in: .whitespaces).isEmpty)
                    #else
                    SignInWithAppleButton(.continue) { request in
                        account.prepare(request)
                    } onCompletion: { result in
                        Task { await account.complete(result) }
                    }
                    .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                    .frame(height: 54)
                    .clipShape(.capsule)
                    #endif

                    #if DEBUG && targetEnvironment(simulator)
                    // Only the local dev server offers a test account.
                    Button("Use test account") {
                        Task { await account.signInForTesting() }
                    }
                    .font(.subheadline.weight(.medium))
                    #endif
                }

                if let message = account.errorMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }

                Text("Your journal is saved to your account so it's safe if you change phones. [Privacy Policy](\(AppConfig.privacyPolicyURL.absoluteString))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .tint(.secondary)
            }
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
        .background { PageBackground() }
    }
}
