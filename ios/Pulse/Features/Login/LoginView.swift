import SwiftUI

struct LoginView: View {
    @Environment(AppModel.self) private var app

    @State private var phone = Config.seededCallerPhone
    @State private var code = ""
    @State private var codeSent = false
    @State private var devCode: String?
    @State private var isBusy = false
    @State private var errorMessage: String?

    private var canSubmit: Bool {
        !isBusy && (codeSent ? code.count == 6 : !phone.isEmpty)
    }

    var body: some View {
        Form {
            Section {
                header
            }
            .listRowBackground(Color.clear)

            Section {
                TextField("+91…", text: $phone)
                    .keyboardType(.phonePad)
                    .textContentType(.telephoneNumber)
                    .disabled(codeSent)
                    .foregroundStyle(codeSent ? Color.secondary : Color.primary)
            } header: {
                Text("Phone number")
            } footer: {
                if !codeSent {
                    Text("Test account: \(Config.seededCallerPhone)")
                }
            }

            if codeSent {
                Section {
                    TextField("6-digit code", text: $code)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .font(.title3.monospacedDigit())
                    if let devCode {
                        Button {
                            code = devCode
                        } label: {
                            Label("Fill dev code \(devCode)", systemImage: "wand.and.stars")
                        }
                    }
                } header: {
                    Text("Verification code")
                } footer: {
                    Text("Mock SMS: the code is also printed in the server log. It expires in 2 minutes.")
                }
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.circle.fill")
                        .foregroundStyle(.red)
                }
            }

            Section {
                Button {
                    Task { await primaryAction() }
                } label: {
                    HStack {
                        Spacer()
                        if isBusy {
                            ProgressView().tint(.white)
                        } else {
                            Text(codeSent ? "Verify and sign in" : "Send code")
                                .fontWeight(.semibold)
                        }
                        Spacer()
                    }
                }
                .foregroundStyle(.white)
                .listRowBackground(canSubmit ? Theme.brand : Theme.brand.opacity(0.4))
                .disabled(!canSubmit)
            }

            if codeSent {
                Section {
                    Button("Use a different number") {
                        codeSent = false
                        code = ""
                        devCode = nil
                        errorMessage = nil
                    }
                    .frame(maxWidth: .infinity)
                }
                .listRowBackground(Color.clear)
            }
        }
        .animation(.default, value: codeSent)
    }

    private var header: some View {
        VStack(spacing: 12) {
            Image(systemName: "waveform")
                .font(.system(size: 36, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 84, height: 84)
                .background(Theme.brandGradient, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .shadow(color: Theme.brand.opacity(0.35), radius: 12, y: 6)
            Text("Pulse")
                .font(.largeTitle.bold())
            Text("Talk to a listener. Pay by the minute.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
    }

    private func primaryAction() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        errorMessage = nil
        do {
            if codeSent {
                let result = try await app.api.verifyOTP(phone: phone, code: code)
                app.didLogin(token: result.token)
            } else {
                let result = try await app.api.requestOTP(phone: phone)
                phone = result.phone // server-normalised
                devCode = result.devCode
                codeSent = true
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
