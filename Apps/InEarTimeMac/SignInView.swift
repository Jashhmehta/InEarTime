import SwiftUI

/// Shown once per Mac. supabase-swift stores the session in the keychain and
/// refreshes it, so the password is never kept by us and never typed again.
struct SignInView: View {
    let engine: TrackerEngine

    @State private var email = ""
    @State private var password = ""
    @State private var isWorking = false
    @FocusState private var focus: Field?

    private enum Field { case email, password }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sign in to Supabase")
                .font(.headline)
            Text("The same email and password you created in the Supabase dashboard.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            TextField("Email", text: $email)
                .textContentType(.username)
                .focused($focus, equals: .email)
                .onSubmit { focus = .password }

            SecureField("Password", text: $password)
                .textContentType(.password)
                .focused($focus, equals: .password)
                .onSubmit { submit() }

            if let error = engine.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button(isWorking ? "Signing in…" : "Sign in") { submit() }
                    .buttonStyle(.borderedProminent)
                    .disabled(isWorking || email.isEmpty || password.isEmpty)
            }
        }
        .textFieldStyle(.roundedBorder)
        .onAppear { focus = .email }
    }

    private func submit() {
        guard !email.isEmpty, !password.isEmpty, !isWorking else { return }
        isWorking = true
        Task {
            await engine.signIn(email: email, password: password)
            isWorking = false
            if engine.isSignedIn { password = "" }
        }
    }
}
