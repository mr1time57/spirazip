import SwiftUI

/// Password prompt with show/hide toggle, inline error and retry.
struct PasswordSheet: View {
    let title: String
    let message: String
    /// Calls back with (success, errorMessage). The sheet dismisses itself on success.
    let onSubmit: (String, @escaping (Bool, String?) -> Void) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var password: String = ""
    @State private var showPassword: Bool = false
    @State private var isChecking: Bool = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    Image(systemName: "lock.fill")
                        .foregroundStyle(Theme.accent)
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(Color.secondaryText)
                }

                HStack(spacing: 8) {
                    Group {
                        if showPassword {
                            TextField("رمز", text: $password)
                        } else {
                            SecureField("رمز", text: $password)
                        }
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.password)
                    .padding(12)
                    .background(Color.rowSurface, in: RoundedRectangle(cornerRadius: Theme.smallRadius, style: .continuous))

                    Button {
                        showPassword.toggle()
                    } label: {
                        Image(systemName: showPassword ? "eye.slash" : "eye")
                            .font(.body)
                            .frame(width: 40, height: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                    .accessibilityLabel(Text(showPassword ? "پنهان کردن رمز" : "نمایش رمز"))
                }

                if let errorText {
                    Text(errorText)
                        .font(.footnote)
                        .foregroundStyle(Theme.danger)
                }

                Spacer(minLength: 0)

                Button(action: submit) {
                    Group {
                        if isChecking {
                            ProgressView()
                        } else {
                            Text("تأیید").font(.body.weight(.semibold))
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(password.isEmpty || isChecking)
            }
            .padding(20)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("انصراف") { dismiss() }
                }
            }
        }
        .presentationDetents([.height(320)])
    }

    private func submit() {
        let candidate = password
        isChecking = true
        errorText = nil
        onSubmit(candidate) { success, message in
            isChecking = false
            if success {
                dismiss()
            } else {
                errorText = message ?? "رمز نادرست است. دوباره تلاش کنید."
            }
        }
    }
}
