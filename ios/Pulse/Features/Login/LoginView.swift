import SwiftUI

struct LoginView: View {
    @Environment(AppModel.self) private var app

    @State private var phone = Config.seededCallerPhone
    @State private var code = ""
    @State private var codeSent = false
    @State private var devCode: String?
    @State private var isBusy = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("+91…", text: $phone)
                        .keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                        .disabled(codeSent)
                } header: {
                    Text("Phone number")
                } footer: {
                    Text("Test account: \(Config.seededCallerPhone)")
                }

                if codeSent {
                    Section {
                        TextField("6-digit code", text: $code)
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                        if let devCode {
                            Button("Fill dev code \(devCode)") { code = devCode }
                        }
                    } header: {
                        Text("Verification code")
                    } footer: {
                        Text("Mock SMS: the code is also printed in the server log. It expires in 2 minutes.")
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        Task { await primaryAction() }
                    } label: {
                        HStack {
                            Text(codeSent ? "Verify and sign in" : "Send code")
                            if isBusy {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isBusy || (codeSent && code.count != 6))

                    if codeSent {
                        Button("Use a different number") {
                            codeSent = false
                            code = ""
                            devCode = nil
                            errorMessage = nil
                        }
                    }
                }
            }
            .navigationTitle("Pulse")
        }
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
