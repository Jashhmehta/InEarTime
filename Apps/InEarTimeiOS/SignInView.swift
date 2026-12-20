import SwiftUI

/// Shown once per phone. supabase-swift keeps the session in the keychain and
/// refreshes it, so the password is typed once and never stored by us.
struct PhoneSignInView: View {
    let engine: PhoneTrackerEngine

    @State private var email = ""
    @State private var password = ""
    @State private var isWorking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Sign in")
                .font(.largeTitle.bold())
            Text("The same email and password as the Mac app.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            TextField("Email", text: $email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)

            SecureField("Password", text: $password)
                .textContentType(.password)
                .textFieldStyle(.roundedBorder)
                .onSubmit(submit)

            if let error = engine.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button(action: submit) {
                if isWorking {
                    ProgressView()
                } else {
                    Text("Sign in").frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(isWorking || email.isEmpty || password.isEmpty)

            Spacer()
        }
        .padding()
    }

    private func submit() {
        guard !email.isEmpty, !password.isEmpty else { return }
        isWorking = true
        Task {
            await engine.signIn(email: email, password: password)
            isWorking = false
            password = ""
        }
    }
}
