import Foundation

// Wire models. The decoder converts snake_case JSON keys to camelCase, so
// `balance_paise` arrives as `balancePaise`. Money is always integer paise.
// Timestamps are left out on purpose: the UI only needs the server's
// `elapsed_seconds`, which avoids ISO-8601 fractional-second decoding problems.

struct OTPRequestResponse: Decodable {
    let phone: String
    let expiresInSeconds: Int
    let devCode: String? // only present when the server runs in dev mode
}

struct VerifyResponse: Decodable {
    struct User: Decodable {
        let id: String
        let phone: String
    }
    let token: String
    let user: User
}

struct Wallet: Decodable {
    let balancePaise: Int
    let currency: String
}

struct Listener: Decodable, Identifiable {
    let id: String
    let name: String
    let ratePaisePerMinute: Int
}

struct ListenersResponse: Decodable {
    let listeners: [Listener]
}

/// Server snapshot of a call. Everything on the in-call screen comes from here.
struct CallState: Decodable, Identifiable {
    enum Status: String, Decodable {
        case connected
        case ended
    }

    enum EndReason: String, Decodable {
        case callerHungUp = "caller_hung_up"
        case balanceExhausted = "balance_exhausted"
        case heartbeatTimeout = "heartbeat_timeout"
    }

    struct ListenerRef: Decodable {
        let id: String
        let name: String
    }

    let id: String
    let status: Status
    let endReason: EndReason?
    let listener: ListenerRef
    let ratePaisePerMinute: Int
    let elapsedSeconds: Int
    let billedMinutes: Int
    let chargedPaise: Int
    let paidThroughSeconds: Int
    let balancePaise: Int
}

struct ErrorEnvelope: Decodable {
    struct Body: Decodable {
        let code: String
        let message: String
    }
    let error: Body
}
