import Foundation

enum Config {
    /// The simulator can reach the Mac's localhost directly.
    /// On a physical iPhone, set PULSE_API_URL in the scheme's environment
    /// (or edit the fallback) to your Mac's LAN address, e.g. http://192.168.1.20:3000.
    static let apiBaseURL: URL = {
        let raw = ProcessInfo.processInfo.environment["PULSE_API_URL"] ?? "http://localhost:3000"
        return URL(string: raw)!
    }()

    /// Seeded test caller, pre-filled on the login screen.
    static let seededCallerPhone = "+910000000001"

    /// How often the in-call screen sends a heartbeat while connected.
    static let heartbeatInterval: Double = 15
}
