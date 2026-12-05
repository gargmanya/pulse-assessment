import Foundation
import Observation

/// Drives the in-call screen. Balance, charges, billed minutes and the call's
/// status always come from the server. The only local computation is the
/// elapsed-time clock between heartbeats: it starts from the server's
/// `elapsedSeconds` and is reset to it on every response.
@MainActor
@Observable
final class CallViewModel {
    private(set) var call: CallState
    private(set) var displayElapsed: Int
    private(set) var isEnding = false
    private(set) var warning: String?

    private let api: APIClient
    private var syncedAt = Date()
    private var consecutiveFailures = 0

    init(call: CallState, api: APIClient) {
        self.call = call
        self.api = api
        self.displayElapsed = call.elapsedSeconds
    }

    var isEnded: Bool { call.status == .ended }

    /// True when the wallet can't pay for another minute: the call will end
    /// when the minute already paid for runs out.
    var isOnLastPaidMinute: Bool { call.balancePaise < call.ratePaisePerMinute }

    /// Run for as long as the screen is visible (started from `.task`, which
    /// cancels it on dismiss). Sends heartbeats and ticks the display clock.
    func run() async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.heartbeatLoop() }
            group.addTask { await self.clockLoop() }
        }
    }

    func end() async {
        guard !isEnding, !isEnded else { return } // ignore repeated taps
        isEnding = true
        defer { isEnding = false }
        do {
            apply(try await api.endCall(callID: call.id))
            warning = nil
        } catch {
            warning = "Couldn't end the call: \(error.localizedDescription) Tap End again."
        }
    }

    // MARK: - Loops

    private func heartbeatLoop() async {
        while !Task.isCancelled && !isEnded {
            try? await Task.sleep(for: .seconds(nextHeartbeatDelay()))
            if Task.isCancelled || isEnded { return }
            await sendHeartbeat()
        }
    }

    private func clockLoop() async {
        while !Task.isCancelled && !isEnded {
            try? await Task.sleep(for: .seconds(1))
            updateDisplayElapsed()
        }
    }

    private func sendHeartbeat() async {
        do {
            apply(try await api.heartbeat(callID: call.id))
            consecutiveFailures = 0
            warning = nil
        } catch {
            consecutiveFailures += 1
            warning = "Connection problem, retrying…"
            // If we can't reach the server for 45 s it ends the call itself and
            // the next successful heartbeat returns the ended state.
        }
    }

    /// Normally every 15 s. On the last paid minute, schedule one heartbeat just
    /// after that minute runs out, so a server-side auto-end shows up within about
    /// a second instead of up to 15 s later.
    private func nextHeartbeatDelay() -> Double {
        if consecutiveFailures > 0 { return 3 }
        if isOnLastPaidMinute {
            let secondsLeft = Double(call.paidThroughSeconds - localElapsed())
            return min(Config.heartbeatInterval, max(1, secondsLeft + 1))
        }
        return Config.heartbeatInterval
    }

    // MARK: - State

    private func apply(_ newState: CallState) {
        // Responses can arrive out of order (a heartbeat sent just before End).
        // Once the server has told us the call ended, never go back to "connected".
        if isEnded && newState.status == .connected { return }
        call = newState
        syncedAt = Date()
        displayElapsed = newState.elapsedSeconds
    }

    private func localElapsed() -> Int {
        call.elapsedSeconds + Int(Date().timeIntervalSince(syncedAt))
    }

    private func updateDisplayElapsed() {
        guard !isEnded else { return }
        let elapsed = localElapsed()
        // Don't count past the paid time: the server will end the call there.
        displayElapsed = isOnLastPaidMinute ? min(elapsed, call.paidThroughSeconds) : elapsed
    }
}
