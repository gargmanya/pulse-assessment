import SwiftUI

struct CallView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: CallViewModel

    init(model: CallViewModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Theme.brandDeep, Theme.callBackground],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                PulsingAvatar(name: model.call.listener.name, isActive: !model.isEnded)
                    .padding(.top, 32)

                Text(model.call.listener.name)
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.top, 8)

                Text(statusText)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.top, 4)

                Text(Format.duration(model.displayElapsed))
                    .font(.system(size: 68, weight: .thin, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                    .padding(.top, 24)
                    .accessibilityLabel("Elapsed \(Format.duration(model.displayElapsed))")

                HStack(spacing: 10) {
                    statPill("Balance", Format.rupees(model.call.balancePaise), highlight: model.isOnLastPaidMinute)
                    statPill("Charged", Format.rupees(model.call.chargedPaise))
                    statPill("Minutes", "\(model.call.billedMinutes)")
                }
                .padding(.top, 24)

                VStack(spacing: 10) {
                    if !model.isEnded && model.isOnLastPaidMinute {
                        notice(
                            "Balance used up. Call ends at \(Format.duration(model.call.paidThroughSeconds)).",
                            icon: "exclamationmark.triangle.fill",
                            color: .orange
                        )
                    }
                    if let warning = model.warning {
                        notice(warning, icon: "wifi.exclamationmark", color: .red)
                    }
                }
                .padding(.top, 16)

                Spacer()

                if model.isEnded {
                    endedControls
                } else {
                    endButton
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .environment(\.colorScheme, .dark)
        .animation(.default, value: model.call.balancePaise)
        .animation(.default, value: model.isEnded)
        .animation(.default, value: model.isOnLastPaidMinute)
        .task { await model.run() }
        .interactiveDismissDisabled(!model.isEnded)
    }

    // MARK: - Pieces

    private var endButton: some View {
        Button {
            Task { await model.end() }
        } label: {
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 78, height: 78)
                        .shadow(color: Color.red.opacity(0.5), radius: 16)
                    if model.isEnding {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "phone.down.fill")
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                Text(model.isEnding ? "Ending…" : "End")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
        .buttonStyle(.plain)
        .disabled(model.isEnding)
        .accessibilityLabel("End call")
    }

    private var endedControls: some View {
        VStack(spacing: 16) {
            HStack(spacing: 14) {
                Image(systemName: endIcon)
                    .font(.title2)
                    .foregroundStyle(endColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(endTitle)
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("\(Format.duration(model.call.elapsedSeconds)) · charged \(Format.rupees(model.call.chargedPaise)) · \(Format.rupees(model.call.balancePaise)) left")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                }
                Spacer()
            }
            .padding(16)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

            Button {
                dismiss()
            } label: {
                Text("Done")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Color.white, in: Capsule())
                    .foregroundStyle(Theme.brandDeep)
            }
            .buttonStyle(.plain)
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func statPill(_ title: String, _ value: String, highlight: Bool = false) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.headline.monospacedDigit())
                .foregroundStyle(highlight ? Color.orange : Color.white)
                .contentTransition(.numericText())
            Text(title)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func notice(_ text: String, icon: String, color: Color) -> some View {
        Label(text, systemImage: icon)
            .font(.footnote.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(color.opacity(0.15), in: Capsule())
    }

    // MARK: - Text

    private var statusText: String {
        model.isEnded ? "Call ended" : "Connected"
    }

    private var endTitle: String {
        switch model.call.endReason {
        case .balanceExhausted: return "Your balance ran out"
        case .heartbeatTimeout: return "Connection lost"
        case .callerHungUp, nil: return "You ended the call"
        }
    }

    private var endIcon: String {
        switch model.call.endReason {
        case .balanceExhausted: return "creditcard.trianglebadge.exclamationmark"
        case .heartbeatTimeout: return "wifi.slash"
        case .callerHungUp, nil: return "checkmark.circle.fill"
        }
    }

    private var endColor: Color {
        switch model.call.endReason {
        case .balanceExhausted: return .orange
        case .heartbeatTimeout: return .red
        case .callerHungUp, nil: return .green
        }
    }
}
