import SwiftUI

struct CallView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: CallViewModel

    init(model: CallViewModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        VStack(spacing: 20) {
            Spacer()

            Image(systemName: "person.crop.circle.fill")
                .font(.system(size: 96))
                .foregroundStyle(.tint)
            Text(model.call.listener.name)
                .font(.largeTitle.bold())
            Text(statusText)
                .foregroundStyle(.secondary)

            Text(Format.duration(model.displayElapsed))
                .font(.system(size: 60, weight: .light, design: .rounded).monospacedDigit())
                .contentTransition(.numericText())
                .accessibilityLabel("Elapsed \(Format.duration(model.displayElapsed))")

            HStack(spacing: 40) {
                stat("Balance", Format.rupees(model.call.balancePaise))
                stat("Charged", Format.rupees(model.call.chargedPaise))
                stat("Minutes", "\(model.call.billedMinutes)")
            }

            if !model.isEnded && model.isOnLastPaidMinute {
                Label(
                    "Balance used up. Call ends at \(Format.duration(model.call.paidThroughSeconds)).",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.callout)
                .foregroundStyle(.orange)
            }

            if let warning = model.warning {
                Text(warning).font(.callout).foregroundStyle(.red)
            }

            Spacer()

            if model.isEnded {
                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            } else {
                Button(role: .destructive) {
                    Task { await model.end() }
                } label: {
                    Label(model.isEnding ? "Ending…" : "End call", systemImage: "phone.down.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.large)
                .disabled(model.isEnding)
            }
        }
        .padding(24)
        .animation(.default, value: model.call.balancePaise)
        .animation(.default, value: model.isEnded)
        .task { await model.run() }
        .interactiveDismissDisabled(!model.isEnded)
    }

    private var statusText: String {
        guard model.isEnded else { return "Connected" }
        switch model.call.endReason {
        case .callerHungUp: return "Call ended"
        case .balanceExhausted: return "Call ended: your balance ran out"
        case .heartbeatTimeout: return "Call ended: connection lost"
        case nil: return "Call ended"
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.title3.monospacedDigit().bold())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }
}
