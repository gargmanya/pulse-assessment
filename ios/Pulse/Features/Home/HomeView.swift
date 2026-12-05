import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var app

    @State private var balancePaise: Int?
    @State private var listeners: [Listener] = []
    @State private var isToppingUp = false
    @State private var startingListenerID: String?
    @State private var activeCall: CallState?
    @State private var errorMessage: String?

    /// Whole rupees. ₹2 is handy for demoing auto-end at 2:00.
    private let topUpOptions = [2, 5, 10]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    walletCard

                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.red)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Listeners")
                            .font(.title3.bold())
                        ForEach(listeners) { listener in
                            listenerCard(listener)
                        }
                    }
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Pulse")
            .toolbar {
                Button("Log out") { app.logout() }
            }
            .refreshable { await load() }
            .task { await load() }
            .fullScreenCover(item: $activeCall, onDismiss: {
                Task { await load() } // pick up the final balance
            }) { call in
                CallView(model: CallViewModel(call: call, api: app.api))
            }
        }
    }

    // MARK: - Pieces

    private var walletCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label("Wallet balance", systemImage: "wallet.pass.fill")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if isToppingUp {
                    ProgressView().tint(.white)
                }
            }
            .foregroundStyle(.white.opacity(0.85))

            Group {
                if let balancePaise {
                    Text(Format.rupees(balancePaise))
                        .contentTransition(.numericText())
                } else {
                    Text("₹–.––")
                        .redacted(reason: .placeholder)
                }
            }
            .font(.system(size: 46, weight: .bold, design: .rounded).monospacedDigit())
            .foregroundStyle(.white)

            VStack(alignment: .leading, spacing: 8) {
                Text("Add money (mock)")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
                HStack(spacing: 10) {
                    ForEach(topUpOptions, id: \.self) { rupees in
                        Button {
                            Task { await topUp(rupees) }
                        } label: {
                            Text("+₹\(rupees)")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                                .background(Color.white.opacity(0.2), in: Capsule())
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        .disabled(isToppingUp)
                    }
                }
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.brandGradient, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: Theme.brand.opacity(0.35), radius: 18, y: 10)
    }

    private func listenerCard(_ listener: Listener) -> some View {
        let isStarting = startingListenerID == listener.id
        let isDisabled = startingListenerID != nil || activeCall != nil

        return HStack(spacing: 14) {
            Avatar(name: listener.name, size: 54)
            VStack(alignment: .leading, spacing: 4) {
                Text(listener.name)
                    .font(.headline)
                HStack(spacing: 6) {
                    Circle().fill(Color.green).frame(width: 7, height: 7)
                    Text("Available · \(Format.rupees(listener.ratePaisePerMinute))/min")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button {
                Task { await startCall(listener) }
            } label: {
                ZStack {
                    if isStarting {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "phone.fill")
                            .font(.system(size: 20, weight: .semibold))
                    }
                }
                .frame(width: 50, height: 50)
                .background(Color.green, in: Circle())
                .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .disabled(isDisabled)
            .opacity(isDisabled && !isStarting ? 0.5 : 1)
            .accessibilityLabel("Call \(listener.name)")
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: - Actions

    private func load() async {
        do {
            async let wallet = app.api.wallet()
            async let list = app.api.listeners()
            let newBalance = try await wallet.balancePaise
            listeners = try await list
            withAnimation { balancePaise = newBalance }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func topUp(_ rupees: Int) async {
        guard !isToppingUp else { return }
        isToppingUp = true
        defer { isToppingUp = false }
        do {
            let wallet = try await app.api.topUp(rupees: rupees, idempotencyKey: UUID().uuidString)
            withAnimation { balancePaise = wallet.balancePaise }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Double-tap safety, in three layers:
    /// 1. The check and set below happen on the main actor before any `await`,
    ///    so a second tap sees `startingListenerID` and returns.
    /// 2. The button is disabled while a start is in flight.
    /// 3. The request carries an Idempotency-Key (reused on retry), and the
    ///    server allows only one live call per caller.
    private func startCall(_ listener: Listener) async {
        guard startingListenerID == nil, activeCall == nil else { return }
        startingListenerID = listener.id
        defer { startingListenerID = nil }
        errorMessage = nil

        let key = UUID().uuidString
        do {
            activeCall = try await app.api.startCall(listenerID: listener.id, idempotencyKey: key)
        } catch let error as APIError where error.isNetwork {
            // The request may have reached the server. Retrying with the same key
            // returns the original call instead of creating a second one.
            do {
                activeCall = try await app.api.startCall(listenerID: listener.id, idempotencyKey: key)
            } catch {
                errorMessage = error.localizedDescription
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
