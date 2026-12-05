import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var app

    @State private var balancePaise: Int?
    @State private var listeners: [Listener] = []
    @State private var isToppingUp = false
    @State private var startingListenerID: String?
    @State private var activeCall: CallState?
    @State private var errorMessage: String?

    private let topUpOptions = [5, 10, 50]

    var body: some View {
        NavigationStack {
            List {
                Section("Wallet") {
                    HStack {
                        Text("Balance")
                        Spacer()
                        if let balancePaise {
                            Text(Format.rupees(balancePaise))
                                .font(.title2.monospacedDigit().bold())
                                .contentTransition(.numericText())
                        } else {
                            ProgressView()
                        }
                    }
                    HStack {
                        Text("Top up (mock)").foregroundStyle(.secondary)
                        Spacer()
                        ForEach(topUpOptions, id: \.self) { rupees in
                            Button("+₹\(rupees)") {
                                Task { await topUp(rupees) }
                            }
                            .buttonStyle(.bordered)
                            .disabled(isToppingUp)
                        }
                    }
                }

                Section("Listeners") {
                    ForEach(listeners) { listener in
                        listenerRow(listener)
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                }
            }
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

    private func listenerRow(_ listener: Listener) -> some View {
        HStack {
            Image(systemName: "person.crop.circle.fill")
                .font(.largeTitle)
                .foregroundStyle(.tint)
            VStack(alignment: .leading) {
                Text(listener.name).font(.headline)
                Text("\(Format.rupees(listener.ratePaisePerMinute)) per minute")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                Task { await startCall(listener) }
            } label: {
                if startingListenerID == listener.id {
                    ProgressView()
                } else {
                    Label("Call", systemImage: "phone.fill")
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(startingListenerID != nil || activeCall != nil)
        }
        .padding(.vertical, 4)
    }

    // MARK: - Actions

    private func load() async {
        do {
            async let wallet = app.api.wallet()
            async let list = app.api.listeners()
            balancePaise = try await wallet.balancePaise
            listeners = try await list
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
