import SwiftUI

struct SignInView: View {
    let session: AppSession
    @State private var email = ""
    @State private var password = ""
    @State private var code = ""
    @State private var recovery = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 14) {
                    Image(systemName: "house.lodge")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(Color.parsonageGreen)
                        .frame(width: 62, height: 62)
                        .background(Color.parsonageGreen.opacity(0.13), in: RoundedRectangle(cornerRadius: 19))
                        .accessibilityHidden(true)
                    Text("Parsonage")
                        .font(.system(.largeTitle, design: .serif, weight: .bold))
                    Text(session.challenge == nil ? "Your family’s calendar and meals, together." : "Enter the code from your authenticator app or use a recovery code.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 15) {
                    if session.challenge == nil {
                        credential("Email") {
                            TextField("Email address", text: $email)
                                .keyboardType(.emailAddress)
                                .textContentType(.username)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        credential("Password") {
                            SecureField("Password", text: $password)
                                .textContentType(.password)
                                .onSubmit(signIn)
                        }
                    } else {
                        credential(recovery ? "Recovery code" : "Authenticator code") {
                            TextField(recovery ? "Recovery code" : "6-digit code", text: $code)
                                .keyboardType(recovery ? .asciiCapable : .numberPad)
                                .textContentType(.oneTimeCode)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .onSubmit(signIn)
                        }
                        Button(recovery ? "Use an authenticator code" : "Use a recovery code") {
                            recovery.toggle()
                            code = ""
                        }
                        .font(.callout)
                    }

                    if let error = session.error {
                        Label(error, systemImage: "exclamationmark.circle")
                            .font(.callout)
                            .foregroundStyle(.red)
                    }

                    Button(action: signIn) {
                        HStack {
                            if session.working { ProgressView().tint(.white) }
                            Text(session.challenge == nil ? "Sign in" : "Verify and sign in")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!canSubmit)

                    if session.challenge != nil {
                        Button("Back to sign in") {
                            session.restartSignIn()
                            code = ""
                            recovery = false
                        }
                        .disabled(session.working)
                    } else {
                        Link("Forgot your password?", destination: URL(string: "https://parsonage.haydenindustries.com/app/forgot-password")!)
                            .font(.callout)
                    }
                }
            }
            .frame(maxWidth: 390)
            .padding(.horizontal, 26)
            .padding(.vertical, 42)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private var canSubmit: Bool {
        guard !session.working else { return false }
        if session.challenge == nil { return !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty }
        return recovery ? !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty : code.count == 6 && code.allSatisfy(\.isASCII) && code.allSatisfy(\.isNumber)
    }

    private func signIn() {
        guard canSubmit else { return }
        Task {
            if session.challenge == nil {
                await session.signIn(email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
                password = ""
            } else {
                await session.verify(code: code.trimmingCharacters(in: .whitespacesAndNewlines), usingRecoveryCode: recovery)
                code = ""
            }
        }
    }

    private func credential<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.subheadline.weight(.semibold))
            content()
                .padding(13)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.10)))
                .accessibilityLabel(title)
        }
    }
}
